//! The commands a line names, parsed without copying.

use crate::wire::Line;

/// A command pinentry knows, with its argument borrowed from the line
/// (pinentry `pinentry.c:1949-1969`; libassuan built-ins
/// `assuan-handler.c:407-417`).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum Command<'line> {
    /// A comment or an empty line: nothing to do.
    Nothing,
    /// A line starting with a space.
    Malformed,
    /// OPTION name[ [=] value].
    Option(&'line [u8]),
    /// One of the SET commands that store a text.
    Set(Field, &'line [u8]),
    /// SETTIMEOUT seconds.
    SetTimeout(&'line [u8]),
    /// SETKEYINFO, CLEARPASSPHRASE and NOP: acknowledged, nothing kept.
    Acknowledge,
    /// GETPIN.
    GetPin,
    /// CONFIRM [--one-button] [--focus=...].
    Confirm(&'line [u8]),
    /// MESSAGE: a confirm with one button.
    Message,
    /// GETINFO topic.
    GetInfo(&'line [u8]),
    /// RESET.
    Reset,
    /// BYE.
    Bye,
    /// Anything else.
    Unknown,
}

/// A text the dialog shows, named by the command that sets it.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum Field {
    /// SETDESC.
    Description,
    /// SETPROMPT.
    Prompt,
    /// SETTITLE.
    Title,
    /// SETOK.
    Ok,
    /// SETCANCEL.
    Cancel,
    /// SETNOTOK.
    NotOk,
    /// SETERROR.
    Error,
    /// SETREPEAT.
    Repeat,
    /// SETREPEATERROR.
    RepeatError,
    /// SETREPEATOK.
    RepeatOk,
}

impl<'line> Command<'line> {
    /// The command `line` names. Names match exactly or in any case, and the
    /// argument loses its leading spaces and tabs (libassuan
    /// `assuan-handler.c:659-687, 886-887`).
    pub(crate) fn of(line: Line<'line>) -> Self {
        let content = line.content();
        match content.first() {
            None | Some(b'#') => return Self::Nothing,
            Some(b' ' | b'\t') => return Self::Malformed,
            Some(_) => {}
        }
        let split = content
            .iter()
            .position(|&byte| byte == b' ' || byte == b'\t')
            .unwrap_or(content.len());
        let (name, rest) = content.split_at(split);
        let argument = trim_start(rest);
        let is = |known: &[u8]| name.eq_ignore_ascii_case(known);
        if is(b"OPTION") {
            Self::Option(argument)
        } else if is(b"GETPIN") {
            Self::GetPin
        } else if is(b"CONFIRM") {
            Self::Confirm(argument)
        } else if is(b"MESSAGE") {
            Self::Message
        } else if is(b"GETINFO") {
            Self::GetInfo(argument)
        } else if is(b"RESET") {
            Self::Reset
        } else if is(b"BYE") {
            Self::Bye
        } else if is(b"SETTIMEOUT") {
            Self::SetTimeout(argument)
        } else if is(b"SETKEYINFO") || is(b"CLEARPASSPHRASE") || is(b"NOP") {
            Self::Acknowledge
        } else {
            Field::of(name).map_or(Self::Unknown, |field| Self::Set(field, argument))
        }
    }
}

impl Field {
    /// The field a SET command's name sets.
    fn of(name: &[u8]) -> Option<Self> {
        [
            (b"SETDESC".as_slice(), Self::Description),
            (b"SETPROMPT", Self::Prompt),
            (b"SETTITLE", Self::Title),
            (b"SETOK", Self::Ok),
            (b"SETCANCEL", Self::Cancel),
            (b"SETNOTOK", Self::NotOk),
            (b"SETERROR", Self::Error),
            (b"SETREPEAT", Self::Repeat),
            (b"SETREPEATERROR", Self::RepeatError),
            (b"SETREPEATOK", Self::RepeatOk),
        ]
        .into_iter()
        .find_map(|(known, field)| name.eq_ignore_ascii_case(known).then_some(field))
    }
}

/// An OPTION's name and value: an optional leading "--", the name up to a
/// space or "=", then an optional "=" between spaces (libassuan
/// `assuan-handler.c:77-128`).
pub(crate) fn option_parts(argument: &[u8]) -> (&[u8], &[u8]) {
    let named = argument.strip_prefix(b"--").unwrap_or(argument);
    let split = named
        .iter()
        .position(|&byte| byte == b' ' || byte == b'=')
        .unwrap_or(named.len());
    let (name, rest) = named.split_at(split);
    let spaced = trim_start(rest);
    (name, spaced.strip_prefix(b"=").map_or(spaced, trim_start))
}

/// `bytes` without its leading spaces and tabs.
pub(crate) fn trim_start(bytes: &[u8]) -> &[u8] {
    let start = bytes
        .iter()
        .position(|&byte| byte != b' ' && byte != b'\t')
        .unwrap_or(bytes.len());
    bytes.get(start..).unwrap_or_default()
}
