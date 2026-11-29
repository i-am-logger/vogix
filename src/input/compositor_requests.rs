//! vogix input's writes to the compositor, made without blocking the key loop
//! (research/LD1.md, fix 3). A dispatch or keyword is queued with its wire
//! command; one request is in flight at a time on a non-blocking socket,
//! written while the socket is writable and its reply read while readable.
//! The run loop polls the in-flight socket with the devices and wakes for its
//! deadline, so a slow compositor delays only the next write, never a key.

use std::collections::VecDeque;
use std::io::{ErrorKind, Read, Write};
use std::os::fd::{AsFd, BorrowedFd};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::{Duration, Instant};

use rustix::event::PollFlags;

/// The most requests waiting behind the one in flight.
const QUEUE_CAPACITY: usize = 64;
/// How long a request may take before it is settled without a reply, as the
/// blocking writes' read timeout did. A reply that never comes reads as ok,
/// so a merely slow compositor does not churn the handle.
const REPLY_DEADLINE: Duration = Duration::from_millis(200);
const READ_CHUNK: usize = 512;

/// What the key loop asked the compositor to do.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum Request {
    Dispatch(String),
    Keyword { key: String, value: String },
}

/// How a request ended.
#[derive(Debug)]
pub(super) enum Outcome {
    Delivered(Request),
    Failed(Request, std::io::Error),
}

#[derive(Debug)]
struct Pending {
    socket: PathBuf,
    command: String,
    request: Request,
}

#[derive(Debug)]
struct InFlight {
    stream: UnixStream,
    pending: Pending,
    written: usize,
    reply: Vec<u8>,
    deadline: Instant,
}

/// The queue of compositor writes and the one in flight.
#[derive(Debug, Default)]
pub(super) struct CompositorRequests {
    queue: VecDeque<Pending>,
    in_flight: Option<InFlight>,
    outcomes: Vec<Outcome>,
}

impl CompositorRequests {
    /// Queue `request`, sent to `socket` as `command`, and start it when
    /// nothing is in flight. A full queue fails it at once.
    pub(super) fn submit(&mut self, socket: PathBuf, command: String, request: Request) {
        if self.queue.len() >= QUEUE_CAPACITY {
            self.outcomes.push(Outcome::Failed(
                request,
                std::io::Error::other("the compositor write queue is full"),
            ));
            return;
        }
        self.queue.push_back(Pending {
            socket,
            command,
            request,
        });
        self.start_next();
    }

    /// The in-flight socket and what to wait for on it.
    pub(super) fn interest(&self) -> Option<(BorrowedFd<'_>, PollFlags)> {
        self.in_flight.as_ref().map(|flight| {
            let flags = if flight.written < flight.pending.command.len() {
                PollFlags::OUT
            } else {
                PollFlags::IN
            };
            (flight.stream.as_fd(), flags)
        })
    }

    /// Milliseconds until the in-flight request's deadline.
    pub(super) fn wait_ms(&self, now: Instant) -> Option<i32> {
        self.in_flight.as_ref().map(|flight| {
            i32::try_from(flight.deadline.saturating_duration_since(now).as_millis())
                .unwrap_or(i32::MAX)
        })
    }

    /// Move the in-flight request on after its socket was ready, settle it at
    /// its deadline, and start the next one.
    pub(super) fn advance(&mut self, now: Instant) {
        while let Some(mut flight) = self.in_flight.take() {
            match Self::step(&mut flight) {
                Step::Waiting if now < flight.deadline => {
                    self.in_flight = Some(flight);
                    return;
                }
                Step::Waiting | Step::Ended => self.settle(flight),
                Step::Broken(error) => self
                    .outcomes
                    .push(Outcome::Failed(flight.pending.request, error)),
            }
            self.start_next();
        }
    }

    /// The requests that ended since the last call.
    pub(super) fn take_outcomes(&mut self) -> Vec<Outcome> {
        std::mem::take(&mut self.outcomes)
    }

    fn start_next(&mut self) {
        while self.in_flight.is_none() {
            let Some(pending) = self.queue.pop_front() else {
                return;
            };
            let stream = UnixStream::connect(&pending.socket).and_then(|stream| {
                stream.set_nonblocking(true)?;
                Ok(stream)
            });
            match stream {
                Ok(stream) => {
                    let mut flight = InFlight {
                        stream,
                        pending,
                        written: 0,
                        reply: Vec::new(),
                        deadline: Instant::now() + REPLY_DEADLINE,
                    };
                    match Self::step(&mut flight) {
                        Step::Waiting => self.in_flight = Some(flight),
                        Step::Ended => self.settle(flight),
                        Step::Broken(error) => {
                            self.outcomes
                                .push(Outcome::Failed(flight.pending.request, error));
                        }
                    }
                }
                Err(error) => self.outcomes.push(Outcome::Failed(pending.request, error)),
            }
        }
    }

    /// Write what is left, then read what has come, without blocking.
    fn step(flight: &mut InFlight) -> Step {
        let command = flight.pending.command.as_bytes();
        while flight.written < command.len() {
            match flight.stream.write(&command[flight.written..]) {
                Ok(0) => return Step::Broken(ErrorKind::WriteZero.into()),
                Ok(count) => flight.written += count,
                Err(error) if error.kind() == ErrorKind::WouldBlock => return Step::Waiting,
                Err(error) if error.kind() == ErrorKind::Interrupted => {}
                Err(error) => return Step::Broken(error),
            }
        }
        let mut chunk = [0_u8; READ_CHUNK];
        loop {
            match flight.stream.read(&mut chunk) {
                Ok(0) => return Step::Ended,
                Ok(count) => flight.reply.extend_from_slice(&chunk[..count]),
                Err(error) if error.kind() == ErrorKind::WouldBlock => return Step::Waiting,
                Err(error) if error.kind() == ErrorKind::Interrupted => {}
                Err(error) => return Step::Broken(error),
            }
        }
    }

    /// End a request that was answered, or that ran out its deadline.
    fn settle(&mut self, flight: InFlight) {
        let reply = String::from_utf8_lossy(&flight.reply);
        let outcome = if super::hypr::reply_is_ok(&reply) {
            Outcome::Delivered(flight.pending.request)
        } else {
            let error = std::io::Error::other(format!(
                "hyprland rejected '{}': {}",
                flight.pending.command,
                reply.trim()
            ));
            Outcome::Failed(flight.pending.request, error)
        };
        self.outcomes.push(outcome);
    }
}

enum Step {
    Waiting,
    Ended,
    Broken(std::io::Error),
}
