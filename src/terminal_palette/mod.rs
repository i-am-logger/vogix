//! The current theme's palette, pushed to open terminals on a theme switch
//! (OSC1b, research/OSC1.md).
//!
//! The terminal-palette app's file is one `<name> #rrggbb` line per colour
//! (color0..color15, foreground, background, cursor), rendered from the
//! theme's typed colours through the console mapping. On a switch, vogix
//! writes one OSC sequence (OSC 4 per ANSI colour, OSC 10, 11, 12) into each
//! of this user's ptys. Writing to a pty's slave side is output the emulator
//! paints; the program in it never reads it.
//!
//! A pty is skipped when the process holding its master is an emulator vogix
//! themes through its own config: OSC colours outlive those emulators' config
//! reloads (alacritty, wezterm, ghostty), so a push would freeze them. A
//! multiplexer (herdr, tmux) or any other master is pushed: OSC 4 sets that
//! pane only. The master is found from `/proc/<pid>/fdinfo` (tty-index), not
//! TERM_PROGRAM, which a pane inherits from the outer emulator.

use std::collections::HashMap;
use std::fmt;
use std::fs;
use std::io::{ErrorKind, Write};
use std::os::unix::fs::{FileTypeExt, MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::str::FromStr;

use crate::machine::types::Rgb;

pub(crate) const ANSI_COLOUR_COUNT: usize = 16;

const OSC_START: &str = "\x1b]";
const STRING_TERMINATOR: &str = "\x1b\\";
const OSC_PALETTE: &str = "4";
const OSC_FOREGROUND: &str = "10";
const OSC_BACKGROUND: &str = "11";
const OSC_CURSOR: &str = "12";

/// The emulators vogix themes through their own config, by vogix app name and
/// the executables that hold their ptys' masters.
const CONFIG_THEMED_EMULATORS: &[(&str, &[&str])] = &[
    ("alacritty", &["alacritty"]),
    ("wezterm", &["wezterm-gui", "wezterm"]),
    ("baud", &["baud"]),
];

/// The colours one push carries.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct TerminalPalette {
    ansi: [Rgb; ANSI_COLOUR_COUNT],
    foreground: Rgb,
    background: Rgb,
    cursor: Rgb,
}

/// One key of the terminal-palette file: the closed set of slots.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub(crate) enum PaletteSlot {
    Ansi(AnsiIndex),
    Foreground,
    Background,
    Cursor,
}

/// An ANSI colour number, below ANSI_COLOUR_COUNT.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub(crate) struct AnsiIndex(u8);

const ANSI_SLOT_PREFIX: &str = "color";
const FOREGROUND_SLOT: &str = "foreground";
const BACKGROUND_SLOT: &str = "background";
const CURSOR_SLOT: &str = "cursor";

impl FromStr for PaletteSlot {
    type Err = String;
    fn from_str(name: &str) -> Result<Self, String> {
        match name {
            FOREGROUND_SLOT => Ok(Self::Foreground),
            BACKGROUND_SLOT => Ok(Self::Background),
            CURSOR_SLOT => Ok(Self::Cursor),
            other => other
                .strip_prefix(ANSI_SLOT_PREFIX)
                .and_then(|number| number.parse::<u8>().ok())
                .filter(|number| usize::from(*number) < ANSI_COLOUR_COUNT)
                .map(|number| Self::Ansi(AnsiIndex(number)))
                .ok_or_else(|| format!("not a terminal palette slot: {other:?}")),
        }
    }
}

impl fmt::Display for PaletteSlot {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Ansi(AnsiIndex(number)) => write!(f, "{ANSI_SLOT_PREFIX}{number}"),
            Self::Foreground => f.write_str(FOREGROUND_SLOT),
            Self::Background => f.write_str(BACKGROUND_SLOT),
            Self::Cursor => f.write_str(CURSOR_SLOT),
        }
    }
}

