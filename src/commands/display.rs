//! `vogix display`: the display runtime's daemon and its CLI (row D1).
//!
//! The daemon owns the safe-apply deadline (R2). The CLI and the display plugin
//! talk to it over `$XDG_RUNTIME_DIR/vogix/display.sock`, one JSON request and
//! one JSON reply per connection, from the daemon's own user only (architect
//! riders: dir 0700, socket 0600, SO_PEERCRED, a size bound, typed enums).

use serde::{Deserialize, Serialize};

/// The most bytes one request may hold.
const REQUEST_LIMIT: usize = 4096;

/// What the CLI, the plugin or the lock surface asks the daemon.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "request", rename_all = "kebab-case")]
pub enum Request {
    /// Change one monitor, named by connector or full description.
    Set {
        monitor: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        mode: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        scale: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        position: Option<String>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        transform: Option<u8>,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        power: Option<String>,
    },
    Confirm,
    Revert,
    /// Drop one monitor's override, or the whole profile's.
    Reset {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        monitor: Option<String>,
    },
    List,
    /// The effective layout as `my.hardware.display` (decisions/0176).
    ExportNix,
    /// The session locked or unlocked (sent by vogix's lock surface).
    Locked,
    Unlocked,
}

/// The daemon's answer.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "reply", rename_all = "kebab-case")]
pub enum Reply {
    Done {
        #[serde(default, skip_serializing_if = "Option::is_none")]
        warning: Option<String>,
    },
    Refused {
        reason: String,
    },
    Listing {
        monitors: Vec<ListedMonitor>,
    },
    Exported {
        nix: String,
    },
}

/// One monitor in `list`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ListedMonitor {
    pub connector: String,
    pub description: String,
    pub mode: String,
    pub scale: String,
    pub recommended_scale: String,
    /// "below the supported 1920×1080 logical size", when it is (decision 0193).
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
}

/// A user id, as SO_PEERCRED and getuid report it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct UserId(u32);

impl UserId {
    pub const fn new(id: u32) -> Self {
        Self(id)
    }
}

/// Why a request was turned away before it was read.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ProtocolError {
    /// Longer than [`REQUEST_LIMIT`].
    TooLarge,
    /// From another user.
    ForeignPeer,
    /// Not a request this daemon knows.
    Shape,
}

/// Reads one request, checking its size and its sender before its content.
pub fn decode_request(bytes: &[u8], peer: UserId, own: UserId) -> Result<Request, ProtocolError> {
    if peer != own {
        return Err(ProtocolError::ForeignPeer);
    }
    if bytes.len() > REQUEST_LIMIT {
        return Err(ProtocolError::TooLarge);
    }
    serde_json::from_slice(bytes).map_err(|_| ProtocolError::Shape)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The two-monitor reply the report tests use, and the flake output reads.
    const MONITORS_FILE: &str = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/src/display/fixtures/monitors-all.json"
    );

    #[test]
    fn export_nix_reads_a_saved_monitors_reply() {
        let nix =
            export_nix_from_file(std::path::Path::new(MONITORS_FILE)).expect("the fixture exports");
        assert!(
            nix.starts_with("{\n  my.hardware.display.monitors.generic = {\n"),
            "{nix}"
        );
        assert!(
            nix.contains("dp-1 = { make = \"Dell Inc.\"; model = \"DELL U2720Q\""),
            "{nix}"
        );
        assert!(
            nix.contains("hdmi-a-1 = { position = { x = 3840; y = 0; }; scale = 1;"),
            "{nix}"
        );
    }

    #[test]
    fn a_broken_monitors_file_names_its_path_and_position() {
        let dir = tempfile::tempdir().expect("a temp dir");
        let path = dir.path().join("monitors.json");
        std::fs::write(&path, "[\n  { \"id\": 0,\n").expect("written");
        let error = export_nix_from_file(&path).expect_err("not a whole reply");
        let shown = error.to_string();
        assert!(shown.contains(&path.display().to_string()), "{shown}");
        assert!(shown.contains("line 3"), "{shown}");
    }

    const OWN: UserId = UserId::new(1000);
    const OTHER: UserId = UserId::new(1001);
    const CONFIRM: &[u8] = br#"{"request":"confirm"}"#;

    #[test]
    fn a_request_from_the_daemons_own_user_is_read() {
        assert_eq!(decode_request(CONFIRM, OWN, OWN), Ok(Request::Confirm));
        let set = br#"{"request":"set","monitor":"DP-1","scale":"1.5"}"#;
        assert_eq!(
            decode_request(set, OWN, OWN),
            Ok(Request::Set {
                monitor: "DP-1".to_owned(),
                mode: None,
                scale: Some("1.5".to_owned()),
                position: None,
                transform: None,
                power: None,
            })
        );
    }

    #[test]
    fn another_users_request_is_refused_unread() {
        assert_eq!(
            decode_request(CONFIRM, OTHER, OWN),
            Err(ProtocolError::ForeignPeer)
        );
    }

    #[test]
    fn an_oversized_or_unknown_request_is_refused() {
        let oversized = vec![b' '; REQUEST_LIMIT + 1];
        assert_eq!(
            decode_request(&oversized, OWN, OWN),
            Err(ProtocolError::TooLarge)
        );
        assert_eq!(
            decode_request(br#"{"request":"format-disk"}"#, OWN, OWN),
            Err(ProtocolError::Shape)
        );
    }
}

