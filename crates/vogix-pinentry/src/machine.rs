//! The Assuan machine: one event in, the effects it owes out.

use crate::command::{Command, Field, option_parts};
use crate::reply::{Datum, Reply, Status, WireError};
use crate::text::Text;
use crate::wire::Line;

/// The OPTIONs pinentry accepts besides the three kept (pinentry
/// `pinentry.c:1025-1253`).
const ACCEPTED_OPTIONS: &[&[u8]] = &[
    b"grab",
    b"no-grab",
    b"debug-wait",
    b"ttyalert",
    b"lc-ctype",
    b"lc-messages",
    b"owner",
    b"parent-wid",
    b"touch-file",
    b"default-ok",
    b"default-cancel",
    b"default-prompt",
    b"default-pwmngr",
    b"default-cf-visi",
    b"default-tt-visi",
    b"default-tt-hide",
    b"default-capshint",
    b"allow-external-password-cache",
    b"invisible-char",
    b"formatted-passphrase",
    b"formatted-passphrase-hint",
    b"constraints-enforce",
    b"constraints-hint-short",
    b"constraints-hint-long",
    b"constraints-error-title",
];

/// How many effects one event can owe: GETPIN's answer owes at most three
/// (a status, the PIN, OK), GETINFO's two, so this never fills.
const EFFECTS: usize = 4;

/// How much of SETDESC the dialog holds; a longer one is cut visibly.
const DESCRIPTION_LIMIT: usize = 512;

/// How much of OPTION display the machine keeps.
const DISPLAY_LIMIT: usize = 128;

/// This process's id, which the greeting and GETINFO report.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct ProcessId(u32);

impl ProcessId {
    /// The seam where the host's process id enters.
    #[must_use]
    pub const fn of(id: u32) -> Self {
        Self(id)
    }

    /// The seam where it leaves, for the encoder.
    #[must_use]
    pub const fn get(self) -> u32 {
        self.0
    }
}

/// How long the dialog may wait for the person, from SETTIMEOUT; zero waits
/// for ever.
#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub struct Seconds(u32);

impl Seconds {
    /// Wait for ever.
    pub const FOREVER: Self = Self(0);

    /// The seam where a front end reads the seconds.
    #[must_use]
    pub const fn get(self) -> u32 {
        self.0
    }

    /// SETTIMEOUT's decimal argument; anything that is not digits waits for
    /// ever, as pinentry's `atoi` would read it as zero.
    fn parse(argument: &[u8]) -> Self {
        let digits = argument.iter().take_while(|byte| byte.is_ascii_digit());
        Self(digits.fold(0_u32, |seconds, &digit| {
            seconds
                .saturating_mul(10)
                .saturating_add(u32::from(digit.wrapping_sub(b'0')))
        }))
    }
}

/// How many buttons a confirm shows.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Buttons {
    /// One, for a message: any answer is OK.
    One,
    /// OK and Cancel (and `NotOk`, when SETNOTOK named it).
    Two,
}

/// Whether GETPIN asks for the PIN twice (SETREPEAT).
#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub enum Repeat {
    /// Once.
    #[default]
    Once,
    /// Twice; the front end checks the two match.
    Twice,
}

/// What the person did, as the front end reports it. The PIN itself never
/// travels here: it is in the [`SecretPage`](crate::SecretPage).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Answer {
    /// A PIN was entered (and matched its repeat, when asked twice).
    Entered,
    /// Enter was pressed on an empty field.
    Empty,
    /// Cancel was pressed.
    Cancelled,
    /// The window was closed.
    Closed,
    /// The timeout passed.
    TimedOut,
    /// The confirm was accepted.
    Confirmed,
    /// The confirm's `NotOk` button was pressed.
    NotConfirmed,
    /// The PIN was longer than the page holds; refused, never cut.
    TooLong,
    /// The agent interrupted the question (its SIGINT).
    Interrupted,
    /// No front end can ask: none for this mode, or the terminal was refused.
    Unavailable,
}

/// One input to the machine.
#[expect(
    variant_size_differences,
    reason = "a line is one borrow, two words, and an event is passed once by value"
)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Event<'line> {
    /// A complete line from gpg-agent.
    Line(Line<'line>),
    /// A line past 1000 bytes, dropped whole.
    LineTooLong,
    /// The front end's answer to the open question.
    Answer(Answer),
    /// gpg-agent closed the connection.
    End,
}

