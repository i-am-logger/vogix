//! What the pinentry says to gpg-agent, and the bytes each reply is.

use crate::machine::Machine;

/// The longest line the encoder writes: 1000 bytes and LF (libassuan
/// `assuan.h.in:80`).
const LINE_LIMIT: usize = 1001;

/// Why a command failed, as gpg-agent reads it: by its number alone.
///
/// The agent reads only the number (libassuan `client.c:271-272`). Each number
/// is a source and a code (libgpg-error `gpg-error.h.in:110-145`): pinentry's
/// own errors carry source 5, libassuan's carry source 32 (`err-sources.h.in:37,55`).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum WireError {
    /// The person cancelled (`GPG_ERR_CANCELED`, 99).
    Canceled,
    /// The person answered no (`GPG_ERR_NOT_CONFIRMED`, 114).
    NotConfirmed,
    /// The dialog timed out (`GPG_ERR_TIMEOUT`, 62).
    Timeout,
    /// An OPTION this pinentry does not know (`GPG_ERR_UNKNOWN_OPTION`, 174).
    UnknownOption,
    /// A GETINFO topic this pinentry does not know (`GPG_ERR_ASS_PARAMETER`, 280).
    Parameter,
    /// A command this pinentry does not know (`GPG_ERR_ASS_UNKNOWN_CMD`, 275).
    UnknownCommand,
    /// A line that starts with a space (`GPG_ERR_ASS_SYNTAX`, 276).
    Syntax,
    /// A line past 1000 bytes (`GPG_ERR_ASS_LINE_TOO_LONG`, 263).
    LineTooLong,
    /// A PIN longer than the page holds (`GPG_ERR_ASS_TOO_MUCH_DATA`, 273): the
    /// agent asks again with "PIN too long" (gnupg `agent/call-pinentry.c:1586-1588`).
    TooMuchData,
    /// The agent interrupted the question (`GPG_ERR_FULLY_CANCELED`, 198), as
    /// upstream answers its SIGINT (pinentry `tty/pinentry-tty.c:386-391`).
    FullyCanceled,
    /// No front end can ask (`GPG_ERR_NO_PIN_ENTRY`, 85).
    NoPinEntry,
}

impl WireError {
    /// The number on the wire, as decimal text.
    const fn decimal(self) -> &'static str {
        match self {
            Self::Canceled => "83886179",
            Self::NotConfirmed => "83886194",
            Self::Timeout => "83886142",
            Self::UnknownOption => "83886254",
            Self::Parameter => "83886360",
            Self::UnknownCommand => "536871187",
            Self::Syntax => "536871188",
            Self::LineTooLong => "536871175",
            Self::TooMuchData => "83886353",
            Self::FullyCanceled => "83886278",
            Self::NoPinEntry => "83886165",
        }
    }

    /// The text after the number, libgpg-error's own words
    /// (`err-codes.h.in`) and its source.
    const fn words(self) -> &'static str {
        match self {
            Self::Canceled => "Operation cancelled <Pinentry>",
            Self::NotConfirmed => "Not confirmed <Pinentry>",
            Self::Timeout => "Timeout <Pinentry>",
            Self::UnknownOption => "Unknown option <Pinentry>",
            Self::Parameter => "IPC parameter error <Pinentry>",
            Self::UnknownCommand => "Unknown IPC command <User defined source 1>",
            Self::Syntax => "IPC syntax error <User defined source 1>",
            Self::LineTooLong => "Line passed to IPC too long <User defined source 1>",
            Self::TooMuchData => "Too much data for IPC layer <Pinentry>",
            Self::FullyCanceled => "Operation fully cancelled <Pinentry>",
            Self::NoPinEntry => "No pinentry <Pinentry>",
        }
    }

    /// The seam where an error's number leaves the type system: source and
    /// code, composed as libgpg-error composes them.
    ///
    /// ```rust
    /// use vogix_pinentry::WireError;
    ///
    /// assert_eq!(WireError::Canceled.get(), 83_886_179);
    /// ```
    #[must_use]
    pub fn get(self) -> u32 {
        self.decimal().bytes().fold(0_u32, |number, digit| {
            number
                .saturating_mul(10)
                .saturating_add(u32::from(digit.wrapping_sub(b'0')))
        })
    }
}

/// A status line, sent before the reply it explains.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Status {
    /// The two entries of a repeated PIN matched (pinentry `pinentry.c:1703-1704`).
    PinRepeated,
    /// The window was closed rather than cancelled (pinentry `pinentry.c:1694-1695`).
    ButtonInfoClose,
}

