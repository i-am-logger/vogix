//! The session socket's admission rules (F1b, research/f1.md §2.2 and §6).
//!
//! The input daemon serves one socket. A client is the session's relay only if, on
//! every request, its peer uid is the active user of the daemon's seat, as logind
//! records it in `/run/systemd/seats/<seat>` (`ACTIVE_UID=`; systemd
//! src/login/logind-seat.c:136-137, read the same way by sd-login,
//! src/libsystemd/sd-login/sd-login.c:984). A seat file that is missing, unreadable
//! or has no `ACTIVE_UID` refuses everything (security-myoslabs, R4). One relay per
//! session: a second one is refused while the first is connected (R1).
//!
//! The wire is one JSON object per line, at most [`REQUEST_LIMIT`] bytes. Replies are
//! fixed lines, so nothing is allocated to answer.

use serde::{Deserialize, Serialize};

/// Where the system daemon serves the session (the NixOS unit passes it).
pub(crate) const SYSTEM_SOCKET: &str = "/run/vogix-input/session.sock";

/// The longest request line the daemon reads, newline included.
pub(crate) const REQUEST_LIMIT: usize = 4096;
/// The seat file key logind writes the active session's user to.
const ACTIVE_UID_KEY: &str = "ACTIVE_UID=";

/// A user id, as SO_PEERCRED and logind report it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct UserId(u32);

impl UserId {
    /// The uid the kernel reported for a peer.
    pub(crate) const fn new(raw: u32) -> Self {
        Self(raw)
    }
}

/// The protocol version a relay speaks.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(transparent)]
pub(crate) struct ProtocolVersion(u8);

/// The version this daemon speaks.
pub(crate) const PROTOCOL: ProtocolVersion = ProtocolVersion(1);

/// What a relay may ask.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub(crate) enum Request {
    /// The first request on a connection.
    Hello {
        /// The version the relay speaks.
        protocol: ProtocolVersion,
    },
    /// The relay found the session locked: return to the root mode, so the
    /// lock's password reaches the lock (F3 layer b).
    Locked,
}

/// What the daemon sends its admitted relay (F1c). The relay runs a dispatch
/// only if its own copy of the schema declares it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub(crate) enum Event {
    /// A binding fired this Hyprland dispatch.
    Dispatch(String),
    /// The engine's mode changed.
    Mode(String),
}

/// Whether a relay is already connected for the session.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Relay {
    /// No relay is connected.
    Absent,
    /// A relay holds the session.
    Connected,
}

/// Why a request is refused.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Refusal {
    /// The seat file is missing, unreadable or names no active user.
    NoActiveSeatUser,
    /// The peer isn't the seat's active user.
    NotTheActiveUser,
    /// Another relay already holds the session.
    RelayAlreadyConnected,
    /// The relay speaks another protocol version.
    WrongProtocol,
    /// The line isn't a request this daemon knows.
    UnknownRequest,
    /// The line is longer than [`REQUEST_LIMIT`].
    TooLong,
    /// Anything but a hello before the connection is admitted.
    HelloFirst,
}

impl Refusal {
    /// The reply line.
    pub(crate) const fn wire(self) -> &'static [u8] {
        match self {
            Self::NoActiveSeatUser => b"{\"refused\":\"no-active-seat-user\"}\n",
            Self::NotTheActiveUser => b"{\"refused\":\"not-the-active-user\"}\n",
            Self::RelayAlreadyConnected => b"{\"refused\":\"relay-already-connected\"}\n",
            Self::WrongProtocol => b"{\"refused\":\"wrong-protocol\"}\n",
            Self::UnknownRequest => b"{\"refused\":\"unknown-request\"}\n",
            Self::TooLong => b"{\"refused\":\"too-long\"}\n",
            Self::HelloFirst => b"{\"refused\":\"hello-first\"}\n",
        }
    }
}

/// The reply that admits a relay.
pub(crate) const WELCOME: &[u8] = b"{\"welcome\":{\"protocol\":1}}\n";

/// The active user named by a seat file's text; `None` when it names none.
pub(crate) fn active_user(seat: &str) -> Option<UserId> {
    seat.lines()
        .find_map(|line| line.strip_prefix(ACTIVE_UID_KEY))
        .and_then(|uid| uid.trim().parse().ok())
        .map(UserId)
}

/// Decodes one request line (without its newline).
pub(crate) fn decode(line: &[u8]) -> Result<Request, Refusal> {
    if line.len() >= REQUEST_LIMIT {
        return Err(Refusal::TooLong);
    }
    serde_json::from_slice(line).map_err(|_| Refusal::UnknownRequest)
}

/// Decides a request: the seat is read fresh for each one, so a user switch
/// refuses the next request of the old user's relay.
pub(crate) fn admit(
    peer: UserId,
    seat: Option<&str>,
    request: Request,
    relay: Relay,
) -> Result<(), Refusal> {
    let active = seat
        .and_then(active_user)
        .ok_or(Refusal::NoActiveSeatUser)?;
    if peer != active {
        return Err(Refusal::NotTheActiveUser);
    }
    match request {
        Request::Hello { protocol } if protocol != PROTOCOL => Err(Refusal::WrongProtocol),
        Request::Hello { .. } if relay == Relay::Connected => Err(Refusal::RelayAlreadyConnected),
        Request::Hello { .. } | Request::Locked => Ok(()),
    }
}