/// What the machine owes the host.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Effect {
    /// Send this reply; [`Encoder`](crate::Encoder) makes the bytes.
    Send(Reply),
    /// Ask for a PIN with the current [`Dialog`].
    AskPin,
    /// Ask a yes or no with the current [`Dialog`].
    AskConfirm(Buttons),
    /// Send the PIN's data line from the [`SecretPage`](crate::SecretPage),
    /// then wipe the page.
    SendPin,
    /// Exit.
    Close,
}

/// Up to [`EFFECTS`] effects owed, in order.
#[derive(Clone, Copy, Debug)]
pub struct Effects {
    /// The queue.
    queued: [Option<Effect>; EFFECTS],
}

impl Effects {
    /// None owed.
    const NONE: Self = Self {
        queued: [None; EFFECTS],
    };

    /// Owes `effect` after the rest.
    fn push(&mut self, effect: Effect) {
        if let Some(slot) = self.queued.iter_mut().find(|slot| slot.is_none()) {
            *slot = Some(effect);
        }
    }
}

/// What the dialog shows, from the SET commands.
#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub struct Dialog {
    /// SETDESC: what is asking, and why.
    description: Text<DESCRIPTION_LIMIT>,
    /// SETPROMPT.
    prompt: Text<64>,
    /// SETTITLE.
    title: Text<128>,
    /// SETOK.
    ok: Text<64>,
    /// SETCANCEL.
    cancel: Text<64>,
    /// SETNOTOK.
    not_ok: Text<64>,
    /// SETERROR: why the last try failed; cleared after each question.
    error: Text<256>,
    /// SETREPEAT's prompt.
    repeat_prompt: Text<64>,
    /// SETREPEATERROR.
    repeat_error: Text<128>,
    /// SETREPEATOK.
    repeat_ok: Text<64>,
    /// Whether GETPIN asks twice.
    repeat: Repeat,
    /// SETTIMEOUT.
    timeout: Seconds,
}

impl Dialog {
    /// What is asking, and why.
    #[must_use]
    pub const fn description(&self) -> &Text<DESCRIPTION_LIMIT> {
        &self.description
    }

    /// The prompt beside the field.
    #[must_use]
    pub const fn prompt(&self) -> &Text<64> {
        &self.prompt
    }

    /// The window title.
    #[must_use]
    pub const fn title(&self) -> &Text<128> {
        &self.title
    }

    /// Why the last try failed, verbatim from gpg-agent.
    #[must_use]
    pub const fn error(&self) -> &Text<256> {
        &self.error
    }

    /// The OK, Cancel and `NotOk` labels.
    #[must_use]
    pub const fn buttons(&self) -> (&Text<64>, &Text<64>, &Text<64>) {
        (&self.ok, &self.cancel, &self.not_ok)
    }

    /// Whether to ask twice, with the repeat's prompt, error and OK texts.
    #[must_use]
    pub const fn repeat(&self) -> (Repeat, &Text<64>, &Text<128>, &Text<64>) {
        (
            self.repeat,
            &self.repeat_prompt,
            &self.repeat_error,
            &self.repeat_ok,
        )
    }

    /// How long to wait.
    #[must_use]
    pub const fn timeout(&self) -> Seconds {
        self.timeout
    }
}

/// The OPTIONs a front end needs, kept across RESET as pinentry keeps them
/// (pinentry `pinentry.c:66-115`).
#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
struct Options {
    /// ttyname: the terminal to ask on.
    tty_name: Text<256>,
    /// ttytype.
    tty_type: Text<64>,
    /// display.
    display: Text<DISPLAY_LIMIT>,
}

/// Whether the connection is still open.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Connection {
    /// Commands may come.
    Open,
    /// BYE or the end of input came; every later event is ignored.
    Closed,
}

/// What question is open.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Question {
    /// None: lines are commands.
    None,
    /// GETPIN.
    Pin,
    /// CONFIRM or MESSAGE.
    Confirm(Buttons),
}

/// The pinentry's Assuan machine.
#[derive(Debug)]
pub struct Machine {
    /// This process's id.
    process: ProcessId,
    /// The dialog's texts.
    dialog: Dialog,
    /// The kept options.
    options: Options,
    /// The open question.
    question: Question,
    /// Whether the connection is open.
    connection: Connection,
    /// What the host is owed.
    effects: Effects,
}