pub use server::{request as request_reply, serve};

/// `vogix display export-nix --monitors-file`: the layout a saved
/// `hyprctl -j monitors all` reply shows, as my.hardware.display. It never asks
/// the daemon or Hyprland and applies no display.toml override.
fn export_nix_from_file(path: &std::path::Path) -> crate::errors::Result<String> {
    use crate::errors::VogixError;
    let reply = std::fs::read_to_string(path).map_err(|source| VogixError::MonitorsFileRead {
        path: path.to_owned(),
        source,
    })?;
    let monitors: Vec<crate::display::report::ReportedMonitor<'_>> =
        serde_json::from_str(&reply).map_err(|parse| VogixError::MonitorsFile {
            path: path.to_owned(),
            line: parse.line(),
            column: parse.column(),
        })?;
    let mut nix = String::new();
    crate::display::report::write_nix(&monitors, &mut nix)
        .map_err(|_| VogixError::Config("could not render the layout".to_owned()))?;
    Ok(nix)
}

/// `vogix display …`: `serve` runs the daemon; the rest ask it.
pub fn handle_display(command: &crate::cli::DisplayCommands) -> crate::errors::Result<()> {
    use crate::cli::DisplayCommands;
    let request = match command {
        DisplayCommands::Serve => return serve(),
        DisplayCommands::List => Request::List,
        DisplayCommands::ExportNix {
            monitors_file: None,
        } => Request::ExportNix,
        DisplayCommands::ExportNix {
            monitors_file: Some(path),
        } => {
            print!("{}", export_nix_from_file(path)?);
            return Ok(());
        }
        DisplayCommands::Set {
            monitor,
            mode,
            scale,
            position,
            transform,
            enable,
            disable,
        } => Request::Set {
            monitor: monitor.clone(),
            mode: mode.clone(),
            scale: scale.clone(),
            position: position.clone(),
            transform: *transform,
            power: match (enable, disable) {
                (true, _) => Some("enabled".to_owned()),
                (_, true) => Some("disabled".to_owned()),
                _ => None,
            },
        },
        DisplayCommands::Confirm => Request::Confirm,
        DisplayCommands::Revert => Request::Revert,
        DisplayCommands::Reset { monitor } => Request::Reset {
            monitor: monitor.clone(),
        },
        DisplayCommands::Locked => Request::Locked,
        DisplayCommands::Unlocked => Request::Unlocked,
    };
    match request_reply(&request)? {
        Reply::Done { warning } => {
            if let Some(warning) = warning {
                eprintln!("warning: {warning}");
            }
            Ok(())
        }
        Reply::Refused { reason } => Err(crate::errors::VogixError::Config(reason)),
        Reply::Exported { nix } => {
            print!("{nix}");
            Ok(())
        }
        Reply::Listing { monitors } => {
            println!(
                "{}",
                serde_json::to_string_pretty(&monitors).expect("a listing always serialises")
            );
            Ok(())
        }
    }
}

