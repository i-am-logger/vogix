//! The TTY front end: asks on the terminal gpg-agent named, with the guards
//! of security's PE1 read (auth-surfaces.md §11, T1-T6).
//!
//! - T1: the terminal is opened with `O_NOCTTY` and used only if it is a tty
//!   whose owner is this process's effective user.
//! - T2: pending input is flushed before the question is written, with no
//!   read in between, so type-ahead is never a PIN.
//! - T3: the error, then the full description, then the prompt are written
//!   first, so the terminal shows what is asking.
//! - T4: SETTIMEOUT is honoured; without one, [`DEFAULT_TIMEOUT`] applies.
//! - T5: a line longer than the page holds is refused, never cut, since a
//!   cut PIN spends one of the card's tries.
//! - T6: the terminal's settings come back on every path, the agent's SIGINT
//!   included: [`Terminal`] restores them when dropped, and the signal is a
//!   readable pipe the wait watches, not a handler that exits.
//!
//! Like upstream's pinentry-tty for a PIN (`tty/pinentry-tty.c:67-82`), the
//! terminal stays in canonical mode with echo off, so the kernel edits the
//! line and one read hands over the whole line into the page.

#![expect(
    clippy::disallowed_types,
    reason = "the terminal's timeout reads the host's clock, at the app edge; the machine never sees it (rust-rules 2)"
)]

use core::fmt;
use core::time::Duration;
use std::time::Instant;

use rustix::event::{PollFd, PollFlags, Timespec, poll};
use rustix::fd::{BorrowedFd, OwnedFd};
use rustix::fs::{Mode, OFlags};
use rustix::io::Errno;
use rustix::termios::{self, LocalModes, OptionalActions, QueueSelector, Termios};
use vogix_pinentry::{Answer, Buttons, Dialog, LineRead, Machine, Seconds, SecretPage};

/// How long the terminal waits when gpg-agent sets no timeout (T4), so an
/// unwatched terminal is never held forever.
const DEFAULT_TIMEOUT: Duration = Duration::from_secs(120);

/// The prompt when gpg-agent sends none, as upstream's.
const DEFAULT_PROMPT: &[u8] = b"PIN";

/// What a two-button confirm reads: a short answer line.
const CONFIRM_ROOM: usize = 16;

/// Why the terminal cannot ask.
#[derive(Debug)]
enum Refusal {
    /// Opening it failed.
    Open(Errno),
    /// It is not a tty.
    NotATerminal,
    /// Its owner is someone else.
    NotOurs,
    /// Its settings could not be read or changed.
    Settings(Errno),
    /// Writing the question failed.
    Write(Errno),
    /// Reading the answer failed.
    Read(Errno),
    /// The read reported more than its room.
    Overfilled,
    /// Waiting for input failed.
    Wait(Errno),
    /// The agent asked for a repeated entry, which this front end cannot
    /// check yet; it refuses rather than claim a match it did not see.
    Repeat,
}

impl fmt::Display for Refusal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Open(errno) => write!(f, "cannot open it: {errno}"),
            Self::NotATerminal => f.write_str("it is not a tty"),
            Self::NotOurs => f.write_str("it belongs to another user"),
            Self::Settings(errno) => write!(f, "cannot set it up: {errno}"),
            Self::Write(errno) => write!(f, "cannot write to it: {errno}"),
            Self::Read(errno) => write!(f, "cannot read it: {errno}"),
            Self::Overfilled => f.write_str("a read reported more than its room"),
            Self::Wait(errno) => write!(f, "cannot wait on it: {errno}"),
            Self::Repeat => f.write_str("a repeated entry is not supported yet"),
        }
    }
}

/// What ended a wait.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Ready {
    /// The terminal has input.
    Input,
    /// The agent's SIGINT came.
    Interrupted,
    /// The timeout passed.
    Expired,
}

/// The terminal, opened and checked, with the settings it had.
struct Terminal {
    /// The open terminal.
    fd: OwnedFd,
    /// Its settings before this front end touched them.
    saved: Termios,
}

impl Drop for Terminal {
    fn drop(&mut self) {
        // T6: put the settings back on every path; a failure here leaves
        // nothing else to try.
        let _restored = termios::tcsetattr(&self.fd, OptionalActions::Now, &self.saved);
    }
}