impl Machine {
    /// A machine owing its greeting.
    #[must_use]
    pub fn new(process: ProcessId) -> Self {
        let mut machine = Self {
            process,
            dialog: Dialog::default(),
            options: Options::default(),
            question: Question::None,
            connection: Connection::Open,
            effects: Effects::NONE,
        };
        machine.effects.push(Effect::Send(Reply::Greeting));
        machine
    }

    /// Takes one event and queues what it owes.
    pub fn handle(&mut self, event: Event<'_>) {
        if self.connection == Connection::Closed {
            return;
        }
        match event {
            Event::Line(line) => self.command(Command::of(line)),
            Event::LineTooLong => self.reply(Reply::Error(WireError::LineTooLong)),
            Event::Answer(answer) => self.answer(answer),
            Event::End => self.close(),
        }
    }

    /// Carries out one command.
    fn command(&mut self, command: Command<'_>) {
        match command {
            Command::Nothing => {}
            Command::Malformed => self.reply(Reply::Error(WireError::Syntax)),
            Command::Option(argument) => self.option(argument),
            Command::Set(field, argument) => {
                self.set(field, argument);
                self.reply(Reply::Ok);
            }
            Command::SetTimeout(argument) => {
                self.dialog.timeout = Seconds::parse(argument);
                self.reply(Reply::Ok);
            }
            Command::Acknowledge => self.reply(Reply::Ok),
            Command::GetPin => {
                self.question = Question::Pin;
                self.effects.push(Effect::AskPin);
            }
            Command::Confirm(argument) => {
                let one = argument
                    .split(|&byte| byte == b' ')
                    .any(|flag| flag == b"--one-button");
                self.confirm(if one { Buttons::One } else { Buttons::Two });
            }
            Command::Message => self.confirm(Buttons::One),
            Command::GetInfo(topic) => self.info(topic),
            Command::Reset => {
                self.dialog = Dialog::default();
                self.question = Question::None;
                self.reply(Reply::Ok);
            }
            Command::Bye => {
                self.reply(Reply::OkClosing);
                self.close();
            }
            Command::Unknown => self.reply(Reply::Error(WireError::UnknownCommand)),
        }
    }

    /// OPTION: keeps the tty and display, accepts what pinentry accepts, and
    /// refuses the rest (pinentry `pinentry.c:1025-1253`).
    fn option(&mut self, argument: &[u8]) {
        let (name, value) = option_parts(argument);
        let known = |names: &[&[u8]]| names.iter().any(|known| name.eq_ignore_ascii_case(known));
        if known(&[b"ttyname"]) {
            self.options.tty_name = Text::raw(value);
        } else if known(&[b"ttytype"]) {
            self.options.tty_type = Text::raw(value);
        } else if known(&[b"display"]) {
            self.options.display = Text::raw(value);
        } else if !known(ACCEPTED_OPTIONS) {
            self.reply(Reply::Error(WireError::UnknownOption));
            return;
        } else {
            // Accepted and not needed: pinentry accepts these too.
        }
        self.reply(Reply::Ok);
    }

    /// Stores one SET command's text.
    fn set(&mut self, field: Field, argument: &[u8]) {
        match field {
            Field::Description => self.dialog.description = Text::decoded(argument),
            Field::Prompt => self.dialog.prompt = Text::decoded(argument),
            Field::Title => self.dialog.title = Text::decoded(argument),
            Field::Ok => self.dialog.ok = Text::decoded(argument),
            Field::Cancel => self.dialog.cancel = Text::decoded(argument),
            Field::NotOk => self.dialog.not_ok = Text::decoded(argument),
            Field::Error => self.dialog.error = Text::decoded(argument),
            Field::Repeat => {
                self.dialog.repeat = Repeat::Twice;
                self.dialog.repeat_prompt = Text::decoded(argument);
            }
            Field::RepeatError => self.dialog.repeat_error = Text::decoded(argument),
            Field::RepeatOk => self.dialog.repeat_ok = Text::decoded(argument),
        }
    }

    /// Opens a confirm.
    fn confirm(&mut self, buttons: Buttons) {
        self.question = Question::Confirm(buttons);
        self.effects.push(Effect::AskConfirm(buttons));
    }

