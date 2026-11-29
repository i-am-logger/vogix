//! vogix input's writes to the compositor, made without blocking the key loop
//! (research/LD1.md, fix 3). A dispatch or keyword is queued with its wire
//! command; one request is in flight at a time on a non-blocking socket,
//! written while the socket is writable and its reply read while readable.
//! The run loop polls the in-flight socket with the devices and wakes for its
//! deadline, so a slow compositor delays only the next write, never a key.

use std::collections::VecDeque;
use std::io::{ErrorKind, Read, Write};
use std::os::fd::{AsFd, BorrowedFd, OwnedFd};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use rustix::event::PollFlags;

use super::session_lock::SessionLock;

/// The most requests waiting behind the one in flight.
const QUEUE_CAPACITY: usize = 64;
/// How long a request may take before it is settled without a reply, as the
/// blocking writes' read timeout did. A reply that never comes reads as ok,
/// so a merely slow compositor does not churn the handle.
const REPLY_DEADLINE: Duration = Duration::from_millis(200);
/// The lock question's deadline, as the blocking `locked` query's read
/// timeout was; no answer by then reads as locked (fail closed).
const LOCK_ANSWER_DEADLINE: Duration = Duration::from_millis(500);
const READ_CHUNK: usize = 512;
/// Starts a launched app as a transient unit in the user's app.slice, so it
/// never inherits the session's or the desktop's CPU weight (LD2e, LD2y). A
/// unit takes the user manager's current environment (the session's display
/// and PATH), where a scope would freeze vogix-input's; its output goes to the
/// journal.
const SYSTEMD_RUN: &str = "systemd-run";
const APP_SLICE_UNIT: [&str; 4] = ["--user", "--slice=app.slice", "--collect", "--quiet"];
const SHELL: &str = "sh";
const SHELL_COMMAND: &str = "-c";

/// What the key loop asked the compositor to do.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum Request {
    Dispatch(String),
    Keyword {
        key: String,
        value: String,
    },
    /// Is the session locked? Asked once per batch, ahead of its writes (F3a).
    LockQuestion,
}

/// How a request ended.
#[derive(Debug)]
pub(super) enum Outcome {
    Delivered(Request),
    Failed(Request, std::io::Error),
    /// The lock question's answer: Locked unless the compositor said unlocked.
    Answered(SessionLock),
    /// Not sent: the session is locked, or not known to be unlocked.
    Withheld(Request),
    /// An app the request launched into app.slice; the loop reaps it.
    Launched(Request, Child),
}

/// Where a request goes.
#[derive(Debug)]
enum Target {
    Compositor(PathBuf),
    /// Run here, as a transient unit in app.slice.
    AppSlice,
}

#[derive(Debug)]
struct Pending {
    target: Target,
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
    verdict: Verdict,
}

/// Where this batch stands on the lock question (LD2js). A write goes out
/// only while a question is pending or answered unlocked; anything else,
/// no question at all included, withholds it (fail closed, F3a).
#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
enum Verdict {
    #[default]
    NotAsked,
    Pending,
    Answered(SessionLock),
}

impl CompositorRequests {
    /// Queue `request`, sent to `socket` as `command`, and start it when
    /// nothing is in flight. A full queue fails it at once.
    pub(super) fn submit(&mut self, socket: PathBuf, command: String, request: Request) {
        self.enqueue(Target::Compositor(socket), command, request);
    }

    /// Queue `command` to be launched into app.slice, behind the batch's lock
    /// question like any compositor write (F3a).
    pub(super) fn submit_launch(&mut self, command: String, request: Request) {
        self.enqueue(Target::AppSlice, command, request);
    }

    fn enqueue(&mut self, target: Target, command: String, request: Request) {
        if request == Request::LockQuestion {
            self.verdict = Verdict::Pending;
        } else if !matches!(
            self.verdict,
            Verdict::Pending | Verdict::Answered(SessionLock::Unlocked)
        ) {
            self.outcomes.push(Outcome::Withheld(request));
            return;
        }
        if self.queue.len() >= QUEUE_CAPACITY {
            self.outcomes.push(Outcome::Failed(
                request,
                std::io::Error::other("the compositor write queue is full"),
            ));
            return;
        }
        self.queue.push_back(Pending {
            target,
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
                Step::Broken(error) => self.fail(flight.pending.request, error),
            }
            self.start_next();
        }
    }