mod server {
    use std::collections::HashMap;
    use std::io::{Read, Write};
    use std::os::unix::fs::PermissionsExt;
    use std::os::unix::net::{UnixListener, UnixStream};
    use std::path::PathBuf;
    use std::time::{Duration, Instant};

    use rustix::event::{PollFd, PollFlags, Timespec, poll};

    use super::{ListedMonitor, ProtocolError, Reply, Request, UserId, decode_request};
    use crate::display::identity::{
        ConnectedMonitor, MonitorIdentity, MonitorKey, ProfileKey, key_for,
    };
    use crate::display::profiles::ProfileStore;
    use crate::display::report::{ReportedMonitor, parse_report};
    use crate::display::rule::{ModeChoice, MonitorRule, OutputPower, Override, ScaleChoice};
    use crate::display::safe_apply::{
        Effect, Event, MonotonicInstant, OtherMonitors, Readback, Refusal, SafeApply,
    };
    use crate::display::scale::{LogicalFit, recommended_scale};
    use crate::display::state_file;
    use crate::input::hypr::Hypr;
    use crate::input::session_lock::SessionLock;

    const BELOW_SUPPORTED: &str = "below the supported 1920×1080 logical size";
    /// display.toml and its marker are the user's alone.
    const STATE_MODE: u32 = 0o600;

    fn runtime_dir() -> PathBuf {
        std::env::var_os("XDG_RUNTIME_DIR")
            .map(PathBuf::from)
            .unwrap_or_else(std::env::temp_dir)
            .join("vogix")
    }

    fn socket_path() -> PathBuf {
        runtime_dir().join("display.sock")
    }

    fn state_dir() -> PathBuf {
        dirs::state_dir()
            .unwrap_or_else(|| PathBuf::from(".local/state"))
            .join("vogix")
    }

    fn own_user() -> UserId {
        UserId::new(rustix::process::getuid().as_raw())
    }

    /// The CLI's side: one request, one reply. No daemon, no change (R2).
    pub fn request(request: &Request) -> crate::errors::Result<Reply> {
        let mut stream = UnixStream::connect(socket_path()).map_err(|error| {
            crate::errors::VogixError::Config(format!(
                "no vogix display daemon is running ({error}); start it with `vogix display serve`"
            ))
        })?;
        let body = serde_json::to_vec(request).expect("a request always serialises");
        stream.write_all(&body)?;
        stream.shutdown(std::net::Shutdown::Write)?;
        let mut reply = Vec::new();
        stream.read_to_end(&mut reply)?;
        serde_json::from_slice(&reply)
            .map_err(|error| crate::errors::VogixError::Config(format!("bad reply: {error}")))
    }

