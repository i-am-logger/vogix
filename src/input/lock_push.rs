//! vogix-auth's lock, pushed to the key engine (LD2pp). vogix-auth writes
//! `locked` or `unlocked` to `$XDG_RUNTIME_DIR/vogix-auth/state`; the engine
//! watches that folder and, on `locked`, withholds its queued compositor
//! writes at once instead of waiting for the next lock question's answer. The
//! push can only tighten: anything but the exact word `locked` (other content,
//! a missing file, a read error) changes nothing, and `unlocked` never skips
//! the lock question. A writer with the user's own uid can force `locked` and
//! so hold back that user's shortcuts; that is a nuisance, not a breach.

use std::path::{Path, PathBuf};

/// vogix-auth's folder under the user's runtime folder.
pub(super) const AUTH_DIR: &str = "vogix-auth";
pub(super) const STATE_FILE: &str = "state";
pub(super) const LOCKED: &str = "locked";

/// What the state file says, as far as the engine acts on it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum LockPush {
    Locked,
    NoPush,
}

/// The most of the state file read; `locked` and a newline fit.
const STATE_READ_LIMIT: usize = 16;

/// What `dir`'s state file says: only the exact word `locked` (a trailing
/// newline allowed) is a push. The file is opened without following a link and
/// without blocking, must be a regular file, and is read at most
/// [`STATE_READ_LIMIT`] bytes, so a FIFO, a device or a link there can neither
/// hold the key loop nor tighten (LD2pp3, security's read).
pub(super) fn read_push(dir: &Path) -> LockPush {
    use rustix::fs::{FileType, Mode, OFlags};
    let flags = OFlags::RDONLY | OFlags::NOFOLLOW | OFlags::NONBLOCK | OFlags::CLOEXEC;
    let Ok(file) = rustix::fs::open(dir.join(STATE_FILE), flags, Mode::empty()) else {
        return LockPush::NoPush;
    };
    let regular = rustix::fs::fstat(&file)
        .is_ok_and(|stat| FileType::from_raw_mode(stat.st_mode) == FileType::RegularFile);
    if !regular {
        return LockPush::NoPush;
    }
    let mut text = [0_u8; STATE_READ_LIMIT];
    match rustix::io::read(&file, &mut text) {
        Ok(read)
            if std::str::from_utf8(&text[..read])
                .is_ok_and(|t| t.trim_end_matches('\n') == LOCKED) =>
        {
            LockPush::Locked
        }
        _ => LockPush::NoPush,
    }
}

/// Where the watch listens: the folder itself, or its parent until the folder
/// appears.
enum Armed {
    Folder,
    Parent,
}

/// An inotify watch on vogix-auth's folder, not on the state file: vogix-auth
/// writes a new file and renames it over the old, which a file watch would not
/// see past the first time.
pub(super) struct LockPushWatch {
    inotify: inotify::Inotify,
    dir: PathBuf,
    armed: Armed,
    buf: [u8; 1024],
}

const FOLDER_EVENTS: inotify::WatchMask =
    inotify::WatchMask::CLOSE_WRITE.union(inotify::WatchMask::MOVED_TO);
const PARENT_EVENTS: inotify::WatchMask =
    inotify::WatchMask::CREATE.union(inotify::WatchMask::MOVED_TO);

impl LockPushWatch {
    pub(super) fn new(dir: PathBuf) -> Option<Self> {
        let inotify = inotify::Inotify::init().ok()?;
        let armed = if inotify.watches().add(&dir, FOLDER_EVENTS).is_ok() {
            Armed::Folder
        } else {
            inotify.watches().add(dir.parent()?, PARENT_EVENTS).ok()?;
            Armed::Parent
        };
        Some(Self {
            inotify,
            dir,
            armed,
            buf: [0; 1024],
        })
    }