/// Why a terminal-palette file didn't parse.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum PaletteFileErrorKind {
    NotKeyValue(String),
    UnknownKey(String),
    BadColour { slot: PaletteSlot, reason: String },
    MissingSlot(PaletteSlot),
}

/// A terminal-palette file that didn't parse, naming the file.
#[derive(Debug)]
pub(crate) struct PaletteFileError {
    file: PathBuf,
    kind: PaletteFileErrorKind,
}

impl PaletteFileError {
    #[cfg(test)]
    pub(crate) fn kind(&self) -> &PaletteFileErrorKind {
        &self.kind
    }
}

impl fmt::Display for PaletteFileError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let file = self.file.display();
        match &self.kind {
            PaletteFileErrorKind::NotKeyValue(line) => {
                write!(f, "{file}: {line:?} is not `<slot> #rrggbb`")
            }
            PaletteFileErrorKind::UnknownKey(key) => write!(f, "{file}: unknown key {key:?}"),
            PaletteFileErrorKind::BadColour { slot, reason } => {
                write!(f, "{file}: {slot}: {reason}")
            }
            PaletteFileErrorKind::MissingSlot(slot) => write!(f, "{file}: no {slot} line"),
        }
    }
}

impl TerminalPalette {
    /// The palette in a terminal-palette app file, every slot once.
    pub(crate) fn parse_file(file: &Path, text: &str) -> Result<Self, PaletteFileError> {
        let fail = |kind| PaletteFileError {
            file: file.to_path_buf(),
            kind,
        };
        let mut slots: HashMap<PaletteSlot, Rgb> = HashMap::new();
        for line in text.lines().map(str::trim).filter(|line| !line.is_empty()) {
            let (name, colour) = line
                .split_once(' ')
                .ok_or_else(|| fail(PaletteFileErrorKind::NotKeyValue(line.to_string())))?;
            let slot: PaletteSlot = name
                .parse()
                .map_err(|_| fail(PaletteFileErrorKind::UnknownKey(name.to_string())))?;
            let rgb = colour
                .trim()
                .parse::<Rgb>()
                .map_err(|reason| fail(PaletteFileErrorKind::BadColour { slot, reason }))?;
            slots.insert(slot, rgb);
        }
        let take = |slot| {
            slots
                .get(&slot)
                .copied()
                .ok_or_else(|| fail(PaletteFileErrorKind::MissingSlot(slot)))
        };
        let ansi: Vec<Rgb> = (0..ANSI_COLOUR_COUNT)
            .map(|index| u8::try_from(index).map(|number| PaletteSlot::Ansi(AnsiIndex(number))))
            .map(|slot| take(slot.expect("ANSI_COLOUR_COUNT fits in u8")))
            .collect::<Result<_, _>>()?;
        Ok(Self {
            ansi: ansi
                .try_into()
                .expect("exactly ANSI_COLOUR_COUNT slots were taken"),
            foreground: take(PaletteSlot::Foreground)?,
            background: take(PaletteSlot::Background)?,
            cursor: take(PaletteSlot::Cursor)?,
        })
    }
}

/// The bytes of one push: a single write, so it never splits a program's own.
pub(crate) struct OscSequence(Vec<u8>);

impl OscSequence {
    pub(crate) fn bytes(&self) -> &[u8] {
        &self.0
    }
}

fn osc(command: &str, colour: Rgb) -> String {
    let (red, green, blue) = colour.channels();
    format!("{OSC_START}{command};rgb:{red:02x}/{green:02x}/{blue:02x}{STRING_TERMINATOR}")
}

impl TerminalPalette {
    pub(crate) fn sequence(&self) -> OscSequence {
        let mut text: String = self
            .ansi
            .iter()
            .enumerate()
            .map(|(index, colour)| osc(&format!("{OSC_PALETTE};{index}"), *colour))
            .collect();
        text += &osc(OSC_FOREGROUND, self.foreground);
        text += &osc(OSC_BACKGROUND, self.background);
        text += &osc(OSC_CURSOR, self.cursor);
        OscSequence(text.into_bytes())
    }
}

