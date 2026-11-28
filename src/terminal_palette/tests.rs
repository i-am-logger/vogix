//! Tests for the terminal palette push (OSC1b): sans-IO, so masters are stubs.

use super::*;
use std::path::Path;

const FIXTURE_FILE: &str = "/home/user/.config/terminal-palette/palette";

const ANSI_FIXTURE: [&str; ANSI_COLOUR_COUNT] = [
    "#101010", "#111111", "#121212", "#131313", "#141414", "#151515", "#161616", "#171717",
    "#181818", "#191919", "#1a1a1a", "#1b1b1b", "#1c1c1c", "#1d1d1d", "#1e1e1e", "#1f1f1f",
];
const FOREGROUND_FIXTURE: &str = "#171717";
const BACKGROUND_FIXTURE: &str = "#101010";
const CURSOR_FIXTURE: &str = "#1f1f1f";

fn fixture_file() -> String {
    let mut text: String = ANSI_FIXTURE
        .iter()
        .enumerate()
        .map(|(index, colour)| format!("color{index} {colour}\n"))
        .collect();
    text += &format!(
        "foreground {FOREGROUND_FIXTURE}\nbackground {BACKGROUND_FIXTURE}\ncursor {CURSOR_FIXTURE}\n"
    );
    text
}

fn osc_text(palette: &TerminalPalette) -> String {
    String::from_utf8_lossy(palette.sequence().bytes()).into_owned()
}

#[test]
fn the_app_file_parses_into_the_palette() {
    let palette = TerminalPalette::parse_file(Path::new(FIXTURE_FILE), &fixture_file())
        .expect("the fixture parses");
    let text = osc_text(&palette);
    assert!(
        text.starts_with("\x1b]4;0;rgb:10/10/10\x1b\\"),
        "ANSI 0 first, as OSC 4 with ST: {text:?}"
    );
    assert!(
        text.contains("\x1b]4;15;rgb:1f/1f/1f\x1b\\"),
        "ANSI 15: {text:?}"
    );
}

#[test]
fn one_write_carries_foreground_background_and_cursor() {
    let palette = TerminalPalette::parse_file(Path::new(FIXTURE_FILE), &fixture_file())
        .expect("the fixture parses");
    let text = osc_text(&palette);
    assert!(
        text.contains("\x1b]10;rgb:17/17/17\x1b\\"),
        "OSC 10 foreground: {text:?}"
    );
    assert!(
        text.contains("\x1b]11;rgb:10/10/10\x1b\\"),
        "OSC 11 background: {text:?}"
    );
    assert!(
        text.ends_with("\x1b]12;rgb:1f/1f/1f\x1b\\"),
        "OSC 12 cursor last: {text:?}"
    );
}

#[test]
fn a_file_missing_a_colour_is_refused() {
    let missing_cursor = fixture_file().replace(&format!("cursor {CURSOR_FIXTURE}\n"), "");
    let error = TerminalPalette::parse_file(Path::new(FIXTURE_FILE), &missing_cursor)
        .expect_err("a palette without its cursor line must not parse");
    assert_eq!(
        error.kind(),
        &PaletteFileErrorKind::MissingSlot(PaletteSlot::Cursor)
    );
}

#[test]
fn the_pty_index_comes_from_the_ptmx_fdinfo() {
    let fdinfo = "pos:\t0\nflags:\t0100002\nmnt_id:\t25\nino:\t2\ntty-index:\t7\n";
    assert_eq!(tty_index_of(fdinfo), Some(PtyIndex::new(7)));
    assert_eq!(
        tty_index_of("pos:\t0\nflags:\t02\n"),
        None,
        "a non-ptmx fd has no tty-index"
    );
}

#[test]
fn a_config_themed_emulator_is_skipped_and_multiplexers_are_pushed() {
    let themed = ["alacritty", "helix"];
    let stub = |name: &str| MasterExecutable::new(name);
    assert_eq!(
        decide(Some(&stub("alacritty")), &themed),
        PushDecision::Skip(SkipReason::ConfigThemedEmulator)
    );
    assert_eq!(decide(Some(&stub("herdr")), &themed), PushDecision::Push);
    assert_eq!(decide(Some(&stub("tmux")), &themed), PushDecision::Push);
    assert_eq!(decide(Some(&stub("foot")), &themed), PushDecision::Push);
    assert_eq!(
        decide(None, &themed),
        PushDecision::Skip(SkipReason::NoMasterFound)
    );
}