impl Terminal {
    /// T1: opens `name` without making it the controlling terminal, and keeps
    /// it only if it is a tty that belongs to this process's user.
    fn open(name: &str) -> Result<Self, Refusal> {
        let fd = rustix::fs::open(
            name,
            OFlags::RDWR | OFlags::NOCTTY | OFlags::CLOEXEC,
            Mode::empty(),
        )
        .map_err(Refusal::Open)?;
        if !termios::isatty(&fd) {
            return Err(Refusal::NotATerminal);
        }
        let stat = rustix::fs::fstat(&fd).map_err(Refusal::Open)?;
        if stat.st_uid != rustix::process::geteuid().as_raw() {
            return Err(Refusal::NotOurs);
        }
        let saved = termios::tcgetattr(&fd).map_err(Refusal::Settings)?;
        Ok(Self { fd, saved })
    }

    /// Turns echo off and keeps the kernel's line editing.
    fn quiet(&self) -> Result<(), Refusal> {
        let mut quiet = self.saved.clone();
        quiet
            .local_modes
            .remove(LocalModes::ECHO | LocalModes::ECHOE | LocalModes::ECHOK | LocalModes::ECHONL);
        quiet.local_modes.insert(LocalModes::ICANON);
        termios::tcsetattr(&self.fd, OptionalActions::Now, &quiet).map_err(Refusal::Settings)
    }

    /// Writes all of `bytes` to the terminal.
    fn write(&self, bytes: &[u8]) -> Result<(), Refusal> {
        let mut rest = bytes;
        while !rest.is_empty() {
            let written = rustix::io::write(&self.fd, rest).map_err(Refusal::Write)?;
            rest = rest.get(written..).unwrap_or_default();
        }
        Ok(())
    }

    /// T2: drops whatever was typed before the question.
    fn flush(&self) -> Result<(), Refusal> {
        termios::tcflush(&self.fd, QueueSelector::IFlush).map_err(Refusal::Settings)
    }

    /// T3: the error, then the description, then `prompt`, ending in a colon
    /// or question mark and a space.
    fn ask(&self, dialog: &Dialog, prompt: &[u8]) -> Result<(), Refusal> {
        let error = dialog.error().get();
        if !error.is_empty() {
            self.write(error.as_bytes())?;
            self.write(b"\n")?;
        }
        let description = dialog.description().get();
        let shown = if description.is_empty() {
            dialog.title().get()
        } else {
            description
        };
        if !shown.is_empty() {
            self.write(shown.as_bytes())?;
            self.write(b"\n")?;
        }
        self.write(prompt)?;
        if !matches!(prompt.last(), Some(b':' | b'?')) {
            self.write(b":")?;
        }
        self.write(b" ")
    }

    /// T4 and T6: waits for input, the agent's SIGINT or the deadline.
    fn wait(&self, signal: BorrowedFd<'_>, deadline: Instant) -> Result<Ready, Refusal> {
        loop {
            let left = deadline.saturating_duration_since(Instant::now());
            if left.is_zero() {
                return Ok(Ready::Expired);
            }
            let timeout = Timespec {
                tv_sec: i64::try_from(left.as_secs()).unwrap_or(i64::MAX),
                tv_nsec: i64::from(left.subsec_nanos()),
            };
            let mut watched = [
                PollFd::new(&signal, PollFlags::IN),
                PollFd::new(&self.fd, PollFlags::IN),
            ];
            match poll(&mut watched, Some(&timeout)) {
                Err(Errno::INTR) | Ok(0) => {}
                Err(errno) => return Err(Refusal::Wait(errno)),
                Ok(_) => {
                    let [interrupt, input] = &watched;
                    if !interrupt.revents().is_empty() {
                        return Ok(Ready::Interrupted);
                    }
                    if !input.revents().is_empty() {
                        return Ok(Ready::Input);
                    }
                }
            }
        }
    }
}

/// When the question gives up: SETTIMEOUT's seconds, or the default.
fn deadline(timeout: Seconds) -> Instant {
    let wait = match timeout.get() {
        0 => DEFAULT_TIMEOUT,
        seconds => Duration::from_secs(u64::from(seconds)),
    };
    Instant::now()
        .checked_add(wait)
        .unwrap_or_else(Instant::now)
}

