//! The session socket's I/O (F1b, F1c): binds it, takes its connections into the
//! engine's poll set, answers each request line by [`super::session`]'s rules, and
//! sends the admitted relay the engine's dispatches and mode changes.
//!
//! Everything is nonblocking, so a client that connects and never writes cannot
//! hold the key loop; at most [`PENDING_LIMIT`] connections may wait for their
//! hello, and more are closed at once. A refused request closes its connection.

use std::io::{self, Read, Write};
use std::os::fd::{AsFd, BorrowedFd};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};

use rustix::event::PollFlags;

use super::session::{self, Event, REQUEST_LIMIT, Refusal, Relay, Request, UserId, WELCOME};

/// The seat whose active user may hold the session.
const SEAT_FILE: &str = "/run/systemd/seats/seat0";
/// Owner and group (the session group, in the unit) may connect.
const SOCKET_MODE: u32 = 0o660;
/// Connections that may wait for their hello at once.
const PENDING_LIMIT: usize = 4;

/// What the relay asked of the engine on this pass.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Signal {
    /// Nothing.
    Quiet,
    /// The relay found the session locked: return to the root mode.
    ReturnToRoot,
}

/// What serving a connection's lines decided.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Outcome {
    Keep(Signal),
    Close,
}

/// One client connection.
struct Connection {
    stream: UnixStream,
    peer: UserId,
    line: Vec<u8>,
    admitted: Admission,
}

/// Whether a connection's hello was admitted.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Admission {
    Pending,
    Admitted,
}

/// The socket and its connections.
pub(crate) struct SessionSocket {
    listener: UnixListener,
    connections: Vec<Connection>,
    seat: PathBuf,
}

impl SessionSocket {
    /// Binds `path`, replacing a stale socket, at [`SOCKET_MODE`].
    pub(crate) fn bind(path: &Path) -> io::Result<Self> {
        match std::fs::remove_file(path) {
            Ok(()) => {}
            Err(error) if error.kind() == io::ErrorKind::NotFound => {}
            Err(error) => return Err(error),
        }
        let listener = UnixListener::bind(path)?;
        std::fs::set_permissions(path, std::fs::Permissions::from_mode(SOCKET_MODE))?;
        listener.set_nonblocking(true)?;
        Ok(Self {
            listener,
            connections: Vec::with_capacity(PENDING_LIMIT + 1),
            seat: PathBuf::from(SEAT_FILE),
        })
    }

