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
//! The PIN question is the Gate's TTY form (vogix-proposals/pinentry.html,
//! ttyA), drawn in the theme's roles as the terminal's 16 colours. A dot per
//! key needs the keys one by one, so the read leaves canonical mode under
//! security's K1-K5 (auth-surfaces.md §13): an unclear byte cancels, no
//! control byte enters the PIN, Ctrl-C is a byte, the deadline is one from
//! the first draw, and the exact settings read come back.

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
use rustix::termios::{
    self, LocalModes, OptionalActions, QueueSelector, SpecialCodeIndex, Termios,
};
use vogix_pinentry::{Answer, Buttons, Dialog, Machine, PinByte, Pushed, Seconds, SecretPage};
use zeroize::Zeroizing;

/// How long the terminal waits when gpg-agent sets no timeout (T4), so an
/// unwatched terminal is never held forever.
const DEFAULT_TIMEOUT: Duration = Duration::from_secs(120);

/// The prompt when gpg-agent sends none, as upstream's.
const DEFAULT_PROMPT: &[u8] = b"PIN";

/// What a two-button confirm reads: a short answer line.
const CONFIRM_ROOM: usize = 16;

/// The Gate's width in columns (pinentry.html ttyA).
const GATE_WIDTH: usize = 58;

/// The most dots drawn; past it the field shows an ellipsis.
const DOTS_SHOWN: usize = 24;

/// K1: the longest escape sequence skipped before it counts as unclear.
const SEQUENCE_LIMIT: usize = 16;

/// The escape key.
const ESCAPE: u8 = 0x1b;

/// The two erase bytes terminals send.
const ERASE_KEYS: [u8; 2] = [0x7f, 0x08];

/// The first byte that is not a control byte (K2).
const PRINTABLE: u8 = 0x20;

/// A read returns after one byte, with no timer between bytes (K4).
const ONE_BYTE: u8 = 1;

/// VTIME's "no timer".
const NO_TIMER: u8 = 0;

/// How far the field is above the line under the Gate.
const UP_TO_FIELD: &[u8] = b"\x1b[4A";

/// From the field to the line under the Gate.
const DOWN_PAST_GATE: &[u8] = b"\x1b[3B\r\n";

/// Clears to the end of the line.
const CLEAR_RIGHT: &[u8] = b"\x1b[K";

// The page's colour classes as SGR in the theme's ANSI slots (vogix themes:
// 1 danger, 4 link, 6 active, 8 background-bright, 15 foreground-bright;
// vogix-proposals/proposal.css:89-90).
/// Back to the terminal's foreground.
const ROLE_RESET: &[u8] = b"\x1b[0m";
/// t-act, drawn as foreground-bright.
const ROLE_BRIGHT: &[u8] = b"\x1b[97m";
/// t-fgb: foreground-bright, bold.
const ROLE_STRONG: &[u8] = b"\x1b[1;97m";
/// t-dim: background-bright.
const ROLE_DIM: &[u8] = b"\x1b[90m";
/// t-dan: danger, bold.
const ROLE_DANGER: &[u8] = b"\x1b[1;31m";
/// t-lnk: link.
const ROLE_LINK: &[u8] = b"\x1b[34m";
/// t-inv: the caret cell on active.
const ROLE_CARET: &[u8] = b"\x1b[46m \x1b[0m";

/// What one key means.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Key {
    /// A byte of the PIN.
    Byte(u8),
    /// Erase the last byte.
    Erase,
    /// Erase them all.
    Kill,
    /// The answer is in.
    Enter,
    /// The person, or an unclear byte, cancels (K1, K2).
    Cancel,
    /// A key that means nothing here, dropped (K2).
    Dropped,
}

/// Whether the field draws its caret.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Caret {
    /// While asking.
    Shown,
    /// Once answered.
    Hidden,
}

