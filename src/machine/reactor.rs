//! The machine owners' event sources and their one wait.
//!
//! An owner blocks the signals it handles and reads them from a signalfd,
//! watches the drop zone with inotify, and waits for any of its fds in
//! `poll(2)` with no timeout. Nothing here sleeps, retries or times out:
//! every wake-up is an event.
//!
//! This file depends only on std, libc, nix, rustix, inotify and log; its
//! signal and poll calls go through nix and rustix, with no unsafe of its own
//! but the child mask reset (row VU1).

use std::ffi::{OsStr, OsString};
use std::io;
use std::os::fd::{AsFd, AsRawFd, BorrowedFd};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::Command;

use nix::sys::signal::{SigSet, Signal as NixSignal};
use nix::sys::signalfd::SfdFlags;

/// A signal the machine owners handle.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Signal {
    /// SIGTERM: stop.
    Terminate,
    /// SIGINT: stop.
    Interrupt,
    /// SIGHUP: force a re-apply.
    Hangup,
    /// SIGCHLD: a child exited.
    Child,
}

impl Signal {
    pub const fn number(self) -> libc::c_int {
        match self {
            Self::Terminate => libc::SIGTERM,
            Self::Interrupt => libc::SIGINT,
            Self::Hangup => libc::SIGHUP,
            Self::Child => libc::SIGCHLD,
        }
    }

    fn from_number(number: u32) -> Option<Self> {
        [Self::Terminate, Self::Interrupt, Self::Hangup, Self::Child]
            .into_iter()
            .find(|s| s.number() as u32 == number)
    }

    const fn bit(self) -> u8 {
        match self {
            Self::Terminate => 1,
            Self::Interrupt => 2,
            Self::Hangup => 4,
            Self::Child => 8,
        }
    }
}

/// The signals delivered since the last drain. Standard signals coalesce in
/// the kernel, so this is a set, not a count.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Delivered(u8);

impl Delivered {
    pub fn contains(self, signal: Signal) -> bool {
        self.0 & signal.bit() != 0
    }

    #[cfg(test)]
    pub fn is_empty(self) -> bool {
        self.0 == 0
    }

    fn insert(&mut self, signal: Signal) {
        self.0 |= signal.bit();
    }
}

fn sigset_of(signals: &[Signal]) -> io::Result<SigSet> {
    let mut set = SigSet::empty();
    for signal in signals {
        set.add(NixSignal::try_from(signal.number()).map_err(io::Error::from)?);
    }
    Ok(set)
}

/// Signals read from a file descriptor instead of interrupting the process.
#[derive(Debug)]
pub struct SignalFd {
    inner: nix::sys::signalfd::SignalFd,
}

impl SignalFd {
    /// Block `signals` for the calling thread, then open a non-blocking
    /// signalfd for them.
    ///
    /// An owner calls this first, before it spawns any thread: a thread
    /// inherits its creator's mask, and a thread that does not block a
    /// process-directed signal would take it instead of the signalfd.
    /// Children must not inherit the blocked mask; spawn them through
    /// a [`Trampoline`].
    pub fn new(signals: &[Signal]) -> io::Result<Self> {
        let set = sigset_of(signals)?;
        set.thread_block().map_err(io::Error::from)?;
        let inner = nix::sys::signalfd::SignalFd::with_flags(
            &set,
            SfdFlags::SFD_CLOEXEC | SfdFlags::SFD_NONBLOCK,
        )
        .map_err(io::Error::from)?;
        Ok(Self { inner })
    }

    /// Read every pending signal.
    pub fn drain(&self) -> io::Result<Delivered> {
        let mut delivered = Delivered::default();
        loop {
            match self.inner.read_signal() {
                Ok(Some(record)) => match Signal::from_number(record.ssi_signo) {
                    Some(signal) => delivered.insert(signal),
                    None => log::debug!("signalfd delivered unhandled signal {}", record.ssi_signo),
                },
                // Nothing left: the fd is non-blocking.
                Ok(None) => return Ok(delivered),
                Err(nix::errno::Errno::EINTR) => continue,
                Err(errno) => return Err(errno.into()),
            }
        }
    }
}