/// Says why the terminal could not ask, without any of the input.
fn refused(refusal: &Refusal) -> Answer {
    eprintln!("vogix-pinentry: the terminal cannot ask: {refusal}");
    Answer::Unavailable
}

/// Asks for the PIN on the terminal gpg-agent named, into `page`.
pub(crate) fn ask_pin(machine: &Machine, page: &mut SecretPage, signal: BorrowedFd<'_>) -> Answer {
    let answer = read_pin(machine, page, signal).unwrap_or_else(|refusal| refused(&refusal));
    if answer != Answer::Entered {
        page.wipe();
    }
    answer
}

/// The PIN question, every guard in order.
fn read_pin(
    machine: &Machine,
    page: &mut SecretPage,
    signal: BorrowedFd<'_>,
) -> Result<Answer, Refusal> {
    let dialog = machine.dialog();
    if dialog.repeat().0 == vogix_pinentry::Repeat::Twice {
        return Err(Refusal::Repeat);
    }
    let terminal = Terminal::open(machine.tty_name().get())?;
    terminal.quiet()?;
    // T2 before T3: type-ahead is dropped before the question shows, so a
    // person typing right after the prompt loses nothing.
    terminal.flush()?;
    let prompt = dialog.prompt().get().as_bytes();
    terminal.ask(
        dialog,
        if prompt.is_empty() {
            DEFAULT_PROMPT
        } else {
            prompt
        },
    )?;
    let deadline = deadline(dialog.timeout());
    let answer = loop {
        match terminal.wait(signal, deadline)? {
            Ready::Interrupted => break Answer::Interrupted,
            Ready::Expired => break Answer::TimedOut,
            Ready::Input => {}
        }
        let read = page.read_line(|mut space| {
            let count = rustix::io::read(&terminal.fd, space.bytes()).map_err(Refusal::Read)?;
            space
                .filled(count)
                .map_err(|_overfilled| Refusal::Overfilled)
        });
        match read {
            Ok(LineRead::Complete) if page.is_empty() => break Answer::Empty,
            Ok(LineRead::Complete) => break Answer::Entered,
            Ok(LineRead::Partial) | Err(Refusal::Read(Errno::INTR)) => {}
            Ok(LineRead::TooLong) => break Answer::TooLong,
            Ok(LineRead::EndOfInput) => break Answer::Cancelled,
            Err(refusal) => return Err(refusal),
        }
    };
    // T5 and T4: the rest of a refused line, or anything typed too late, is
    // dropped, never left for the shell.
    terminal.flush()?;
    terminal.write(b"\n")?;
    Ok(answer)
}

/// Asks a CONFIRM or MESSAGE on the terminal gpg-agent named.
pub(crate) fn ask_confirm(machine: &Machine, buttons: Buttons, signal: BorrowedFd<'_>) -> Answer {
    read_confirm(machine, buttons, signal).unwrap_or_else(|refusal| refused(&refusal))
}

/// The confirm question: one button only shows it; two read a yes or no.
fn read_confirm(
    machine: &Machine,
    buttons: Buttons,
    signal: BorrowedFd<'_>,
) -> Result<Answer, Refusal> {
    let dialog = machine.dialog();
    let terminal = Terminal::open(machine.tty_name().get())?;
    if buttons == Buttons::One {
        terminal.ask(dialog, b"OK?")?;
        terminal.write(b"\n")?;
        return Ok(Answer::Confirmed);
    }
    terminal.flush()?;
    terminal.ask(dialog, b"Confirm (y/N)?")?;
    let answer = match terminal.wait(signal, deadline(dialog.timeout()))? {
        Ready::Interrupted => Answer::Interrupted,
        Ready::Expired => Answer::TimedOut,
        Ready::Input => {
            let mut line = [0_u8; CONFIRM_ROOM];
            let count = rustix::io::read(&terminal.fd, &mut line).map_err(Refusal::Read)?;
            let typed = line.get(..count).unwrap_or_default();
            let word = typed.strip_suffix(b"\n").unwrap_or(typed);
            if count == 0 {
                Answer::Cancelled
            } else if word.eq_ignore_ascii_case(b"y") || word.eq_ignore_ascii_case(b"yes") {
                Answer::Confirmed
            } else {
                Answer::NotConfirmed
            }
        }
    };
    terminal.flush()?;
    Ok(answer)
}
