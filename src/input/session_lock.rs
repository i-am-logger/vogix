//! The session lock as the input engine sees it (F3a).
//!
//! Hyprland filters its own binds at the session lock, but a dispatch sent over its
//! IPC runs anyway: `dispatch` evaluates `hl.dispatch(...)` with no lock check, and the
//! lock is readable only through the `locked` query (Hyprland v0.57.2,
//! src/ipc/s1/Commands.cpp:1336-1340 and :2039; binds filtered at
//! src/keybinds/Manager.cpp:931). The engine therefore asks before each Hyprland write.
//! Only the answer `false` unlocks: a refused, timed-out or unknown answer counts as
//! locked, so a broken query fails closed (research/f1.md §6).

use std::io;

use super::hypr::Hypr;

/// The query Hyprland answers with `true` or `false`.
const LOCKED_QUERY: &str = "locked";
/// The one answer that lets a write through.
const UNLOCKED_REPLY: &str = "false";

/// Whether the session is locked.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum SessionLock {
    /// Locked, or not known to be unlocked: no Hyprland write.
    Locked,
    /// Hyprland answered that the session is unlocked.
    Unlocked,
}

impl SessionLock {
    /// Reads Hyprland's answer to `locked`; anything but `false` is locked.
    pub(crate) fn from_reply(reply: io::Result<String>) -> Self {
        match reply {
            Ok(text) if text.trim() == UNLOCKED_REPLY => Self::Unlocked,
            Ok(_) | Err(_) => Self::Locked,
        }
    }

    /// Asks the compositor, and forgets one whose socket failed the query, so the
    /// next batch re-discovers a restarted compositor.
    pub(crate) fn ask_keeping_live(compositor: &mut Option<Hypr>) -> Self {
        let Some(hypr) = compositor.as_ref() else {
            return Self::Locked;
        };
        match hypr.query(LOCKED_QUERY) {
            Err(error) => {
                log::warn!("`locked` query failed: {error}; will re-discover the compositor");
                *compositor = None;
                Self::Locked
            }
            reply => Self::from_reply(reply),
        }
    }

    /// Asks the compositor; with no compositor there is nothing to write to, so locked.
    #[cfg(test)]
    pub(crate) fn ask(compositor: Option<&Hypr>) -> Self {
        compositor.map_or(Self::Locked, |hypr| {
            Self::from_reply(hypr.query(LOCKED_QUERY))
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};
    use std::os::unix::net::UnixListener;
    use std::thread;
    use std::time::Duration;

    /// How a fake compositor answers the one query it is sent.
    enum Answer {
        Text(&'static str),
        CloseWithoutReply,
        Silence,
    }

    /// Answers one connection on a fresh socket, and returns what `ask` made of it.
    fn asked(answer: Answer) -> SessionLock {
        let dir = tempfile::tempdir().unwrap();
        let socket = dir.path().join(".socket.sock");
        let listener = UnixListener::bind(&socket).unwrap();
        let server = thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut query = [0_u8; 16];
            let read = stream.read(&mut query).unwrap();
            assert_eq!(
                &query[..read],
                LOCKED_QUERY.as_bytes(),
                "the engine asks `locked`"
            );
            match answer {
                Answer::Text(text) => stream.write_all(text.as_bytes()).unwrap(),
                Answer::CloseWithoutReply => {}
                // Longer than the query's read timeout (hypr.rs: 500 ms).
                Answer::Silence => thread::sleep(Duration::from_millis(900)),
            }
        });
        let lock = SessionLock::ask(Some(&Hypr::at(socket)));
        server.join().unwrap();
        lock
    }

    #[test]
    fn an_unlocked_answer_lets_writes_through() {
        assert_eq!(asked(Answer::Text("false")), SessionLock::Unlocked);
    }

    #[test]
    fn a_locked_answer_blocks_writes() {
        assert_eq!(asked(Answer::Text("true")), SessionLock::Locked);
    }

    #[test]
    fn an_unknown_answer_counts_as_locked() {
        assert_eq!(asked(Answer::Text("unknown request")), SessionLock::Locked);
    }

    #[test]
    fn a_refused_query_counts_as_locked() {
        assert_eq!(asked(Answer::CloseWithoutReply), SessionLock::Locked);
    }

    #[test]
    fn a_timed_out_query_counts_as_locked() {
        assert_eq!(asked(Answer::Silence), SessionLock::Locked);
    }

    #[test]
    fn a_stale_socket_is_forgotten() {
        let dir = tempfile::tempdir().unwrap();
        let mut stale = Some(Hypr::at(dir.path().join(".socket.sock")));
        assert_eq!(
            SessionLock::ask_keeping_live(&mut stale),
            SessionLock::Locked
        );
        assert!(stale.is_none(), "a failed query drops the handle");
    }

    #[test]
    fn no_compositor_counts_as_locked() {
        let dir = tempfile::tempdir().unwrap();
        let absent = Hypr::at(dir.path().join(".socket.sock"));
        assert_eq!(SessionLock::ask(Some(&absent)), SessionLock::Locked);
        assert_eq!(SessionLock::ask(None), SessionLock::Locked);
    }
}