impl AsFd for SignalFd {
    fn as_fd(&self) -> BorrowedFd<'_> {
        self.inner.as_fd()
    }
}

/// The argument that makes a vogix process a trampoline (research/vu1.md, decision E).
pub const EXEC_UNBLOCKED: &str = "__exec-unblocked";

/// The status a shell gives a program that could not be run.
const EXIT_CANNOT_RUN: i32 = 127;

/// Starts children with an empty signal mask. Rust's `Command` leaves the
/// parent's mask in place, and an owner blocks SIGTERM, SIGINT, SIGHUP and
/// SIGCHLD for its signalfd; a child that kept them blocked would ignore
/// systemd's SIGTERM on stop. Resetting the mask between fork and exec takes
/// std's `pre_exec`, which is unsafe; instead the child is started through a
/// trampoline, normally the running vogix, which empties the mask it inherits
/// and execs the program ([`exec_unblocked_if_asked`]).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Trampoline(PathBuf);

impl Trampoline {
    /// The running program: vogix, whose `main` calls [`exec_unblocked_if_asked`].
    pub fn this_program() -> io::Result<Self> {
        std::env::current_exe().map(Self)
    }

    /// Another trampoline, such as a test's stand-in.
    #[cfg(test)]
    pub fn at(path: PathBuf) -> Self {
        Self(path)
    }

    /// A command that runs `program` through the trampoline. The program is
    /// resolved here, so one that doesn't exist fails at spawn, as with
    /// `Command::new(program)`, not as a child that exits 127.
    pub fn command(&self, program: &OsStr) -> io::Result<Command> {
        let resolved = resolve_program(program)?;
        let mut command = Command::new(&self.0);
        command.arg(EXEC_UNBLOCKED).arg(resolved);
        Ok(command)
    }
}

/// `program` as `Command` would find it: a path is used as given; a bare
/// name is looked up in `PATH`. It must be an executable file.
fn resolve_program(program: &OsStr) -> io::Result<PathBuf> {
    use std::os::unix::fs::PermissionsExt;
    const ANY_EXECUTE_BIT: u32 = 0o111;
    let executable = |path: &Path| {
        std::fs::metadata(path)
            .is_ok_and(|meta| meta.is_file() && meta.permissions().mode() & ANY_EXECUTE_BIT != 0)
    };
    let not_found = || {
        io::Error::new(
            io::ErrorKind::NotFound,
            format!("{} not found", program.to_string_lossy()),
        )
    };
    let as_path = Path::new(program);
    if program.as_encoded_bytes().contains(&b'/') {
        return if executable(as_path) {
            Ok(as_path.to_path_buf())
        } else {
            Err(not_found())
        };
    }
    std::env::var_os("PATH")
        .iter()
        .flat_map(std::env::split_paths)
        .map(|dir| dir.join(as_path))
        .find(|candidate| executable(candidate))
        .ok_or_else(not_found)
}

/// Called first in `main`. In a process started by [`Trampoline::command`],
/// empty the inherited signal mask and exec the program; otherwise return.
pub fn exec_unblocked_if_asked() {
    let mut args = std::env::args_os().skip(1);
    if args.next().as_deref() != Some(OsStr::new(EXEC_UNBLOCKED)) {
        return;
    }
    let Some(program) = args.next() else {
        eprintln!("vogix: {EXEC_UNBLOCKED} needs a program");
        std::process::exit(EXIT_CANNOT_RUN);
    };
    if let Err(errno) = SigSet::empty().thread_set_mask() {
        eprintln!("vogix: cannot empty the signal mask: {errno}");
        std::process::exit(EXIT_CANNOT_RUN);
    }
    let error = Command::new(&program).args(args).exec();
    eprintln!("vogix: cannot run {}: {error}", program.to_string_lossy());
    std::process::exit(EXIT_CANNOT_RUN);
}