    pub(super) fn fd(&self) -> std::os::fd::BorrowedFd<'_> {
        use std::os::fd::AsFd;
        self.inotify.as_fd()
    }

    /// Read what woke the watch: `Locked` when the state file now says so.
    pub(super) fn on_ready(&mut self) -> LockPush {
        let state = std::ffi::OsStr::new(STATE_FILE);
        let folder = self.dir.file_name().map(std::ffi::OsStr::to_owned);
        let mut changed = false;
        let mut appeared = false;
        let mut lost = false;
        if let Ok(events) = self.inotify.read_events(&mut self.buf) {
            for event in events {
                match self.armed {
                    Armed::Folder => {
                        changed |= event.name == Some(state);
                        lost |= event.mask.contains(inotify::EventMask::IGNORED);
                    }
                    Armed::Parent => {
                        appeared |= event.name.map(std::ffi::OsStr::to_owned) == folder
                    }
                }
            }
        }
        // The folder went away (IN_IGNORED): listen on its parent until it is
        // back, so the watch never goes deaf (LD2pp3, security's read).
        if lost
            && self
                .dir
                .parent()
                .is_some_and(|parent| self.inotify.watches().add(parent, PARENT_EVENTS).is_ok())
        {
            self.armed = Armed::Parent;
            appeared = self.dir.is_dir();
        }
        if appeared && self.inotify.watches().add(&self.dir, FOLDER_EVENTS).is_ok() {
            self.armed = Armed::Folder;
            changed = true;
        }
        if changed {
            read_push(&self.dir)
        } else {
            LockPush::NoPush
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::input::compositor_requests::{CompositorRequests, Outcome, Request};
    use std::os::unix::net::UnixListener;
    use std::time::{Duration, Instant};

    const WAIT_FOR_PUSH: Duration = Duration::from_secs(1);
    const POLL_STEP: Duration = Duration::from_millis(10);
    const UNLOCKED: &str = "unlocked";
    const BINDING_ACTION: &str = "exec true";
    const BINDING: &str = "dispatch exec true";
    const QUERY: &str = "locked";

    /// Write vogix-auth's state file as it does: a new file renamed over the old.
    fn write_state(dir: &Path, content: &str) {
        let staged = dir.join(".state.new");
        std::fs::write(&staged, content).expect("stage the state");
        std::fs::rename(&staged, dir.join(STATE_FILE)).expect("rename the state");
    }

    fn wait_for_push(watch: &mut LockPushWatch) -> LockPush {
        let by = Instant::now() + WAIT_FOR_PUSH;
        while Instant::now() < by {
            if watch.on_ready() == LockPush::Locked {
                return LockPush::Locked;
            }
            std::thread::sleep(POLL_STEP);
        }
        LockPush::NoPush
    }

    fn auth_dir(root: &Path) -> PathBuf {
        let dir = root.join(AUTH_DIR);
        std::fs::create_dir(&dir).expect("the vogix-auth folder");
        dir
    }

    #[test]
    fn a_pushed_lock_withholds_the_queued_dispatch() {
        let root = tempfile::tempdir().expect("a runtime folder");
        let dir = auth_dir(root.path());
        let mut watch = LockPushWatch::new(dir.clone()).expect("a watch");
        // A compositor that takes the question and never answers it.
        let socket = root.path().join(".socket.sock");
        let _compositor = UnixListener::bind(&socket).expect("bind the stub");
        let mut requests = CompositorRequests::default();
        requests.submit(socket.clone(), QUERY.to_owned(), Request::LockQuestion);
        requests.submit(
            socket,
            BINDING.to_owned(),
            Request::Dispatch(BINDING_ACTION.to_owned()),
        );
        write_state(&dir, LOCKED);
        if wait_for_push(&mut watch) == LockPush::Locked {
            requests.lock_pushed();
        }
        let outcomes = requests.take_outcomes();
        assert!(
            outcomes
                .iter()
                .any(|o| matches!(o, Outcome::Withheld(Request::Dispatch(_)))),
            "LD2PP-NOT-PUSHED: the dispatch queued behind the lock question ended as {outcomes:?}"
        );
    }

    #[test]
    fn the_watch_survives_two_lock_cycles() {
        let root = tempfile::tempdir().expect("a runtime folder");
        let dir = auth_dir(root.path());
        let mut watch = LockPushWatch::new(dir.clone()).expect("a watch");
        let mut seen = Vec::new();
        for content in [LOCKED, UNLOCKED, LOCKED, UNLOCKED, LOCKED] {
            write_state(&dir, content);
            seen.push(wait_for_push(&mut watch));
        }
        assert_eq!(
            seen,
            [
                LockPush::Locked,
                LockPush::NoPush,
                LockPush::Locked,
                LockPush::NoPush,
                LockPush::Locked
            ],
            "LD2PP-WATCH-DEAF: the pushes over two lock cycles"
        );
    }

    #[test]
    fn a_state_that_is_not_a_regular_file_is_no_push() {
        let root = tempfile::tempdir().expect("a runtime folder");
        let dir = auth_dir(root.path());
        let target = root.path().join("elsewhere");
        std::fs::write(&target, LOCKED).expect("a file that says locked");
        std::os::unix::fs::symlink(&target, dir.join(STATE_FILE)).expect("a symlinked state");
        assert_eq!(
            read_push(&dir),
            LockPush::NoPush,
            "LD2PP-FOLLOWED-LINK: a symlinked state tightened"
        );
        std::fs::remove_file(dir.join(STATE_FILE)).expect("drop the link");
        rustix::fs::mknodat(
            rustix::fs::CWD,
            dir.join(STATE_FILE),
            rustix::fs::FileType::Fifo,
            rustix::fs::Mode::RUSR | rustix::fs::Mode::WUSR,
            0,
        )
        .expect("a FIFO state");
        let (sent, read) = std::sync::mpsc::channel();
        let fifo_dir = dir.clone();
        std::thread::spawn(move || {
            let _sent = sent.send(read_push(&fifo_dir));
        });
        assert_eq!(
            read.recv_timeout(WAIT_FOR_PUSH).ok(),
            Some(LockPush::NoPush),
            "LD2PP-READ-BLOCKED: a FIFO state held the read"
        );
    }

    #[test]
    fn the_watch_rearms_when_the_folder_is_replaced() {
        let root = tempfile::tempdir().expect("a runtime folder");
        let dir = auth_dir(root.path());
        let mut watch = LockPushWatch::new(dir.clone()).expect("a watch");
        std::fs::remove_dir_all(&dir).expect("drop the folder");
        assert_eq!(wait_for_push(&mut watch), LockPush::NoPush);
        std::fs::create_dir(&dir).expect("the folder again");
        write_state(&dir, LOCKED);
        assert_eq!(
            wait_for_push(&mut watch),
            LockPush::Locked,
            "LD2PP-WATCH-NOT-REARMED: a lock after the folder came back"
        );
    }

    #[test]
    fn only_the_exact_word_tightens() {
        let root = tempfile::tempdir().expect("a runtime folder");
        let dir = auth_dir(root.path());
        for content in ["lockedx", "", "Locked", UNLOCKED] {
            write_state(&dir, content);
            assert_eq!(
                read_push(&dir),
                LockPush::NoPush,
                "{content:?} must not tighten"
            );
        }
        write_state(&dir, "locked\n");
        assert_eq!(read_push(&dir), LockPush::Locked);
        assert_eq!(read_push(&root.path().join("missing")), LockPush::NoPush);
    }
}