    /// The requests that ended since the last call.
    /// vogix-auth's lock, pushed (LD2pp): every queued write is withheld and
    /// the batch is Locked, without waiting for the lock question's answer.
    pub(super) fn lock_pushed(&mut self) {
        self.verdict = Verdict::Answered(SessionLock::Locked);
        for pending in std::mem::take(&mut self.queue) {
            if pending.request == Request::LockQuestion {
                self.queue.push_back(pending);
            } else {
                self.outcomes.push(Outcome::Withheld(pending.request));
            }
        }
        self.outcomes.push(Outcome::Answered(SessionLock::Locked));
    }

    /// A new batch: its writes need a lock question of their own.
    pub(super) fn begin_batch(&mut self) {
        self.verdict = Verdict::NotAsked;
    }

    pub(super) fn take_outcomes(&mut self) -> Vec<Outcome> {
        std::mem::take(&mut self.outcomes)
    }

    fn start_next(&mut self) {
        while self.in_flight.is_none() {
            let Some(pending) = self.queue.pop_front() else {
                return;
            };
            let socket = match &pending.target {
                Target::AppSlice => {
                    match launch(&pending.command) {
                        Ok(child) => self
                            .outcomes
                            .push(Outcome::Launched(pending.request, child)),
                        Err(error) => self.fail(pending.request, error),
                    }
                    continue;
                }
                Target::Compositor(socket) => socket.clone(),
            };
            let stream = super::hypr::connect_now(&socket).and_then(|stream| {
                stream.set_nonblocking(true)?;
                Ok(stream)
            });
            match stream {
                Ok(stream) => {
                    let wait = if pending.request == Request::LockQuestion {
                        LOCK_ANSWER_DEADLINE
                    } else {
                        REPLY_DEADLINE
                    };
                    let mut flight = InFlight {
                        stream,
                        pending,
                        written: 0,
                        reply: Vec::new(),
                        deadline: Instant::now() + wait,
                    };
                    match Self::step(&mut flight) {
                        Step::Waiting => self.in_flight = Some(flight),
                        Step::Ended => self.settle(flight),
                        Step::Broken(error) => {
                            self.fail(flight.pending.request, error);
                        }
                    }
                }
                Err(error) => self.fail(pending.request, error),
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
        if flight.pending.request == Request::LockQuestion {
            self.answer(SessionLock::from_reply(Ok(reply.into_owned())));
            return;
        }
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

impl CompositorRequests {
    fn fail(&mut self, request: Request, error: std::io::Error) {
        let lock_question = request == Request::LockQuestion;
        self.outcomes.push(Outcome::Failed(request, error));
        if lock_question {
            self.answer(SessionLock::Locked);
        }
    }

    /// A lock answer settles the writes queued behind it: Locked withholds
    /// every one up to the next lock question (F3a).
    fn answer(&mut self, lock: SessionLock) {
        self.verdict = Verdict::Answered(lock);
        if lock == SessionLock::Locked {
            while self
                .queue
                .front()
                .is_some_and(|next| next.request != Request::LockQuestion)
            {
                if let Some(withheld) = self.queue.pop_front() {
                    self.outcomes.push(Outcome::Withheld(withheld.request));
                }
            }
        }
        self.outcomes.push(Outcome::Answered(lock));
    }
}

/// Start `command` through the shell, as one argument, in a unit of its own in
/// app.slice. systemd-run returns once the unit starts; it is not waited on
/// here, and [`LaunchedApps`] reaps it.
fn launch(command: &str) -> std::io::Result<Child> {
    Command::new(SYSTEMD_RUN)
        .args(APP_SLICE_UNIT)
        .arg("--")
        .args([SHELL, SHELL_COMMAND, command])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
}

/// The apps the key loop launched, each with a pidfd the loop polls so an exit
/// wakes it to reap, never blocking on a wait.
#[derive(Debug, Default)]
pub(super) struct LaunchedApps {
    apps: Vec<(Child, Option<OwnedFd>)>,
}

impl LaunchedApps {
    pub(super) fn add(&mut self, child: Child) {
        let pid = rustix::process::Pid::from_child(&child);
        let fd = rustix::process::pidfd_open(pid, rustix::process::PidfdFlags::empty())
            .inspect_err(|error| log::warn!("no pidfd for launched app {pid:?}: {error}"))
            .ok();
        self.apps.push((child, fd));
    }

    /// The pidfds to poll; each turns readable when its app exits.
    pub(super) fn fds(&self) -> impl Iterator<Item = BorrowedFd<'_>> {
        self.apps
            .iter()
            .filter_map(|(_, fd)| fd.as_ref().map(AsFd::as_fd))
    }

    /// Reap every launched app that has exited.
    pub(super) fn reap(&mut self) {
        self.apps
            .retain_mut(|(child, _)| matches!(child.try_wait(), Ok(None)));
    }
}

enum Step {
    Waiting,
    Ended,
    Broken(std::io::Error),
}

#[cfg(test)]
mod fail_closed_tests {
    //! LD2js (security's read of LD2j): a write goes out only behind a lock
    //! question that is pending or answered unlocked.
    use super::*;
    use std::io::{Read, Write};
    use std::os::unix::net::UnixListener;
    use std::path::Path;

    const SETTLE_WITHIN: Duration = Duration::from_secs(1);
    const POLL_STEP: Duration = Duration::from_millis(5);
    const REQUEST_BUFFER: usize = 4096;
    const OK_REPLY: &str = "ok";
    const BINDING: &str = "dispatch exec true";
    const BINDING_ACTION: &str = "exec true";
    const LAUNCHED: &str = "true";

    /// A compositor at `socket` that answers every request "ok".
    fn compositor(socket: &Path) {
        let listener = UnixListener::bind(socket).expect("bind the stub");
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { return };
                let mut request = [0_u8; REQUEST_BUFFER];
                drop(stream.read(&mut request));
                drop(stream.write_all(OK_REPLY.as_bytes()));
            }
        });
    }