/// What a registered fd is waited for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Interest {
    Read,
    ReadWrite,
}

/// What `poll` reported for one fd.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Readiness {
    pub readable: bool,
    pub writable: bool,
    /// The peer closed (POLLHUP).
    pub hangup: bool,
    /// An error is pending on the fd (POLLERR).
    pub error: bool,
}

/// One `poll(2)` over borrowed fds, each tagged with a caller token. Built
/// per wait from the owner's live fds; the borrow keeps every fd open for
/// as long as the set exists.
#[derive(Debug)]
pub struct PollSet<'fd, T> {
    fds: Vec<rustix::event::PollFd<'fd>>,
    tokens: Vec<T>,
}

impl<'fd, T: Copy> PollSet<'fd, T> {
    pub fn new() -> Self {
        Self {
            fds: Vec::new(),
            tokens: Vec::new(),
        }
    }

    pub fn add(&mut self, fd: BorrowedFd<'fd>, interest: Interest, token: T) {
        use rustix::event::PollFlags;
        let events = match interest {
            Interest::Read => PollFlags::IN,
            Interest::ReadWrite => PollFlags::IN | PollFlags::OUT,
        };
        self.fds
            .push(rustix::event::PollFd::from_borrowed_fd(fd, events));
        self.tokens.push(token);
    }

    /// Block until at least one fd is ready — no timeout — and return the
    /// ready ones in registration order. A closed fd in the set (POLLNVAL)
    /// is an error, never a busy loop.
    pub fn wait(&mut self) -> io::Result<Vec<(T, Readiness)>> {
        use rustix::event::PollFlags;
        if self.fds.is_empty() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "poll over no fds would never return",
            ));
        }
        loop {
            match rustix::event::poll(&mut self.fds, None) {
                Ok(_) => break,
                // A signal handler ran (none of the owners' own signals: those
                // are blocked); the wait simply continues.
                Err(rustix::io::Errno::INTR) => continue,
                Err(errno) => return Err(errno.into()),
            }
        }
        let mut ready = Vec::new();
        for (pfd, token) in self.fds.iter().zip(&self.tokens) {
            let revents = pfd.revents();
            if revents.contains(PollFlags::NVAL) {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    format!("fd {} in the poll set is not open", pfd.as_fd().as_raw_fd()),
                ));
            }
            if !revents.is_empty() {
                ready.push((
                    *token,
                    Readiness {
                        readable: revents.contains(PollFlags::IN),
                        writable: revents.contains(PollFlags::OUT),
                        hangup: revents.contains(PollFlags::HUP),
                        error: revents.contains(PollFlags::ERR),
                    },
                ));
            }
        }
        Ok(ready)
    }
}

impl<T: Copy> Default for PollSet<'_, T> {
    fn default() -> Self {
        Self::new()
    }
}

/// What happened in the drop zone since the last drain.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct ZoneEvents {
    /// A new file was renamed onto the watched name.
    pub replaced: bool,
    /// The kernel's inotify queue overflowed; events were lost, so the file
    /// may have been replaced.
    pub overflowed: bool,
    /// The drop zone directory was removed or moved; the watch is gone.
    pub zone_gone: bool,
}

impl ZoneEvents {
    /// Whether the watched file must be read again.
    pub fn file_may_have_changed(self) -> bool {
        self.replaced || self.overflowed
    }
}

/// An inotify watch on the drop zone directory for one file name. Publishers
/// replace the file by renaming a temp file onto it, so the event is
/// IN_MOVED_TO with that name; temp files and other names are ignored.
#[derive(Debug)]
pub struct DropZoneWatch {
    inotify: inotify::Inotify,
    file: OsString,
    buf: Vec<u8>,
}