#[test]
fn an_emulator_vogix_does_not_theme_is_pushed() {
    let themed = ["helix"];
    assert_eq!(
        decide(Some(&MasterExecutable::new("alacritty")), &themed),
        PushDecision::Push
    );
}

#[test]
fn an_unknown_key_is_refused_and_the_error_names_the_file() {
    let extra = fixture_file() + "colour16 #202020\n";
    let error = TerminalPalette::parse_file(Path::new(FIXTURE_FILE), &extra)
        .expect_err("an unknown key must not parse");
    assert_eq!(
        error.kind(),
        &PaletteFileErrorKind::UnknownKey("colour16".to_string())
    );
    assert!(
        error.to_string().contains(FIXTURE_FILE),
        "the error names the file: {error}"
    );
}

#[test]
fn every_slot_name_round_trips() {
    for name in ["color0", "color15", "foreground", "background", "cursor"] {
        let slot: PaletteSlot = name.parse().expect("a slot name parses");
        assert_eq!(slot.to_string(), name);
    }
    assert!(
        "color16".parse::<PaletteSlot>().is_err(),
        "ANSI slots stop at 15"
    );
}

/// A pty for write_sequence: an owner, and how many bytes each write takes
/// (None is EAGAIN); after the script, every write takes everything.
struct FakePty {
    owner: u32,
    takes: Vec<Option<usize>>,
    received: Vec<u8>,
    writes: usize,
}

impl FakePty {
    fn new(owner: u32, takes: Vec<Option<usize>>) -> Self {
        Self {
            owner,
            takes,
            received: Vec::new(),
            writes: 0,
        }
    }
}

impl OpenPty for FakePty {
    fn is_owned_by(&self, uid: u32) -> bool {
        self.owner == uid
    }
    fn write_some(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        self.writes += 1;
        let take = if self.takes.is_empty() {
            Some(bytes.len())
        } else {
            self.takes.remove(0)
        };
        let Some(take) = take else {
            return Err(std::io::ErrorKind::WouldBlock.into());
        };
        let take = take.min(bytes.len());
        self.received.extend_from_slice(&bytes[..take]);
        Ok(take)
    }
}

const THIS_USER: u32 = 1000;
const ANOTHER_USER: u32 = 1001;
// Not a multiple of one OSC 4 entry (20 bytes), so the cut lands inside a string
const PART_OF_A_WRITE: usize = 107;

fn fixture_sequence() -> OscSequence {
    TerminalPalette::parse_file(Path::new(FIXTURE_FILE), &fixture_file())
        .expect("the fixture parses")
        .sequence()
}

#[test]
fn another_users_pty_is_never_written() {
    let mut pty = FakePty::new(ANOTHER_USER, Vec::new());
    assert_eq!(
        write_sequence(&mut pty, THIS_USER, &fixture_sequence()),
        PtyWrite::NotOurs
    );
    assert_eq!(pty.writes, 0, "the ownership check comes before any write");
}

#[test]
fn a_short_write_is_completed() {
    let sequence = fixture_sequence();
    let mut pty = FakePty::new(THIS_USER, vec![Some(PART_OF_A_WRITE), None]);
    assert_eq!(
        write_sequence(&mut pty, THIS_USER, &sequence),
        PtyWrite::Pushed
    );
    assert_eq!(
        pty.received,
        sequence.bytes(),
        "the rest is written after a short write and an EAGAIN"
    );
}

#[test]
fn a_write_that_never_completes_still_ends_the_osc_string() {
    let mut takes = vec![Some(PART_OF_A_WRITE)];
    // every attempt after the first refuses; the ST write after them is taken
    takes.extend(std::iter::repeat_n(None, MAX_WRITE_ATTEMPTS - 1));
    let mut pty = FakePty::new(THIS_USER, takes);
    assert_eq!(
        write_sequence(&mut pty, THIS_USER, &fixture_sequence()),
        PtyWrite::Truncated
    );
    assert!(
        pty.received.ends_with(STRING_TERMINATOR.as_bytes()),
        "a cut-off OSC is ended with ST so the parser recovers"
    );
}

#[test]
fn a_privileged_caller_never_pushes() {
    assert!(may_push(THIS_USER, THIS_USER), "an ordinary user pushes");
    assert!(
        !may_push(ROOT_UID, ROOT_UID),
        "root has no terminals to theme"
    );
    assert!(
        !may_push(THIS_USER, ROOT_UID),
        "a set-uid root caller does not push"
    );
    assert!(
        !may_push(ROOT_UID, THIS_USER),
        "the effective uid must be the real one"
    );
}