/// What a GETINFO asks for.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Datum {
    /// This pinentry's version.
    Version,
    /// Its process id.
    Pid,
    /// Its kind, "vogix".
    Flavor,
    /// The tty name, tty type and display it was given.
    TtyInfo,
}

/// One reply to gpg-agent.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Reply {
    /// The greeting, first on the wire.
    Greeting,
    /// Done.
    Ok,
    /// Done, and the connection closes (BYE).
    OkClosing,
    /// Failed, with the reason.
    Error(WireError),
    /// A status line.
    Status(Status),
    /// A data line for GETINFO; an `Ok` follows it.
    Data(Datum),
}

/// Writes each reply into one fixed line, so a reply costs no allocation.
#[derive(Debug)]
pub struct Encoder {
    /// The line being written.
    line: [u8; LINE_LIMIT],
    /// How much of `line` is written.
    written: usize,
}

impl Default for Encoder {
    fn default() -> Self {
        Self::new()
    }
}

impl Encoder {
    /// An empty encoder.
    #[must_use]
    pub const fn new() -> Self {
        Self {
            line: [0; LINE_LIMIT],
            written: 0,
        }
    }

    /// The seam where a reply leaves as bytes: `reply` as one line, LF-ended,
    /// reading what it reports from `machine`.
    pub fn encode(&mut self, reply: Reply, machine: &Machine) -> &[u8] {
        self.written = 0;
        match reply {
            Reply::Greeting => {
                self.put(b"OK Pleased to meet you, process ");
                self.number(machine.process().get());
            }
            Reply::Ok => self.put(b"OK"),
            Reply::OkClosing => self.put(b"OK closing connection"),
            Reply::Error(error) => {
                self.put(b"ERR ");
                self.put(error.decimal().as_bytes());
                self.put(b" ");
                self.put(error.words().as_bytes());
            }
            Reply::Status(Status::PinRepeated) => self.put(b"S PIN_REPEATED"),
            Reply::Status(Status::ButtonInfoClose) => self.put(b"S BUTTON_INFO close"),
            Reply::Data(datum) => {
                self.put(b"D ");
                self.datum(datum, machine);
            }
        }
        self.put(b"\n");
        self.line.get(..self.written).unwrap_or_default()
    }

    /// Writes what a GETINFO asked for, escaped for a data line.
    fn datum(&mut self, datum: Datum, machine: &Machine) {
        match datum {
            Datum::Version => self.put(env!("CARGO_PKG_VERSION").as_bytes()),
            Datum::Pid => self.number(machine.process().get()),
            Datum::Flavor => self.put(b"vogix"),
            Datum::TtyInfo => {
                for (index, value) in machine.tty_info().into_iter().enumerate() {
                    if index > 0 {
                        self.put(b" ");
                    }
                    if value.is_empty() {
                        self.put(b"-");
                    } else {
                        self.escaped(value.as_bytes());
                    }
                }
                self.put(b" - - -");
            }
        }
    }

    /// Writes `bytes` with `%`, CR and LF escaped, as a data line needs
    /// (libassuan `assuan.texi:266-271`).
    fn escaped(&mut self, bytes: &[u8]) {
        for &byte in bytes {
            match byte {
                b'%' => self.put(b"%25"),
                b'\r' => self.put(b"%0D"),
                b'\n' => self.put(b"%0A"),
                other => self.put(&[other]),
            }
        }
    }

    /// Writes `value` in decimal.
    fn number(&mut self, value: u32) {
        let mut digits = [0_u8; 10];
        let mut start = digits.len();
        let mut rest = value;
        loop {
            start = start.saturating_sub(1);
            if let Some(slot) = digits.get_mut(start) {
                *slot = b'0'.saturating_add(
                    u8::try_from(rest.checked_rem(10).unwrap_or_default()).unwrap_or_default(),
                );
            }
            rest = rest.checked_div(10).unwrap_or_default();
            if rest == 0 || start == 0 {
                break;
            }
        }
        self.put(digits.get(start..).unwrap_or_default());
    }

    /// Appends `bytes`, up to the line's limit; a reply never needs more.
    fn put(&mut self, bytes: &[u8]) {
        let start = self.written;
        let stop = start.saturating_add(bytes.len()).min(LINE_LIMIT);
        if let (Some(slot), Some(source)) = (
            self.line.get_mut(start..stop),
            bytes.get(..stop.saturating_sub(start)),
        ) {
            slot.copy_from_slice(source);
            self.written = stop;
        }
    }
}