    /// GETINFO: one data line and OK, or a parameter error.
    fn info(&mut self, topic: &[u8]) {
        let datum = [
            (b"version".as_slice(), Datum::Version),
            (b"pid", Datum::Pid),
            (b"flavor", Datum::Flavor),
            (b"ttyinfo", Datum::TtyInfo),
        ]
        .into_iter()
        .find_map(|(name, datum)| topic.eq_ignore_ascii_case(name).then_some(datum));
        match datum {
            Some(found) => {
                self.reply(Reply::Data(found));
                self.reply(Reply::Ok);
            }
            None => self.reply(Reply::Error(WireError::Parameter)),
        }
    }

    /// The front end's answer to the open question (pinentry
    /// `pinentry.c:1694-1712` for GETPIN, `:1786-1810` for CONFIRM).
    fn answer(&mut self, answer: Answer) {
        let question = self.question;
        self.question = Question::None;
        self.dialog.error = Text::EMPTY;
        match (question, answer) {
            (Question::None, _) => {}
            (Question::Pin | Question::Confirm(_), Answer::Unavailable) => {
                self.reply(Reply::Error(WireError::NoPinEntry));
            }
            (Question::Pin | Question::Confirm(_), Answer::Interrupted) => {
                self.reply(Reply::Error(WireError::FullyCanceled));
            }
            (Question::Pin | Question::Confirm(Buttons::Two), Answer::TooLong) => {
                self.reply(Reply::Error(WireError::TooMuchData));
            }
            (Question::Pin, Answer::Entered | Answer::Confirmed) => {
                if self.dialog.repeat == Repeat::Twice {
                    self.reply(Reply::Status(Status::PinRepeated));
                }
                self.effects.push(Effect::SendPin);
                self.reply(Reply::Ok);
            }
            (Question::Pin | Question::Confirm(Buttons::Two), Answer::Empty)
            | (Question::Confirm(_), Answer::Entered | Answer::Confirmed)
            | (Question::Confirm(Buttons::One), _) => self.reply(Reply::Ok),
            (Question::Pin | Question::Confirm(Buttons::Two), Answer::Cancelled) => {
                self.reply(Reply::Error(WireError::Canceled));
            }
            (Question::Pin | Question::Confirm(Buttons::Two), Answer::Closed) => {
                self.reply(Reply::Status(Status::ButtonInfoClose));
                self.reply(Reply::Error(WireError::Canceled));
            }
            (Question::Pin | Question::Confirm(Buttons::Two), Answer::TimedOut) => {
                self.reply(Reply::Error(WireError::Timeout));
            }
            (Question::Pin | Question::Confirm(Buttons::Two), Answer::NotConfirmed) => {
                self.reply(Reply::Error(WireError::NotConfirmed));
            }
        }
    }

    /// Closes the connection: owes the exit, and ignores what comes after.
    fn close(&mut self) {
        self.connection = Connection::Closed;
        self.effects.push(Effect::Close);
    }

    /// Owes `reply`.
    fn reply(&mut self, reply: Reply) {
        self.effects.push(Effect::Send(reply));
    }

    /// What the host is owed, in order.
    pub fn effects(&self) -> impl Iterator<Item = Effect> + '_ {
        self.effects.queued.iter().filter_map(|slot| *slot)
    }

    /// The first owed effect, taken off the queue.
    pub fn next_effect(&mut self) -> Option<Effect> {
        let first = self.effects.queued.first_mut().and_then(Option::take);
        self.effects.queued.rotate_left(1);
        first
    }

    /// Marks every owed effect done.
    pub const fn clear_effects(&mut self) {
        self.effects = Effects::NONE;
    }

    /// What the dialog shows now.
    #[must_use]
    pub const fn dialog(&self) -> &Dialog {
        &self.dialog
    }

    /// The tty name gpg-agent gave, for the TTY front end.
    #[must_use]
    pub const fn tty_name(&self) -> &Text<256> {
        &self.options.tty_name
    }

    /// The display gpg-agent gave, for the mode rule: with one, a front end
    /// that draws is asked for, and this build has none yet.
    #[must_use]
    pub const fn display(&self) -> &Text<DISPLAY_LIMIT> {
        &self.options.display
    }

    /// The tty name, tty type and display gpg-agent gave, for GETINFO ttyinfo.
    pub(crate) fn tty_info(&self) -> [&str; 3] {
        [
            self.options.tty_name.get(),
            self.options.tty_type.get(),
            self.options.display.get(),
        ]
    }

    /// This process's id.
    pub(crate) const fn process(&self) -> ProcessId {
        self.process
    }
}