    /// The fds to poll for reading: the listener, then each connection.
    pub(crate) fn fds(&self) -> impl Iterator<Item = BorrowedFd<'_>> {
        std::iter::once(self.listener.as_fd()).chain(
            self.connections
                .iter()
                .map(|connection| connection.stream.as_fd()),
        )
    }

    /// Handles what poll found ready, in [`Self::fds`]'s order.
    pub(crate) fn on_ready(&mut self, ready: &[PollFlags]) -> Signal {
        let readable = PollFlags::IN | PollFlags::HUP | PollFlags::ERR;
        let mut signal = Signal::Quiet;
        // From the last, so a removal moves only an already-handled connection.
        for index in (0..self.connections.len()).rev() {
            let flags = ready
                .get(index + 1)
                .copied()
                .unwrap_or_else(PollFlags::empty);
            if !flags.intersects(readable) {
                continue;
            }
            match self.serve(index) {
                Outcome::Keep(Signal::ReturnToRoot) => signal = Signal::ReturnToRoot,
                Outcome::Keep(Signal::Quiet) => {}
                Outcome::Close => drop(self.connections.swap_remove(index)),
            }
        }
        if ready
            .first()
            .is_some_and(|flags| flags.contains(PollFlags::IN))
        {
            self.accept();
        }
        signal
    }

    /// Closes every connection: the seat changed hands (D4).
    pub(crate) fn drop_relays(&mut self) {
        self.connections.clear();
    }

    /// Sends `event` to the admitted relay; with none, it is dropped (fail closed).
    pub(crate) fn send(&mut self, event: &Event) {
        let Some(index) = self
            .connections
            .iter()
            .position(|connection| connection.admitted == Admission::Admitted)
        else {
            log::info!("session socket: no relay; {event:?} dropped");
            return;
        };
        let mut line = match serde_json::to_vec(event) {
            Ok(line) => line,
            Err(error) => {
                log::warn!("session socket: cannot encode {event:?}: {error}");
                return;
            }
        };
        line.push(b'\n');
        let sent = self
            .connections
            .get_mut(index)
            .map(|connection| connection.stream.write_all(&line));
        if let Some(Err(error)) = sent {
            log::warn!("session socket: the relay is gone ({error}); {event:?} dropped");
            drop(self.connections.swap_remove(index));
        }
    }

    fn accept(&mut self) {
        loop {
            let stream = match self.listener.accept() {
                Ok((stream, _)) => stream,
                Err(error) if error.kind() == io::ErrorKind::WouldBlock => return,
                Err(error) => {
                    log::warn!("session socket: accept failed: {error}");
                    return;
                }
            };
            let pending = self
                .connections
                .iter()
                .filter(|connection| connection.admitted == Admission::Pending)
                .count();
            if pending >= PENDING_LIMIT {
                log::warn!(
                    "session socket: {pending} connections wait for a hello; closed another"
                );
                continue;
            }
            let peer = match rustix::net::sockopt::socket_peercred(&stream) {
                Ok(credentials) => UserId::new(credentials.uid.as_raw()),
                Err(error) => {
                    log::warn!("session socket: no peer credentials: {error}");
                    continue;
                }
            };
            if let Err(error) = stream.set_nonblocking(true) {
                log::warn!("session socket: {error}");
                continue;
            }
            self.connections.push(Connection {
                stream,
                peer,
                line: Vec::with_capacity(REQUEST_LIMIT),
                admitted: Admission::Pending,
            });
        }
    }

    /// Reads and answers a connection's complete lines.
    fn serve(&mut self, index: usize) -> Outcome {
        let relay = if self
            .connections
            .iter()
            .enumerate()
            .any(|(other, connection)| other != index && connection.admitted == Admission::Admitted)
        {
            Relay::Connected
        } else {
            Relay::Absent
        };
        let Some(connection) = self.connections.get_mut(index) else {
            return Outcome::Close;
        };
        let mut signal = Signal::Quiet;
        let mut chunk = [0_u8; REQUEST_LIMIT];
        let read = match connection.stream.read(&mut chunk) {
            Ok(0) => return Outcome::Close,
            Ok(read) => read,
            Err(error) if error.kind() == io::ErrorKind::WouldBlock => {
                return Outcome::Keep(signal);
            }
            Err(_) => return Outcome::Close,
        };
        connection
            .line
            .extend_from_slice(chunk.get(..read).unwrap_or_default());
        while let Some(end) = connection.line.iter().position(|byte| *byte == b'\n') {
            // The seat is read for every request (D4).
            let seat = std::fs::read_to_string(&self.seat).ok();
            let verdict = session::decode(connection.line.get(..end).unwrap_or_default()).and_then(
                |request| {
                    if request == Request::Locked && connection.admitted == Admission::Pending {
                        return Err(Refusal::HelloFirst);
                    }
                    session::admit(connection.peer, seat.as_deref(), request, relay)
                        .map(|()| request)
                },
            );
            drop(connection.line.drain(..=end));
            match verdict {
                Ok(Request::Locked) => signal = Signal::ReturnToRoot,
                Ok(Request::Hello { .. }) => {
                    connection.admitted = Admission::Admitted;
                    log::info!("session socket: relay admitted for {:?}", connection.peer);
                    if connection.stream.write_all(WELCOME).is_err() {
                        return Outcome::Close;
                    }
                }
                Err(refusal) => {
                    log::warn!("session socket: refused {:?}: {refusal:?}", connection.peer);
                    drop(connection.stream.write_all(refusal.wire()));
                    return Outcome::Close;
                }
            }
        }
        if connection.line.len() >= REQUEST_LIMIT {
            drop(connection.stream.write_all(Refusal::TooLong.wire()));
            return Outcome::Close;
        }
        Outcome::Keep(signal)
    }
}