/// What the daemon does for the seat's active user (F1d, security-myoslabs §12).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum SeatPolicy {
    /// A served user holds the seat: grab their keyboards.
    Serve(UserId),
    /// Anyone else, or no one (a greeter, another user): release every keyboard
    /// and read nothing, so no other login passes through the daemon.
    Release,
}

/// The policy for a seat file's text, given the users the daemon serves.
pub(crate) fn seat_policy(seat: Option<&str>, served: &[UserId]) -> SeatPolicy {
    match seat.and_then(active_user) {
        Some(user) if served.contains(&user) => SeatPolicy::Serve(user),
        Some(_) | None => SeatPolicy::Release,
    }
}

/// The uids of `names` in an `/etc/passwd` text; a name it lacks is left out.
pub(crate) fn uids_of(passwd: &str, names: &[&str]) -> Vec<UserId> {
    passwd
        .lines()
        .filter_map(|line| {
            let mut fields = line.split(':');
            let name = fields.next()?;
            let uid = fields.nth(1)?;
            names
                .contains(&name)
                .then(|| uid.parse().ok().map(UserId))
                .flatten()
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    const SEAT: &str = "# This is private data. Do not parse.\nIS_SEAT0=1\nCAN_MULTI_SESSION=1\nACTIVE=c1\nACTIVE_UID=1000\nSESSIONS=c1\nUIDS=1000\n";
    const NO_ACTIVE: &str = "IS_SEAT0=1\nCAN_MULTI_SESSION=1\n";
    const OWNER: UserId = UserId(1000);
    const OTHER: UserId = UserId(1001);
    const HELLO: Request = Request::Hello { protocol: PROTOCOL };

    #[test]
    fn the_seat_names_its_active_user() {
        assert_eq!(active_user(SEAT), Some(OWNER));
        assert_eq!(active_user(NO_ACTIVE), None);
        assert_eq!(active_user("ACTIVE_UID=root\n"), None);
    }

    #[test]
    fn the_active_user_is_admitted() {
        assert_eq!(admit(OWNER, Some(SEAT), HELLO, Relay::Absent), Ok(()));
    }

    #[test]
    fn another_user_is_refused() {
        assert_eq!(
            admit(OTHER, Some(SEAT), HELLO, Relay::Absent),
            Err(Refusal::NotTheActiveUser)
        );
    }

    #[test]
    fn no_seat_user_refuses_everyone() {
        assert_eq!(
            admit(OWNER, None, HELLO, Relay::Absent),
            Err(Refusal::NoActiveSeatUser)
        );
        assert_eq!(
            admit(OWNER, Some(NO_ACTIVE), HELLO, Relay::Absent),
            Err(Refusal::NoActiveSeatUser)
        );
    }

    #[test]
    fn a_second_relay_is_refused() {
        assert_eq!(
            admit(OWNER, Some(SEAT), HELLO, Relay::Connected),
            Err(Refusal::RelayAlreadyConnected)
        );
    }

    #[test]
    fn another_protocol_is_refused() {
        let old = Request::Hello {
            protocol: ProtocolVersion(0),
        };
        assert_eq!(
            admit(OWNER, Some(SEAT), old, Relay::Absent),
            Err(Refusal::WrongProtocol)
        );
    }

    #[test]
    fn requests_decode_or_are_refused() {
        assert_eq!(decode(br#"{"hello":{"protocol":1}}"#), Ok(HELLO));
        assert_eq!(decode(br#""locked""#), Ok(Request::Locked));
        assert_eq!(decode(br#"{"key":30}"#), Err(Refusal::UnknownRequest));
        assert_eq!(decode(b"not json"), Err(Refusal::UnknownRequest));
        assert_eq!(decode(&[b' '; REQUEST_LIMIT]), Err(Refusal::TooLong));
    }
    #[test]
    fn a_served_user_is_served_and_anyone_else_released() {
        assert_eq!(seat_policy(Some(SEAT), &[OWNER]), SeatPolicy::Serve(OWNER));
        assert_eq!(seat_policy(Some(SEAT), &[OTHER]), SeatPolicy::Release);
        assert_eq!(seat_policy(Some(NO_ACTIVE), &[OWNER]), SeatPolicy::Release);
        assert_eq!(seat_policy(None, &[OWNER]), SeatPolicy::Release);
    }

    #[test]
    fn served_names_resolve_to_uids() {
        let passwd = "root:x:0:0::/root:/bin/sh\nvogix:x:1000:100::/home/vogix:/bin/sh\nother:x:1001:100::/home/other:/bin/sh\n";
        assert_eq!(uids_of(passwd, &["vogix"]), vec![OWNER]);
        assert_eq!(uids_of(passwd, &["vogix", "absent"]), vec![OWNER]);
    }
}
