//! The host: gpg-agent's pipes, the process hardening and the page lock
//! around the sans-IO machine, and the front end that asks.
//!
//! Hardening comes first and fails closed: the process is made non-dumpable,
//! its core size limit set to zero, and the secret page locked in RAM before
//! the greeting is written or a byte is read. If any of the three fails, the
//! process exits with the reason; it never carries on unprotected, as
//! upstream's "insecure memory" warning does (docs/research/pe1-vogix-pinentry.md §5).
//!
//! Every reply goes out with one unbuffered write, so no buffer outside the
//! page ever holds the PIN's line.
//!
//! The agent's SIGINT becomes a byte on a pipe that every wait watches, so it
//! ends the conversation as an event, with the terminal restored.

mod terminal;

use core::fmt;
use core::ptr::from_ref;
use std::ffi::OsString;
use std::process::ExitCode;

use rustix::event::{PollFd, PollFlags, poll};
use rustix::fd::{AsFd as _, OwnedFd};
use rustix::io::Errno;
use rustix::pipe::{self, PipeFlags};
use rustix::process::{self, DumpableBehavior, Resource, Rlimit};
use rustix::stdio;
use signal_hook::consts::{SIGINT, SIGQUIT, SIGTERM};
use signal_hook::low_level::pipe as signal_pipe;
use vogix_pinentry::{
    Answer, Effect, Encoder, Event, Machine, ProcessId, SecretPage, Splitter, Wire,
};

/// How many bytes one read of gpg-agent's pipe takes.
const READ_SIZE: usize = 4096;

/// The environment variables that name a display.
const DISPLAY_VARIABLES: [&str; 2] = ["WAYLAND_DISPLAY", "DISPLAY"];

/// Why the pinentry stopped.
#[derive(Debug)]
enum Failure {
    /// The process could not be made non-dumpable.
    Dumpable(Errno),
    /// The core size limit could not be set to zero.
    CoreLimit(Errno),
    /// The secret page could not be locked in RAM.
    Lock(region::Error),
    /// The agent's SIGINT could not be watched.
    Signal(std::io::Error),
    /// An argument this pinentry does not take.
    Argument(OsString),
    /// Reading gpg-agent's pipe failed.
    Read(Errno),
    /// Writing to gpg-agent's pipe failed.
    Write(Errno),
    /// The agent interrupted the pinentry with SIGINT.
    Interrupted,
}

impl fmt::Display for Failure {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Dumpable(errno) => write!(f, "cannot make the process non-dumpable: {errno}"),
            Self::CoreLimit(errno) => write!(f, "cannot set the core size limit to zero: {errno}"),
            Self::Lock(error) => write!(f, "cannot lock the secret page in RAM: {error}"),
            Self::Signal(error) => write!(f, "cannot watch for SIGINT: {error}"),
            Self::Argument(argument) => {
                write!(f, "unknown argument {}", argument.to_string_lossy())
            }
            Self::Read(errno) => write!(f, "reading gpg-agent: {errno}"),
            Self::Write(errno) => write!(f, "writing to gpg-agent: {errno}"),
            Self::Interrupted => f.write_str("interrupted by the agent"),
        }
    }
}

/// Whether the conversation goes on.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Flow {
    /// More lines may come.
    Open,
    /// The machine closed it.
    Closed,
}

/// Which front end may ask (security's mode rule, auth-surfaces.md §11).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Mode {
    /// The display decides: with one, a front end that draws, which this
    /// build does not have yet; without one, the terminal.
    Choose,
    /// `--mode tty`: the terminal, even with a display.
    Terminal,
}

/// Whether the pinentry was given a display.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Display {
    /// No display anywhere.
    Absent,
    /// `--display`, or a display variable in the environment.
    Present,
}

/// What the command line and the environment say.
#[derive(Clone, Copy, Debug)]
struct Setting {
    /// The mode asked for.
    mode: Mode,
    /// The display from outside the protocol.
    display: Display,
}

/// The host's side of a conversation: the page, the codec and the signal.
struct Host<'page> {
    /// The machine.
    machine: Machine,
    /// The reply encoder.
    encoder: Encoder,
    /// The secret page.
    page: &'page mut SecretPage,
    /// The read end of the SIGINT pipe.
    signal: OwnedFd,
    /// How the front end is chosen.
    setting: Setting,
}

fn main() -> ExitCode {
    let mut page = SecretPage::new();
    let outcome = harden().and_then(|()| {
        let guard =
            region::lock(from_ref(&page), size_of::<SecretPage>()).map_err(Failure::Lock)?;
        let served = watch_interrupt()
            .and_then(|signal| Ok((signal, setting()?)))
            .and_then(|(signal, setting)| serve(&mut page, signal, setting));
        page.wipe();
        drop(guard);
        served
    });
    match outcome {
        Ok(()) => ExitCode::SUCCESS,
        Err(failure) => {
            eprintln!("vogix-pinentry: {failure}");
            ExitCode::FAILURE
        }
    }
}

/// Makes the process non-dumpable and its core limit zero, soft and hard.
fn harden() -> Result<(), Failure> {
    process::set_dumpable_behavior(DumpableBehavior::NotDumpable).map_err(Failure::Dumpable)?;
    process::setrlimit(
        Resource::Core,
        Rlimit {
            current: Some(0),
            maximum: Some(0),
        },
    )
    .map_err(Failure::CoreLimit)
}