impl DropZoneWatch {
    pub fn new(zone: &Path, file: &OsStr) -> io::Result<Self> {
        use inotify::WatchMask;
        let inotify = inotify::Inotify::init()?;
        inotify.watches().add(
            zone,
            WatchMask::MOVED_TO
                | WatchMask::DELETE_SELF
                | WatchMask::MOVE_SELF
                | WatchMask::ONLYDIR,
        )?;
        Ok(Self {
            inotify,
            file: file.to_os_string(),
            buf: vec![0; 4096],
        })
    }

    /// Read every queued event and fold them into one [`ZoneEvents`], so any
    /// number of replacements since the last wait cost one re-read.
    pub fn drain(&mut self) -> io::Result<ZoneEvents> {
        use inotify::EventMask;
        let mut seen = ZoneEvents::default();
        loop {
            let events = match self.inotify.read_events(&mut self.buf) {
                Ok(events) => events,
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => return Ok(seen),
                Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                Err(e) => return Err(e),
            };
            for event in events {
                if event.mask.contains(EventMask::Q_OVERFLOW) {
                    seen.overflowed = true;
                }
                if event
                    .mask
                    .intersects(EventMask::DELETE_SELF | EventMask::MOVE_SELF | EventMask::IGNORED)
                {
                    seen.zone_gone = true;
                }
                if event.mask.contains(EventMask::MOVED_TO)
                    && event.name == Some(self.file.as_os_str())
                {
                    seen.replaced = true;
                }
            }
        }
    }
}

impl AsFd for DropZoneWatch {
    fn as_fd(&self) -> BorrowedFd<'_> {
        self.inotify.as_fd()
    }
}