    /// Binds the control socket: dir 0700, socket 0600; a stale socket is
    /// removed only after a connect to it fails.
    fn bind() -> std::io::Result<UnixListener> {
        let dir = runtime_dir();
        std::fs::create_dir_all(&dir)?;
        std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(0o700))?;
        let path = socket_path();
        if path.exists() {
            if UnixStream::connect(&path).is_ok() {
                return Err(std::io::Error::other("a vogix display daemon already runs"));
            }
            std::fs::remove_file(&path)?;
        }
        let listener = UnixListener::bind(&path)?;
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600))?;
        Ok(listener)
    }

    /// What a Set is told while the session is locked (C7b, D1b).
    const LOCKED_REFUSAL: &str = "the session is locked: unlock, then change the display";

    /// A Set's refusal while the session is locked: Keep can't be reached (C7b).
    fn locked_refusal(session: SessionLock) -> Option<Reply> {
        match session {
            SessionLock::Locked => Some(Reply::Refused {
                reason: LOCKED_REFUSAL.to_owned(),
            }),
            SessionLock::Unlocked => None,
        }
    }

    struct Daemon {
        hypr: Hypr,
        started: Instant,
        machine: SafeApply,
        store: ProfileStore,
        /// The Nix baseline per monitor, snapshotted after `configreloaded` (C2).
        baseline: HashMap<MonitorKey, MonitorRule<'static>>,
        /// The last `monitors all -j` reply.
        report: String,
        profile: Option<ProfileKey>,
        pending_rule: Option<MonitorRule<'static>>,
        readback_due: Option<MonotonicInstant>,
        replies: Vec<Reply>,
        /// The session lock: read from Hyprland at start, then told by the lock
        /// surface (D1b). Locked, a change can't be kept, so a Set is refused.
        session: SessionLock,
    }

    /// The daemon: waits on Hyprland's events, the control socket and the next
    /// deadline, in one thread with one safe poll.
    pub fn serve() -> crate::errors::Result<()> {
        let hypr = Hypr::discover().ok_or_else(|| {
            crate::errors::VogixError::Config("no Hyprland instance found".into())
        })?;
        let mut events = hypr.connect_events()?;
        events.set_nonblocking(true)?;
        let listener = bind()?;
        listener.set_nonblocking(true)?;
        std::fs::create_dir_all(state_dir())?;
        let store = std::fs::read_to_string(state_dir().join("display.toml"))
            .ok()
            .map(|text| state_file::load(&text))
            .transpose()
            .map_err(|error| crate::errors::VogixError::Config(format!("display.toml: {error:?}")))?
            .unwrap_or_default();
        let mut daemon = Daemon {
            hypr,
            started: Instant::now(),
            machine: SafeApply::default(),
            store,
            baseline: HashMap::new(),
            report: String::new(),
            profile: None,
            pending_rule: None,
            readback_due: None,
            replies: Vec::new(),
            session: SessionLock::Unlocked,
        };
        daemon.recover_pending();
        // A daemon restarted while locked reads the lock itself; the lock surface
        // sends only changes (D1b).
        daemon.session = SessionLock::ask(Some(&daemon.hypr));
        // The first baseline is Nix's only right after a reload (C2), never
        // a snapshot of whatever runs now.
        daemon.hypr.query("reload")?;
        let mut pending_events = Vec::new();
        loop {
            let timeout = daemon.timeout();
            let mut fds = [
                PollFd::new(&events, PollFlags::IN),
                PollFd::new(&listener, PollFlags::IN),
            ];
            poll(&mut fds, timeout.as_ref()).map_err(std::io::Error::from)?;
            let events_ready = !fds[0].revents().is_empty();
            let control_ready = !fds[1].revents().is_empty();
            if events_ready {
                let mut chunk = [0_u8; 4096];
                match events.read(&mut chunk) {
                    Ok(0) => {
                        return Err(
                            std::io::Error::other("Hyprland closed its event socket").into()
                        );
                    }
                    Ok(read) => pending_events.extend_from_slice(&chunk[..read]),
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {}
                    Err(error) => return Err(error.into()),
                }
                while let Some(end) = pending_events.iter().position(|byte| *byte == b'\n') {
                    let line: Vec<u8> = pending_events.drain(..=end).collect();
                    daemon.on_compositor_event(&String::from_utf8_lossy(&line));
                }
            }
            if control_ready {
                while let Ok((stream, _)) = listener.accept() {
                    daemon.answer(stream);
                }
            }
            daemon.on_clock();
        }
    }

    impl Daemon {
        fn now(&self) -> MonotonicInstant {
            let elapsed = u64::try_from(self.started.elapsed().as_millis()).unwrap_or(u64::MAX);
            MonotonicInstant::from_milliseconds(elapsed)
        }

        /// Until the nearest deadline; `None` waits for an event alone.
        fn timeout(&self) -> Option<Timespec> {
            let now = self.now();
            let nearest = [self.machine.next_deadline(), self.readback_due]
                .into_iter()
                .flatten()
                .min()?;
            let wait = Duration::from_millis(now.until(nearest));
            Some(Timespec {
                tv_sec: i64::try_from(wait.as_secs()).unwrap_or(i64::MAX),
                tv_nsec: i64::from(wait.subsec_nanos()),
            })
        }

        fn on_clock(&mut self) {
            let now = self.now();
            if self.readback_due.is_some_and(|due| now >= due) {
                self.readback_due = None;
                let readback = self.readback();
                self.run(Event::ReadbackDone { readback });
            }
            self.run(Event::Tick { at: now });
        }

        fn readback(&mut self) -> Readback {
            let (Some(rule), Ok(report)) = (self.pending_rule, self.hypr.query("j/monitors all"))
            else {
                return Readback::NotYet;
            };
            self.report = report;
            let monitors = parse_report(&self.report).unwrap_or_default();
            monitors
                .iter()
                .find(|monitor| self.key_of(monitor, &monitors) == Some(rule.key))
                .map_or(Readback::NotYet, |monitor| monitor.readback(&rule))
        }

        fn key_of(
            &self,
            monitor: &ReportedMonitor<'_>,
            all: &[ReportedMonitor<'_>],
        ) -> Option<MonitorKey> {
            let known: Vec<MonitorIdentity> = self.store.known_identities().collect();
            monitor_key(monitor, all, &known)
        }

        /// A monitor event or a reload: re-read the connected set. A set that
        /// didn't change is vogix's own enable or disable (C4).
        fn on_compositor_event(&mut self, line: &str) {
            let name = line.split(">>").next().unwrap_or_default();
            let reloaded = name == "configreloaded";
            if !matches!(
                name,
                "monitoradded" | "monitoraddedv2" | "monitorremoved" | "monitorremovedv2"
            ) && !reloaded
            {
                return;
            }
            let Ok(report) = self.hypr.query("j/monitors all") else {
                return;
            };
            self.report = report;
            let monitors = parse_report(&self.report).unwrap_or_default();
            let connected: Vec<ConnectedMonitor> =
                monitors.iter().filter_map(|m| m.connected().ok()).collect();
            let known: Vec<MonitorIdentity> = self.store.known_identities().collect();
            let Ok(profile) = ProfileKey::for_connected(&connected, &known) else {
                log::warn!("vogix display: more monitors than a profile holds; Nix only");
                return;
            };
            if reloaded {
                // Right after a reload, what runs is Nix's (C2).
                self.baseline = monitors
                    .iter()
                    .filter_map(|monitor| {
                        let key = self.key_of(monitor, &monitors)?;
                        Some((key, monitor.current_rule(key).ok()?))
                    })
                    .collect();
            }
            let changed = self.profile != Some(profile);
            if changed && self.profile.is_some() {
                self.run(Event::Hotplugged);
            }
            if changed || reloaded {
                let from = if reloaded { None } else { self.profile };
                let plan = self.store.switch(from.as_ref(), &profile);
                for (key, changes) in plan.rules() {
                    self.apply(key, &changes);
                }
                self.profile = Some(profile);
            }
        }

        fn apply(&mut self, key: MonitorKey, changes: &Override) {
            let Some(baseline) = self.baseline.get(&key).copied() else {
                return;
            };
            let rule = baseline.with(changes);
            let mut lua = String::new();
            if rule.write_lua(&mut lua).is_ok()
                && let Err(error) = self.hypr.eval(&lua)
            {
                log::warn!("vogix display: Hyprland refused a monitor rule: {error}");
            }
            self.pending_rule = Some(rule);
        }

        fn run(&mut self, event: Event) {
            for effect in self.machine.on(event).as_slice().collect::<Vec<_>>() {
                match effect {
                    Effect::WritePending { key, confirmed } => self.write_pending(key, confirmed),
                    Effect::Apply { key, changes } => self.apply(key, &changes),
                    Effect::ReadbackAt { at } => self.readback_due = Some(at),
                    Effect::Persist { key, changes } => {
                        if let Some(profile) = self.profile
                            && self.store.persist(&profile, key, changes).is_ok()
                        {
                            self.save();
                        }
                    }
                    Effect::RemovePending => {
                        self.readback_due = None;
                        let _ = std::fs::remove_file(pending_path());
                    }
                    Effect::Refuse(refusal) => self.replies.push(Reply::Refused {
                        reason: match refusal {
                            Refusal::ChangePending => "confirm or revert the pending change first",
                            Refusal::LastEnabledMonitor => "no monitor would stay enabled",
                            Refusal::NothingPending => "nothing is pending",
                        }
                        .to_owned(),
                    }),
                }
            }
        }

        fn save(&self) {
            if let Err(error) = crate::fsutil::write_atomic(
                &state_dir().join("display.toml"),
                state_file::save(&self.store).as_bytes(),
                STATE_MODE,
            ) {
                log::warn!("vogix display: could not write display.toml: {error}");
            }
        }

        /// The marker is a display.toml with the one override to revert to (C7a).
        fn write_pending(&self, key: MonitorKey, confirmed: Override) {
            let Some(profile) = self.profile else { return };
            let mut marker = ProfileStore::default();
            if marker.persist(&profile, key, confirmed).is_ok() {
                let _ = crate::fsutil::write_atomic(
                    &pending_path(),
                    state_file::save(&marker).as_bytes(),
                    STATE_MODE,
                );
            }
        }

        fn recover_pending(&mut self) {
            // A marker means a change was never confirmed. The reload at start
            // re-applies Nix plus the confirmed overrides, which is the state the
            // marker names, so dropping it completes the revert (C7a).
            if pending_path().exists() {
                log::info!("vogix display: an unconfirmed change was pending; reverting it");
                let _ = std::fs::remove_file(pending_path());
            }
        }

        fn answer(&mut self, mut stream: UnixStream) {
            let _ = stream.set_read_timeout(Some(Duration::from_millis(500)));
            let peer = rustix::net::sockopt::socket_peercred(&stream)
                .map(|credentials| UserId::new(credentials.uid.as_raw()))
                .unwrap_or(UserId::new(u32::MAX));
            let mut bytes = Vec::new();
            let _ = (&mut stream)
                .take(super::REQUEST_LIMIT as u64 + 1)
                .read_to_end(&mut bytes);
            let reply = match decode_request(&bytes, peer, own_user()) {
                Ok(request) => self.handle(request),
                Err(ProtocolError::ForeignPeer) => return,
                Err(error) => Reply::Refused {
                    reason: format!("{error:?}"),
                },
            };
            let body = serde_json::to_vec(&reply).expect("a reply always serialises");
            let _ = stream.write_all(&body);
        }

        fn handle(&mut self, request: Request) -> Reply {
            self.replies.clear();
            let mut warning = None;
            match request {
                Request::List => return self.listing(),
                Request::ExportNix => {
                    let monitors = parse_report(&self.report).unwrap_or_default();
                    let mut nix = String::new();
                    return match crate::display::report::write_nix(&monitors, &mut nix) {
                        Ok(()) => Reply::Exported { nix },
                        Err(_) => Reply::Refused {
                            reason: "could not render the layout".to_owned(),
                        },
                    };
                }
                Request::Confirm => self.run(Event::Confirm),
                Request::Revert => self.run(Event::Revert),
                Request::Locked => {
                    self.session = SessionLock::Locked;
                    log::info!("vogix display: session locked");
                    self.run(Event::Locked);
                }
                Request::Unlocked => {
                    self.session = SessionLock::Unlocked;
                    log::info!("vogix display: session unlocked");
                }
                Request::Reset { monitor } => return self.reset(monitor.as_deref()),
                Request::Set {
                    monitor,
                    mode,
                    scale,
                    position,
                    transform,
                    power,
                } => {
                    if let Some(refusal) = locked_refusal(self.session) {
                        return refusal;
                    }
                    let changes = match state_file::override_from_text(
                        power.as_deref(),
                        mode.as_deref(),
                        position.as_deref(),
                        scale.as_deref(),
                        transform,
                    ) {
                        Ok(changes) => changes,
                        Err(error) => {
                            return Reply::Refused {
                                reason: format!("{error:?}"),
                            };
                        }
                    };
                    match self.set(&monitor, changes) {
                        Ok(note) => warning = note,
                        Err(reason) => return Reply::Refused { reason },
                    }
                }
            }
            self.replies.pop().unwrap_or(Reply::Done { warning })
        }

        fn set(&mut self, name: &str, changes: Override) -> Result<Option<String>, String> {
            let profile = self.profile.ok_or("no monitors known yet")?;
            let monitors = parse_report(&self.report).map_err(|error| format!("{error:?}"))?;
            let target = monitors
                .iter()
                .find(|monitor| {
                    monitor
                        .connected()
                        .is_ok_and(|c| c.connector.as_str() == name || c.identity.as_str() == name)
                })
                .ok_or_else(|| format!("no connected monitor named {name}"))?;
            let key = self.key_of(target, &monitors).ok_or("unreadable monitor")?;
            let current = target
                .current_rule(key)
                .map_err(|error| format!("{error:?}"))?;
            if let Some(ModeChoice::Exact(mode)) = changes.mode
                && !target.available_modes().flatten().any(|offered| {
                    offered.size == mode.size && offered.refresh.distance(mode.refresh) <= 10
                })
            {
                return Err(
                    "that mode isn't one the monitor offers (see `vogix display list`)".to_owned(),
                );
            }
            let size = match changes.mode.unwrap_or(current.mode) {
                ModeChoice::Exact(mode) => Some(mode.size),
                ModeChoice::Preferred => None,
            };
            let mut warning = None;
            if let (Some(ScaleChoice::Fixed(scale)), Some(size)) = (changes.scale, size) {
                if !scale.gives_whole_logical_pixels(size) {
                    return Err(
                        "that scale doesn't give whole logical pixels for the mode".to_owned()
                    );
                }
                if scale.logical_fit(size) == LogicalFit::BelowSupported {
                    warning = Some(BELOW_SUPPORTED.to_owned());
                }
            }
            let others = if monitors.iter().any(|monitor| {
                self.key_of(monitor, &monitors) != Some(key)
                    && monitor
                        .current_rule(key)
                        .is_ok_and(|rule| rule.power == OutputPower::Enabled)
            }) {
                OtherMonitors::SomeEnabled
            } else {
                OtherMonitors::NoneEnabled
            };
            let confirmed = self.store.confirmed(&profile, &key);
            let at = self.now();
            self.run(Event::Set {
                key,
                confirmed,
                changes,
                others,
                at,
            });
            Ok(warning)
        }

        fn reset(&mut self, monitor: Option<&str>) -> Reply {
            let Some(profile) = self.profile else {
                return Reply::Refused {
                    reason: "no monitors known yet".to_owned(),
                };
            };
            match monitor {
                None => {
                    // display.toml first, then the reload: the configreloaded
                    // handler then finds nothing to re-apply (C3).
                    self.store.reset(&profile, None);
                    self.save();
                    if let Err(error) = self.hypr.query("reload") {
                        return Reply::Refused {
                            reason: error.to_string(),
                        };
                    }
                }
                Some(name) => {
                    let monitors = parse_report(&self.report).unwrap_or_default();
                    let Some(key) = monitors
                        .iter()
                        .find(|m| {
                            m.connected().is_ok_and(|c| {
                                c.connector.as_str() == name || c.identity.as_str() == name
                            })
                        })
                        .and_then(|m| self.key_of(m, &monitors))
                    else {
                        return Reply::Refused {
                            reason: format!("no connected monitor named {name}"),
                        };
                    };
                    self.store.reset(&profile, Some(&key));
                    self.save();
                    self.apply(key, &Override::default());
                }
            }
            Reply::Done { warning: None }
        }

        fn listing(&self) -> Reply {
            let monitors = parse_report(&self.report).unwrap_or_default();
            Reply::Listing {
                monitors: monitors
                    .iter()
                    .filter_map(|monitor| {
                        let connected = monitor.connected().ok()?;
                        let key = self.key_of(monitor, &monitors)?;
                        let rule = monitor.current_rule(key).ok()?;
                        let (ModeChoice::Exact(mode), ScaleChoice::Fixed(scale)) =
                            (rule.mode, rule.scale)
                        else {
                            return None;
                        };
                        let recommended = recommended_scale(mode.size, monitor.physical()).scale;
                        Some(ListedMonitor {
                            connector: connected.connector.as_str().to_owned(),
                            description: connected.identity.as_str().to_owned(),
                            mode: format!("{}@{}", mode.size, mode.refresh),
                            scale: scale.to_string(),
                            recommended_scale: recommended.to_string(),
                            note: (scale.logical_fit(mode.size) == LogicalFit::BelowSupported)
                                .then(|| super::server::BELOW_SUPPORTED.to_owned()),
                        })
                    })
                    .collect(),
            }
        }
    }

    /// `monitor`'s key among the `all` connected, and the identities stored
    /// profiles know of (C9): bound to its connector when its `desc:` selector
    /// would also catch a twin, connected or only remembered.
    fn monitor_key(
        monitor: &ReportedMonitor<'_>,
        all: &[ReportedMonitor<'_>],
        known: &[MonitorIdentity],
    ) -> Option<MonitorKey> {
        let connected: Vec<ConnectedMonitor> =
            all.iter().filter_map(|m| m.connected().ok()).collect();
        Some(key_for(&monitor.connected().ok()?, &connected, known))
    }

    fn pending_path() -> PathBuf {
        state_dir().join("display-pending.toml")
    }

    #[cfg(test)]
    mod tests {
        use super::*;
        use crate::display::identity::{Connector, ConnectorBinding};
        use crate::display::rule::Override;

        const DELL_WITH_SERIAL: &str = "Dell Inc. DELL U2720Q 5KC0R83";
        const DELL_CONNECTOR: &str = "DP-1";
        /// The serial-less twin alone, as monitors all -j reports it.
        const SERIAL_LESS_ALONE: &str = r#"[{ "id": 0, "name": "DP-1", "description": "Dell Inc. DELL U2720Q",
            "make": "Dell Inc.", "model": "DELL U2720Q", "serial": "",
            "width": 3840, "height": 2160, "physicalWidth": 600, "physicalHeight": 340,
            "refreshRate": 60.0, "x": 0, "y": 0, "scale": 1.5, "transform": 0,
            "disabled": false, "availableModes": [] }]"#;

        #[test]
        fn a_set_is_refused_while_the_session_is_locked() {
            assert_eq!(
                locked_refusal(SessionLock::Locked),
                Some(Reply::Refused {
                    reason: LOCKED_REFUSAL.to_owned(),
                })
            );
        }

        #[test]
        fn a_set_goes_ahead_once_the_session_is_unlocked() {
            assert_eq!(locked_refusal(SessionLock::Unlocked), None);
        }

        /// C9: a profile stored while the serial-bearing Dell was connected
        /// makes the serial-less one bind to its connector even when it is
        /// the only monitor, so its `desc:` rule can never catch the other.
        #[test]
        fn a_twin_known_only_from_a_profile_binds_the_connector() {
            let twin = ConnectedMonitor {
                identity: MonitorIdentity::new(DELL_WITH_SERIAL).expect("fits"),
                connector: Connector::new(DELL_CONNECTOR).expect("fits"),
            };
            let profile = ProfileKey::for_connected(&[twin], &[]).expect("fits");
            let mut store = ProfileStore::default();
            store
                .persist(&profile, key_for(&twin, &[twin], &[]), Override::default())
                .expect("room");
            let known: Vec<MonitorIdentity> = store.known_identities().collect();
            let monitors = parse_report(SERIAL_LESS_ALONE).expect("parses");
            let key = monitor_key(&monitors[0], &monitors, &known).expect("a key");
            assert_eq!(
                key.binding,
                ConnectorBinding::Bound(Connector::new(DELL_CONNECTOR).expect("fits"))
            );
        }
    }
}