    fn settle(requests: &mut CompositorRequests) -> Vec<Outcome> {
        let mut outcomes = requests.take_outcomes();
        let by = Instant::now() + SETTLE_WITHIN;
        while requests.in_flight.is_some() && Instant::now() < by {
            requests.advance(Instant::now());
            outcomes.extend(requests.take_outcomes());
            std::thread::sleep(POLL_STEP);
        }
        outcomes.extend(requests.take_outcomes());
        outcomes
    }

    fn binding_withheld(outcomes: &[Outcome]) -> bool {
        outcomes
            .iter()
            .any(|o| matches!(o, Outcome::Withheld(Request::Dispatch(a)) if a == BINDING_ACTION))
    }

    #[test]
    fn a_write_with_no_lock_question_ahead_is_withheld() {
        let dir = tempfile::tempdir().expect("a socket folder");
        let socket = dir.path().join(".socket.sock");
        compositor(&socket);
        let mut requests = CompositorRequests::default();
        requests.submit(
            socket,
            BINDING.to_owned(),
            Request::Dispatch(BINDING_ACTION.to_owned()),
        );
        let outcomes = settle(&mut requests);
        assert!(
            binding_withheld(&outcomes),
            "LD2JS-UNASKED-WRITE: a write with no lock question ahead ended as {outcomes:?}"
        );
    }

    #[test]
    fn a_launch_with_no_lock_question_ahead_is_withheld() {
        let mut requests = CompositorRequests::default();
        requests.submit_launch(
            LAUNCHED.to_owned(),
            Request::Dispatch(BINDING_ACTION.to_owned()),
        );
        let outcomes = settle(&mut requests);
        assert!(
            binding_withheld(&outcomes),
            "a launch with no lock question ahead ended as {outcomes:?}"
        );
    }

    #[test]
    fn a_question_that_fails_at_once_withholds_the_writes_after_it() {
        let dir = tempfile::tempdir().expect("a socket folder");
        let socket = dir.path().join(".socket.sock");
        let mut requests = CompositorRequests::default();
        // Nothing listens yet: the question's connect is refused inside submit.
        let query = super::super::session_lock::LOCKED_QUERY.to_owned();
        requests.submit(socket.clone(), query, Request::LockQuestion);
        compositor(&socket);
        requests.submit(
            socket,
            BINDING.to_owned(),
            Request::Dispatch(BINDING_ACTION.to_owned()),
        );
        let outcomes = settle(&mut requests);
        assert!(
            binding_withheld(&outcomes),
            "LD2JS-WRITE-AFTER-FAILED-QUESTION: the write after a refused question ended as {outcomes:?}"
        );
    }
}