/// The stand-in trampoline tests start children through.
#[cfg(test)]
pub fn test_trampoline() -> Trampoline {
    Trampoline::at(PathBuf::from(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/tests/fixtures/test-trampoline.sh"
    )))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    /// Deliver `signal` to this test's own thread, which blocks it.
    fn raise_on_this_thread(signal: Signal) {
        let signal =
            NixSignal::try_from(signal.number()).expect("an owner signal is a valid signal");
        nix::sys::pthread::pthread_kill(nix::sys::pthread::pthread_self(), signal)
            .expect("raises on this thread");
    }

    fn replace(dir: &Path, name: &str, bytes: &[u8]) {
        let tmp = dir.join(format!(".{name}.tmp"));
        fs::write(&tmp, bytes).unwrap();
        fs::rename(&tmp, dir.join(name)).unwrap();
    }

    /// SIGCHLD is left out: other tests' children raise it for the whole
    /// process, so one read here may be theirs. tests/machine_reactor_signals.rs
    /// reads a real SIGCHLD in a process of its own.
    #[test]
    fn a_blocked_signal_is_read_from_the_signalfd_and_coalesces() {
        let signals =
            SignalFd::new(&[Signal::Hangup, Signal::Terminate, Signal::Interrupt]).unwrap();
        assert!(signals.drain().unwrap().is_empty());

        raise_on_this_thread(Signal::Hangup);
        raise_on_this_thread(Signal::Hangup);
        raise_on_this_thread(Signal::Interrupt);
        let mut set = PollSet::new();
        set.add(signals.as_fd(), Interest::Read, "signals");
        let ready = set.wait().unwrap();
        assert_eq!(ready.len(), 1);
        assert!(ready[0].1.readable);

        let delivered = signals.drain().unwrap();
        assert!(delivered.contains(Signal::Hangup));
        assert!(delivered.contains(Signal::Interrupt));
        assert!(!delivered.contains(Signal::Terminate));
        assert!(signals.drain().unwrap().is_empty(), "drained to empty");
    }

    #[test]
    fn a_replaced_palette_is_one_event_however_often_it_was_replaced() {
        let zone = tempfile::tempdir().unwrap();
        let mut watch = DropZoneWatch::new(zone.path(), OsStr::new("palette.json")).unwrap();
        assert_eq!(watch.drain().unwrap(), ZoneEvents::default());

        for i in 0..3u8 {
            replace(zone.path(), "palette.json", &[i]);
        }
        let mut set = PollSet::new();
        set.add(watch.as_fd(), Interest::Read, ());
        assert_eq!(set.wait().unwrap().len(), 1);
        drop(set);

        let seen = watch.drain().unwrap();
        assert!(seen.replaced && seen.file_may_have_changed());
        assert!(!seen.zone_gone && !seen.overflowed);
        assert_eq!(watch.drain().unwrap(), ZoneEvents::default());
    }

    #[test]
    fn other_names_and_in_place_writes_are_not_replacements() {
        let zone = tempfile::tempdir().unwrap();
        let mut watch = DropZoneWatch::new(zone.path(), OsStr::new("palette.json")).unwrap();
        replace(zone.path(), "other.json", b"x");
        // The temp file's own creation and writes are not watched events.
        fs::write(zone.path().join(".palette.json.tmp.1"), b"x").unwrap();
        assert_eq!(watch.drain().unwrap(), ZoneEvents::default());
    }

    #[test]
    fn a_removed_zone_is_reported() {
        let parent = tempfile::tempdir().unwrap();
        let zone = parent.path().join("machine");
        fs::create_dir(&zone).unwrap();
        let mut watch = DropZoneWatch::new(&zone, OsStr::new("palette.json")).unwrap();
        fs::remove_dir(&zone).unwrap();
        let seen = watch.drain().unwrap();
        assert!(seen.zone_gone);
        assert!(!seen.replaced);
    }

    #[test]
    fn the_zone_must_be_a_directory() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("f");
        fs::write(&file, b"").unwrap();
        assert!(DropZoneWatch::new(&file, OsStr::new("palette.json")).is_err());
    }

    #[test]
    fn poll_reports_writability_and_refuses_an_empty_set() {
        let (a, _b) = std::os::unix::net::UnixStream::pair().unwrap();
        let mut set = PollSet::new();
        set.add(a.as_fd(), Interest::ReadWrite, 7u8);
        let ready = set.wait().unwrap();
        assert_eq!(ready.len(), 1);
        assert_eq!(ready[0].0, 7);
        assert!(ready[0].1.writable && !ready[0].1.readable);

        assert!(PollSet::<()>::new().wait().is_err());
    }

    #[test]
    fn poll_reports_a_closed_peer_as_hangup() {
        let (a, b) = std::os::unix::net::UnixStream::pair().unwrap();
        drop(b);
        let mut set = PollSet::new();
        set.add(a.as_fd(), Interest::Read, ());
        let ready = set.wait().unwrap();
        assert!(ready[0].1.hangup);
    }

    /// `cat` from PATH: a probe that, unlike a shell, leaves its inherited
    /// signal mask untouched (bash unblocks SIGCHLD for itself).
    fn cat() -> std::path::PathBuf {
        std::env::var_os("PATH")
            .iter()
            .flat_map(std::env::split_paths)
            .map(|dir| dir.join("cat"))
            .find(|path| path.is_file())
            .expect("cat on PATH")
    }

    /// The SigBlk mask a child spawned from this thread starts with.
    fn child_sigblk(command: &mut Command) -> String {
        let out = command.arg("/proc/self/status").output().unwrap();
        assert!(out.status.success());
        String::from_utf8(out.stdout)
            .unwrap()
            .lines()
            .find_map(|line| line.strip_prefix("SigBlk:"))
            .expect("a SigBlk line")
            .trim()
            .to_string()
    }

    #[test]
    fn children_start_with_an_empty_signal_mask() {
        let _signals = SignalFd::new(&[
            Signal::Terminate,
            Signal::Interrupt,
            Signal::Hangup,
            Signal::Child,
        ])
        .unwrap();

        // Control: std's Command passes the blocked mask on — SIGHUP(1),
        // SIGINT(2), SIGTERM(15) and SIGCHLD(17) are bits 0, 1, 14 and 16.
        assert_eq!(child_sigblk(&mut Command::new(cat())), "0000000000014003");
        // The trampoline's empty mask is checked end to end in
        // tests/machine_reactor_signals.rs, which can run one.
    }
}
