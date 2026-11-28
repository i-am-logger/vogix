//! The host: gpg-agent's pipes, the process hardening and the page lock
//! around the sans-IO machine.
//!
//! Hardening comes first and fails closed: the process is made non-dumpable,
//! its core size limit set to zero, and the secret page locked in RAM before
//! the greeting is written or a byte is read. If any of the three fails, the
//! process exits with the reason; it never carries on unprotected, as
//! upstream's "insecure memory" warning does (docs/research/pe1-vogix-pinentry.md §5).
//!
//! Every reply goes out with one unbuffered write, so no buffer outside the
//! page ever holds the PIN's line.

use core::fmt;
use core::ptr::from_ref;
use std::process::ExitCode;

use rustix::io::Errno;
use rustix::process::{self, DumpableBehavior, Resource, Rlimit};
use rustix::stdio;
use vogix_pinentry::{
    Answer, Effect, Encoder, Event, Machine, ProcessId, SecretPage, Splitter, Wire,
};

/// How many bytes one read of gpg-agent's pipe takes.
const READ_SIZE: usize = 4096;

/// Why the pinentry stopped.
#[derive(Debug)]
enum Failure {
    /// The process could not be made non-dumpable.
    Dumpable(Errno),
    /// The core size limit could not be set to zero.
    CoreLimit(Errno),
    /// The secret page could not be locked in RAM.
    Lock(region::Error),
    /// Reading gpg-agent's pipe failed.
    Read(Errno),
    /// Writing to gpg-agent's pipe failed.
    Write(Errno),
}

impl fmt::Display for Failure {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Dumpable(errno) => write!(f, "cannot make the process non-dumpable: {errno}"),
            Self::CoreLimit(errno) => write!(f, "cannot set the core size limit to zero: {errno}"),
            Self::Lock(error) => write!(f, "cannot lock the secret page in RAM: {error}"),
            Self::Read(errno) => write!(f, "reading gpg-agent: {errno}"),
            Self::Write(errno) => write!(f, "writing to gpg-agent: {errno}"),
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

fn main() -> ExitCode {
    let mut page = SecretPage::new();
    let outcome = harden().and_then(|()| {
        let guard =
            region::lock(from_ref(&page), size_of::<SecretPage>()).map_err(Failure::Lock)?;
        let served = serve(&mut page);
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

/// Serves gpg-agent until it says BYE or closes the pipe.
fn serve(page: &mut SecretPage) -> Result<(), Failure> {
    let id = u32::try_from(process::getpid().as_raw_nonzero().get()).unwrap_or_default();
    let mut machine = Machine::new(ProcessId::of(id));
    let mut splitter = Splitter::new();
    let mut encoder = Encoder::new();
    let mut buffer = [0_u8; READ_SIZE];
    if drain(&mut machine, &mut encoder, page)? == Flow::Closed {
        return Ok(());
    }
    loop {
        let read = rustix::io::read(stdio::stdin(), &mut buffer).map_err(Failure::Read)?;
        if read == 0 {
            machine.handle(Event::End);
            return drain(&mut machine, &mut encoder, page).map(drop);
        }
        let mut wire = Wire::of(buffer.get(..read).unwrap_or_default());
        while let Some(event) = splitter.push(&mut wire) {
            machine.handle(event);
            if drain(&mut machine, &mut encoder, page)? == Flow::Closed {
                return Ok(());
            }
        }
    }
}

/// Does what the machine owes until it owes nothing.
fn drain(
    machine: &mut Machine,
    encoder: &mut Encoder,
    page: &mut SecretPage,
) -> Result<Flow, Failure> {
    while let Some(effect) = machine.next_effect() {
        match effect {
            Effect::Send(reply) => write_all(encoder.encode(reply, machine))?,
            Effect::SendPin => {
                let written = write_all(page.reply());
                page.wipe();
                written?;
            }
            Effect::AskPin | Effect::AskConfirm(_) => {
                // The TTY front end comes in PE1b and the GUI after the owner's pick; until
                // then nothing can ask, so the question is cancelled and says why.
                eprintln!("vogix-pinentry: no front end in this build");
                machine.handle(Event::Answer(Answer::Cancelled));
            }
            Effect::Close => return Ok(Flow::Closed),
        }
    }
    Ok(Flow::Open)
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