/// A pty's number: /dev/pts/<index>, and `tty-index` in its master's fdinfo.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub(crate) struct PtyIndex(u32);

impl PtyIndex {
    pub(crate) const fn new(index: u32) -> Self {
        Self(index)
    }
}

const TTY_INDEX_FIELD: &str = "tty-index:";

/// The pty a /dev/ptmx fd is the master of, from its fdinfo
/// (linux drivers/tty/pty.c, pty_show_fdinfo).
pub(crate) fn tty_index_of(fdinfo: &str) -> Option<PtyIndex> {
    fdinfo
        .lines()
        .find_map(|line| line.strip_prefix(TTY_INDEX_FIELD))
        .and_then(|value| value.trim().parse().ok())
        .map(PtyIndex::new)
}

/// The file name of the executable holding a pty's master.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct MasterExecutable(String);

impl MasterExecutable {
    pub(crate) fn new(name: &str) -> Self {
        Self(name.to_string())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum SkipReason {
    ConfigThemedEmulator,
    NoMasterFound,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum PushDecision {
    Push,
    Skip(SkipReason),
}

/// Whether a pty gets the push, from its master and the apps vogix themes.
pub(crate) fn decide(master: Option<&MasterExecutable>, themed_apps: &[&str]) -> PushDecision {
    let Some(MasterExecutable(name)) = master else {
        return PushDecision::Skip(SkipReason::NoMasterFound);
    };
    let config_themed = CONFIG_THEMED_EMULATORS
        .iter()
        .filter(|(app, _)| themed_apps.contains(app))
        .any(|(_, executables)| executables.contains(&name.as_str()));
    if config_themed {
        PushDecision::Skip(SkipReason::ConfigThemedEmulator)
    } else {
        PushDecision::Push
    }
}

/// What one push did.
#[derive(Debug, Default)]
pub(crate) struct PushReport {
    pub(crate) pushed: usize,
    pub(crate) skipped: usize,
}

const PROC: &str = "/proc";
const PTS: &str = "/dev/pts";
const PTMX_TARGETS: &[&str] = &["/dev/ptmx", "/dev/pts/ptmx"];

/// The executable holding each of this user's pty masters, from /proc. Other
/// users' processes can't be read, so their ptys have no master here.
fn pty_masters() -> HashMap<PtyIndex, MasterExecutable> {
    let mut masters = HashMap::new();
    let Ok(processes) = fs::read_dir(PROC) else {
        return masters;
    };
    for process in processes.flatten() {
        let process = process.path();
        let Ok(fds) = fs::read_dir(process.join("fd")) else {
            continue;
        };
        let executable = fs::read_link(process.join("exe")).ok().and_then(|exe| {
            exe.file_name()
                .map(|name| MasterExecutable::new(&name.to_string_lossy()))
        });
        for fd in fds.flatten() {
            let is_ptmx = fs::read_link(fd.path())
                .is_ok_and(|target| PTMX_TARGETS.iter().any(|ptmx| target == Path::new(ptmx)));
            let fdinfo = process.join("fdinfo").join(fd.file_name());
            if let (true, Some(executable), Some(index)) = (
                is_ptmx,
                executable.clone(),
                fs::read_to_string(fdinfo)
                    .ok()
                    .as_deref()
                    .and_then(tty_index_of),
            ) {
                masters.entry(index).or_insert(executable);
            }
        }
    }
    masters
}

/// One opened pty, as the push sees it: whose it is, and a single write.
pub(crate) trait OpenPty {
    /// Whether it is a character device owned by `uid`.
    fn is_owned_by(&self, uid: u32) -> bool;
    fn write_some(&mut self, bytes: &[u8]) -> std::io::Result<usize>;
}

impl OpenPty for fs::File {
    fn is_owned_by(&self, uid: u32) -> bool {
        self.metadata()
            .is_ok_and(|meta| meta.uid() == uid && meta.file_type().is_char_device())
    }
    fn write_some(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        self.write(bytes)
    }
}

/// How many writes one pty gets before the push gives up on it (OSC1f).
pub(crate) const MAX_WRITE_ATTEMPTS: usize = 8;

/// root: no terminals of its own to theme (OSC1g).
pub(crate) const ROOT_UID: u32 = 0;

/// Whether this process may push: not root, and not set-uid (euid == uid), so a
/// privileged vogix never paints another user's terminals (OSC1g).
pub(crate) fn may_push(uid: u32, euid: u32) -> bool {
    euid != ROOT_UID && euid == uid
}

/// What writing the sequence into one pty did.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum PtyWrite {
    Pushed,
    NotOurs,
    NotReading,
    Truncated,
}

/// Write the whole sequence into one pty, ownership first: nothing is written
/// into a pty that isn't this user's character device (root or the tty group
/// can open others'). A short write or EAGAIN is retried, at most
/// MAX_WRITE_ATTEMPTS writes; if the sequence still doesn't fit, it is ended
/// with ST, so the emulator's parser leaves the OSC string instead of
/// swallowing the program's next output (OSC1f).
pub(crate) fn write_sequence(pty: &mut impl OpenPty, uid: u32, sequence: &OscSequence) -> PtyWrite {
    if !pty.is_owned_by(uid) {
        return PtyWrite::NotOurs;
    }
    let bytes = sequence.bytes();
    let mut written = 0;
    for _ in 0..MAX_WRITE_ATTEMPTS {
        match pty.write_some(&bytes[written..]) {
            Ok(count) => {
                written += count;
                if written == bytes.len() {
                    return PtyWrite::Pushed;
                }
            }
            Err(error)
                if matches!(error.kind(), ErrorKind::WouldBlock | ErrorKind::Interrupted) => {}
            Err(_) => break,
        }
    }
    if written == 0 {
        return PtyWrite::NotReading;
    }
    // Best effort: a pty that is full may refuse this too.
    let _ = pty.write_some(STRING_TERMINATOR.as_bytes());
    PtyWrite::Truncated
}

/// Push `palette` into every pty of this user whose master `decide` allows.
pub(crate) fn push(palette: &TerminalPalette, themed_apps: &[&str]) -> PushReport {
    let masters = pty_masters();
    let sequence = palette.sequence();
    let uid = rustix::process::getuid().as_raw();
    let mut report = PushReport::default();
    let euid = rustix::process::geteuid().as_raw();
    if !may_push(uid, euid) {
        log::info!("terminal palette: not pushed, privileged caller (uid {uid}, euid {euid})");
        report.skipped = fs::read_dir(PTS).map_or(0, |ptys| {
            ptys.flatten()
                .filter(|pty| {
                    pty.file_name()
                        .to_str()
                        .is_some_and(|name| name.parse::<u32>().is_ok())
                })
                .count()
        });
        return report;
    }
    let Ok(ptys) = fs::read_dir(PTS) else {
        return report;
    };
    for pty in ptys.flatten() {
        let Some(index) = pty
            .file_name()
            .to_str()
            .and_then(|name| name.parse().ok())
            .map(PtyIndex::new)
        else {
            continue; // ptmx and anything else that isn't /dev/pts/<n>
        };
        if decide(masters.get(&index), themed_apps) != PushDecision::Push {
            report.skipped += 1;
            continue;
        }
        let opened = fs::OpenOptions::new()
            .write(true)
            .custom_flags(libc::O_NOCTTY | libc::O_NONBLOCK)
            .open(pty.path());
        let Ok(mut file) = opened else {
            report.skipped += 1;
            continue;
        };
        match write_sequence(&mut file, uid, &sequence) {
            PtyWrite::Pushed => report.pushed += 1,
            PtyWrite::NotReading => {
                log::debug!(
                    "terminal palette: {} is not reading, skipped",
                    pty.path().display()
                );
                report.skipped += 1;
            }
            PtyWrite::NotOurs | PtyWrite::Truncated => report.skipped += 1,
        }
    }
    report
}

#[cfg(test)]
mod tests;
