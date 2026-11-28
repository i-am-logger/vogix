//! The session relay (F1c, research/f1.md §2.3): the user's side of the input
//! daemon, and the only process that writes to Hyprland for it (D3).
//!
//! It sends a hello, then reads the daemon's events. Before each one it asks
//! Hyprland `locked` (F3a); while locked it runs nothing and tells the daemon, which
//! returns to its root mode. It runs a dispatch only if its own copy of the schema
//! declares it, so a daemon cannot make it run anything else.

use std::collections::HashSet;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;

use super::device::{Router, publish_mode};
use super::hypr::Hypr;
use super::schema::Schema;
use super::session::{Event, SYSTEM_SOCKET};
use super::session_lock::SessionLock;
use crate::errors::{Result, VogixError};

const HELLO: &[u8] = b"{\"hello\":{\"protocol\":1}}\n";
const LOCKED: &[u8] = b"\"locked\"\n";

/// Relays the daemon's events until it closes the session.
pub fn run(schema: &Schema) -> Result<()> {
    let allowed: HashSet<String> = Router::new(schema).dispatches();
    let mut stream = UnixStream::connect(SYSTEM_SOCKET).map_err(|error| {
        VogixError::Config(format!(
            "cannot reach the input daemon at {SYSTEM_SOCKET}: {error}"
        ))
    })?;
    stream.write_all(HELLO)?;
    let mut lines = BufReader::new(stream.try_clone()?).lines();
    let welcome = lines.next().transpose()?.unwrap_or_default();
    if !welcome.contains("welcome") {
        return Err(VogixError::Config(format!(
            "the input daemon refused this session: {welcome}"
        )));
    }
    log::info!(
        "vogix input: relaying for the input daemon ({} dispatches allowed)",
        allowed.len()
    );
    let mut hypr = None;
    for line in lines {
        let line = line?;
        let event: Event = match serde_json::from_str(&line) {
            Ok(event) => event,
            Err(error) => {
                log::warn!("relay: not an event ({error})");
                continue;
            }
        };
        if hypr.is_none() {
            hypr = Hypr::discover();
        }
        if SessionLock::ask_keeping_live(&mut hypr) == SessionLock::Locked {
            log::info!("relay: {event:?} dropped: locked");
            stream.write_all(LOCKED)?;
            continue;
        }
        match event {
            Event::Dispatch(action) if allowed.contains(&action) => {
                match hypr.as_ref().map(|compositor| compositor.dispatch(&action)) {
                    Some(Ok(())) => log::debug!("relay: dispatch ok: '{action}'"),
                    Some(Err(error)) => {
                        log::warn!("relay: dispatch '{action}' failed: {error}");
                        hypr = None;
                    }
                    None => log::warn!("relay: no compositor; '{action}' dropped"),
                }
            }
            Event::Dispatch(action) => {
                log::warn!("relay: '{action}' is no binding of this schema; refused");
            }
            Event::Mode(mode) => publish_mode(&mode),
        }
    }
    log::info!("vogix input: the input daemon closed the session");
    Ok(())
}