/// What the Gate's last line offers.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Offer {
    /// The PIN question.
    Unlock,
    /// A message, the blocked form.
    Close,
}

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

    /// K3: keys one by one, unechoed, with Ctrl-C and the like as bytes.
    fn keys(&self) -> Result<(), Refusal> {
        let mut keys = self.saved.clone();
        keys.local_modes.remove(
            LocalModes::ECHO
                | LocalModes::ECHOE
                | LocalModes::ECHOK
                | LocalModes::ECHONL
                | LocalModes::ICANON
                | LocalModes::ISIG
                | LocalModes::IEXTEN,
        );
        keys.special_codes[SpecialCodeIndex::VMIN] = ONE_BYTE;
        keys.special_codes[SpecialCodeIndex::VTIME] = NO_TIMER;
        termios::tcsetattr(&self.fd, OptionalActions::Now, &keys).map_err(Refusal::Settings)
    }

    /// Whether more input is already waiting, with no wait.
    fn pending(&self) -> Result<bool, Refusal> {
        let mut watched = [PollFd::new(&self.fd, PollFlags::IN)];
        let now = Timespec {
            tv_sec: 0,
            tv_nsec: 0,
        };
        poll(&mut watched, Some(&now))
            .map(|ready| ready > 0)
            .map_err(Refusal::Wait)
    }

    /// One byte, the stack copy wiped after.
    fn byte(&self) -> Result<Option<u8>, Refusal> {
        let mut byte = Zeroizing::new([0_u8; 1]);
        let count = rustix::io::read(&self.fd, &mut *byte).map_err(Refusal::Read)?;
        let [value] = *byte;
        Ok((count > 0).then_some(value))
    }

    /// K1 and K2: what the next byte means.
    fn key(&self) -> Result<Key, Refusal> {
        let Some(value) = self.byte()? else {
            return Ok(Key::Cancel);
        };
        let code = |index| self.saved.special_codes[index];
        Ok(match value {
            b'\r' | b'\n' => Key::Enter,
            ESCAPE => self.sequence()?,
            _ if ERASE_KEYS.contains(&value) || value == code(SpecialCodeIndex::VERASE) => {
                Key::Erase
            }
            _ if value == code(SpecialCodeIndex::VKILL) => Key::Kill,
            _ if value == code(SpecialCodeIndex::VEOF)
                || value == code(SpecialCodeIndex::VINTR) =>
            {
                Key::Cancel
            }
            _ if value >= PRINTABLE => Key::Byte(value),
            _ => Key::Dropped,
        })
    }

    /// K1: after ESC, `[` or `O` starts a sequence skipped to its final
    /// byte; anything else, a lone ESC, or a sequence past the limit cancels.
    fn sequence(&self) -> Result<Key, Refusal> {
        if !self.pending()? || !matches!(self.byte()?, Some(b'[' | b'O')) {
            return Ok(Key::Cancel);
        }
        for _ in 0..SEQUENCE_LIMIT {
            if !self.pending()? {
                return Ok(Key::Cancel);
            }
            if matches!(self.byte()?, Some(b'@'..=b'~')) {
                return Ok(Key::Dropped);
            }
        }
        Ok(Key::Cancel)
    }

    /// The Gate's TTY form from its top to its bottom, the field drawn
    /// empty for [`Offer::Unlock`] (T3: the description before the field).
    fn draw_gate(&self, dialog: &Dialog, prompt: &[u8], offer: Offer) -> Result<(), Refusal> {
        const WHO: &str = "gpg-agent";
        let title = dialog.title().get();
        let label = WHO.len().saturating_add(if title.is_empty() {
            0
        } else {
            title.chars().count().saturating_add(3)
        });
        self.write(ROLE_BRIGHT)?;
        self.write("\u{250f}\u{2501} ".as_bytes())?;
        self.write(ROLE_STRONG)?;
        self.write(WHO.as_bytes())?;
        self.write(ROLE_RESET)?;
        if !title.is_empty() {
            self.write(ROLE_DIM)?;
            self.write(" \u{b7} ".as_bytes())?;
            self.write(title.as_bytes())?;
        }
        self.write(ROLE_BRIGHT)?;
        self.write(b" ")?;
        for _ in 0..GATE_WIDTH.saturating_sub(label.saturating_add(5)).max(1) {
            self.write("\u{2501}".as_bytes())?;
        }
        self.write("\u{2513}\n".as_bytes())?;
        let description = dialog.description().get();
        for (index, line) in description.split('\n').enumerate() {
            if description.is_empty() {
                break;
            }
            self.margin()?;
            if index > 0 {
                self.write(ROLE_DIM)?;
            }
            self.write(line.as_bytes())?;
            self.write(ROLE_RESET)?;
            self.write(b"\n")?;
        }
        self.margin()?;
        self.write(b"\n")?;
        if offer == Offer::Unlock {
            self.field(prompt, 0, Caret::Hidden)?;
            self.write(b"\n")?;
        }
        self.margin()?;
        let error = dialog.error().get();
        if !error.is_empty() {
            self.write(ROLE_DANGER)?;
            self.write(error.as_bytes())?;
            self.write(ROLE_RESET)?;
        }
        self.write(b"\n")?;
        self.margin()?;
        self.write(ROLE_LINK)?;
        self.write("\u{23ce}".as_bytes())?;
        self.write(ROLE_RESET)?;
        if offer == Offer::Close {
            self.write(b" close\n")?;
        } else {
            self.write(b" unlock   ")?;
            self.write(ROLE_LINK)?;
            self.write(b"esc")?;
            self.write(ROLE_RESET)?;
            self.write(b" cancel\n")?;
        }
        self.write(ROLE_BRIGHT)?;
        self.write("\u{2517}".as_bytes())?;
        for _ in 0..GATE_WIDTH.saturating_sub(2) {
            self.write("\u{2501}".as_bytes())?;
        }
        self.write("\u{251b}".as_bytes())?;
        self.write(ROLE_RESET)?;
        self.write(b"\n")
    }

    /// The left border of a content line.
    fn margin(&self) -> Result<(), Refusal> {
        self.write(ROLE_DIM)?;
        self.write("\u{2503}".as_bytes())?;
        self.write(ROLE_RESET)?;
        self.write(b" ")
    }

    /// The field line, redrawn in place: the prompt, a dot per byte, the caret.
    fn field(&self, prompt: &[u8], count: usize, caret: Caret) -> Result<(), Refusal> {
        self.write(b"\r")?;
        self.margin()?;
        self.write(ROLE_BRIGHT)?;
        self.write(prompt)?;
        self.write(ROLE_RESET)?;
        self.write(b"  ")?;
        self.write(ROLE_STRONG)?;
        for dot in 0..count.min(DOTS_SHOWN) {
            self.write(if dot == 0 { "\u{25cf}" } else { " \u{25cf}" }.as_bytes())?;
        }
        if count > DOTS_SHOWN {
            self.write(" \u{2026}".as_bytes())?;
        }
        self.write(ROLE_RESET)?;
        if caret == Caret::Shown {
            self.write(ROLE_CARET)?;
        }
        self.write(CLEAR_RIGHT)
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
    terminal.keys()?;
    // T2 before T3: type-ahead is dropped before the question shows, so a
    // person typing right after the prompt loses nothing.
    terminal.flush()?;
    let shown = dialog.prompt().get().as_bytes();
    let prompt = if shown.is_empty() {
        DEFAULT_PROMPT
    } else {
        shown
    };
    // K4: one deadline from the first draw; no key moves it.
    let deadline = deadline(dialog.timeout());
    terminal.draw_gate(dialog, prompt, Offer::Unlock)?;
    terminal.write(UP_TO_FIELD)?;
    let mut count: usize = 0;
    terminal.field(prompt, count, Caret::Shown)?;
    let answer = loop {
        match terminal.wait(signal, deadline)? {
            Ready::Interrupted => break Answer::Interrupted,
            Ready::Expired => break Answer::TimedOut,
            Ready::Input => {}
        }
        match terminal.key() {
            Ok(Key::Byte(byte)) => match page.push(PinByte::of(byte)) {
                Pushed::Taken => count = count.saturating_add(1),
                // T5: refused whole, never cut.
                Pushed::Full => break Answer::TooLong,
            },
            Ok(Key::Erase) if count > 0 => {
                page.pop();
                count = count.saturating_sub(1);
            }
            Ok(Key::Kill) => {
                page.wipe();
                count = 0;
            }
            Ok(Key::Enter) if page.is_empty() => break Answer::Empty,
            Ok(Key::Enter) => break Answer::Entered,
            Ok(Key::Cancel) => break Answer::Cancelled,
            Ok(Key::Erase | Key::Dropped) | Err(Refusal::Read(Errno::INTR)) => {}
            Err(refusal) => return Err(refusal),
        }
        // A paste redraws once, after its last byte.
        if !terminal.pending()? {
            terminal.field(prompt, count, Caret::Shown)?;
        }
    };
    terminal.field(prompt, count, Caret::Hidden)?;
    terminal.write(DOWN_PAST_GATE)?;
    // T5 and T4: the rest of a refused PIN, or anything typed too late, is
    // dropped, never left for the shell.
    terminal.flush()?;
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
        // The Gate's blocked form: a message only closes.
        terminal.keys()?;
        terminal.flush()?;
        let deadline = deadline(dialog.timeout());
        terminal.draw_gate(dialog, DEFAULT_PROMPT, Offer::Close)?;
        let answer = loop {
            match terminal.wait(signal, deadline)? {
                Ready::Interrupted => break Answer::Interrupted,
                Ready::Expired => break Answer::TimedOut,
                Ready::Input => {}
            }
            if matches!(terminal.key()?, Key::Enter | Key::Cancel) {
                break Answer::Confirmed;
            }
        };
        terminal.flush()?;
        return Ok(answer);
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