/// Turns SIGINT, SIGTERM and SIGQUIT into a byte on a pipe; returns the read end.
fn watch_interrupt() -> Result<OwnedFd, Failure> {
    let (reader, writer) = pipe::pipe_with(PipeFlags::CLOEXEC)
        .map_err(|errno| Failure::Signal(std::io::Error::from(errno)))?;
    // SIGINT is the agent's; SIGTERM and SIGQUIT come from outside. Each
    // ends the wait the same way, so no stop leaves the terminal's echo off.
    for signal in [SIGTERM, SIGQUIT] {
        let copy = writer.try_clone().map_err(Failure::Signal)?;
        let _watched = signal_pipe::register(signal, copy).map_err(Failure::Signal)?;
    }
    let _watched = signal_pipe::register(SIGINT, writer).map_err(Failure::Signal)?;
    Ok(reader)
}

/// Reads `--mode tty` and gpg-agent's `--display` from the command line, and
/// the display variables from the environment.
fn setting() -> Result<Setting, Failure> {
    let mut setting = Setting {
        mode: Mode::Choose,
        display: Display::Absent,
    };
    let mut arguments = std::env::args_os().skip(1);
    while let Some(argument) = arguments.next() {
        let value = arguments.next();
        match (
            argument.to_str(),
            value.as_ref().and_then(|text| text.to_str()),
        ) {
            (Some("--mode"), Some("tty")) => setting.mode = Mode::Terminal,
            (Some("--display"), Some(display)) if !display.is_empty() => {
                setting.display = Display::Present;
            }
            (Some("--display"), Some(_)) => {}
            _ => return Err(Failure::Argument(argument)),
        }
    }
    if DISPLAY_VARIABLES
        .iter()
        .any(|name| std::env::var_os(name).is_some_and(|value| !value.is_empty()))
    {
        setting.display = Display::Present;
    }
    Ok(setting)
}

/// Serves gpg-agent until it says BYE, closes the pipe, or sends SIGINT.
fn serve(page: &mut SecretPage, signal: OwnedFd, setting: Setting) -> Result<(), Failure> {
    let id = u32::try_from(process::getpid().as_raw_nonzero().get()).unwrap_or_default();
    let mut host = Host {
        machine: Machine::new(ProcessId::of(id)),
        encoder: Encoder::new(),
        page,
        signal,
        setting,
    };
    let mut splitter = Splitter::new();
    let mut buffer = [0_u8; READ_SIZE];
    if host.drain()? == Flow::Closed {
        return Ok(());
    }
    loop {
        host.wait_for_agent()?;
        let read = rustix::io::read(stdio::stdin(), &mut buffer).map_err(Failure::Read)?;
        if read == 0 {
            host.machine.handle(Event::End);
            return host.drain().map(drop);
        }
        let mut wire = Wire::of(buffer.get(..read).unwrap_or_default());
        while let Some(event) = splitter.push(&mut wire) {
            host.machine.handle(event);
            if host.drain()? == Flow::Closed {
                return Ok(());
            }
        }
    }
}

impl Host<'_> {
    /// Waits until gpg-agent's pipe has input; SIGINT ends the wait as a failure.
    fn wait_for_agent(&self) -> Result<(), Failure> {
        loop {
            let stdin = stdio::stdin();
            let mut watched = [
                PollFd::new(&self.signal, PollFlags::IN),
                PollFd::new(&stdin, PollFlags::IN),
            ];
            match poll(&mut watched, None) {
                Err(Errno::INTR) | Ok(0) => {}
                Err(errno) => return Err(Failure::Read(errno)),
                Ok(_) => {
                    let [interrupt, input] = &watched;
                    if !interrupt.revents().is_empty() {
                        return Err(Failure::Interrupted);
                    }
                    if !input.revents().is_empty() {
                        return Ok(());
                    }
                }
            }
        }
    }

    /// Does what the machine owes until it owes nothing.
    fn drain(&mut self) -> Result<Flow, Failure> {
        while let Some(effect) = self.machine.next_effect() {
            match effect {
                Effect::Send(reply) => write_all(self.encoder.encode(reply, &self.machine))?,
                Effect::SendPin => {
                    let written = write_all(self.page.reply());
                    self.page.wipe();
                    written?;
                }
                Effect::AskPin => {
                    let answer = if self.terminal_may_ask() {
                        terminal::ask_pin(&self.machine, self.page, self.signal.as_fd())
                    } else {
                        Answer::Unavailable
                    };
                    self.machine.handle(Event::Answer(answer));
                }
                Effect::AskConfirm(buttons) => {
                    let answer = if self.terminal_may_ask() {
                        terminal::ask_confirm(&self.machine, buttons, self.signal.as_fd())
                    } else {
                        Answer::Unavailable
                    };
                    self.machine.handle(Event::Answer(answer));
                }
                Effect::Close => return Ok(Flow::Closed),
            }
        }
        Ok(Flow::Open)
    }

    /// The mode rule: the terminal asks only when gpg-agent named one, and,
    /// unless `--mode tty` forces it, only when there is no display. With a
    /// display, the front end that draws comes in a later row; until then
    /// a display is an error, never a silent fall back to the terminal.
    fn terminal_may_ask(&self) -> bool {
        let named = !self.machine.tty_name().get().is_empty();
        let display = if self.machine.display().get().is_empty() {
            self.setting.display
        } else {
            Display::Present
        };
        match (self.setting.mode, display) {
            (Mode::Terminal, _) | (Mode::Choose, Display::Absent) => named,
            (Mode::Choose, Display::Present) => false,
        }
    }
}

/// Writes all of `bytes` to gpg-agent with unbuffered writes.
fn write_all(bytes: &[u8]) -> Result<(), Failure> {
    let mut rest = bytes;
    while !rest.is_empty() {
        let written = rustix::io::write(stdio::stdout(), rest).map_err(Failure::Write)?;
        rest = rest.get(written..).unwrap_or_default();
    }
    Ok(())
}
