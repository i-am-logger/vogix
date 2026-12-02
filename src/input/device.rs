//! The device layer: the keystroke router and the evdev grab/uinput loop.
//!
//! [`Router`] is the brain and is pure: feed it `(code, value, now)` and it
//! returns [`Effect`]s (emit a key, dispatch a Hyprland action, note a mode
//! change). It interprets the *loaded* schema — the engine, the tap/hold
//! detector, and the binding tables are all driven by [`super::schema`], nothing
//! is hard-coded. [`run`] is the thin I/O shell: it grabs the real keyboard,
//! creates a uinput device, and pumps events through the router.
//!
//! Modifier policy: Shift/Ctrl/Alt always pass through (so typing and app
//! shortcuts work) and are tracked for chord matching. Super is conditional —
//! when a remap paradigm is active (macOS Super→Ctrl) it is SWALLOWED (vogix owns
//! every Super-combo; the remap synthesizes the target). When no remap is active
//! (`remap = none`, the flat default) Super is RE-EMITTED so Hyprland sees it held
//! for pointer binds (Super+drag/scroll). Either way the *base* key of a bound or
//! unmapped Super-combo is swallowed, so no compositor keyboard bind double-fires.
//! In catchall (`submap`) modes every unbound key is swallowed too; in passthrough
//! modes unbound keys are re-emitted. CapsLock is swallowed as the mode trigger
//! only when a dual-role layer is configured; with no such layer (the flat
//! default) it passes through as an ordinary CapsLock.

use super::compositor_requests::{CompositorRequests, LaunchedApps, Outcome, Request};
use super::health;
use super::keys::{
    Chord, Modifier, Mods, is_capslock, key_to_keycode, keycode_to_key, modifier_code, modifier_of,
    modifiers_to_mods, parse_chord,
};
use super::locks;
use super::schema::{ActionKind, Schema, parse_action};
use super::session::{SeatPolicy, UserId};
use super::session_lock::SessionLock;

/// logind's seat files, and the seat the daemon serves (F1d).
const SEATS_DIR: &str = "/run/systemd/seats";
const SEAT0: &str = "/run/systemd/seats/seat0";
use super::taphold::{CapsDetector, CapsEvent, CapsIntent};
use evdev::KeyCode;
use pr4xis::engine::Engine;
use pr4xis_domains::applied::hmi::input::engine::{ModeTransition, drive, new_input_engine};
use pr4xis_domains::applied::hmi::input::keybindings::{
    Key, KeyCombo, Modifier as PxMod, RemapSet,
};
use pr4xis_domains::applied::hmi::input::modes::ModeId;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::time::{Duration, Instant};

/// The name of our virtual re-emit device. We must never grab it back, or the
/// engine would capture its own emitted events; the device filter
/// ([`super::devfilter`]) shares this exact exclusion.
pub(crate) const VIRTUAL_NAME: &str = "vogix-input";

/// A side effect the I/O shell should perform.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Effect {
    /// Emit a key event on the virtual device (passthrough or synthesized).
    Emit { code: u16, value: i32 },
    /// Run a Hyprland action string over the control socket.
    Dispatch(String),
    /// Set a Hyprland keyword over the control socket (`keyword <key> <value>`),
    /// e.g. a per-mode border colour — the mode-visibility surface.
    Keyword { key: String, value: String },
    /// The active mode changed (for visuals / logging / the desktop shell's MODE cell).
    ModeChanged(String),
}

/// One grabbed keyboard the engine owns: the evdev device, its `/dev/input`
/// node (to dedup inotify add events), its observability identity +
/// counters, and its lock LEDs. Held in a stable `Vec<Option<Grabbed>>` slot —
/// a slot is `None`d when its device unplugs (so the counter indices never
/// shift) and a hotplugged keyboard reuses a free slot or pushes a new one.
struct Grabbed {
    dev: evdev::Device,
    node: std::path::PathBuf,
    meta: health::DeviceMeta,
    counters: health::Counters,
    leds: locks::Leds,
}

/// A binding resolved from the schema for fast lookup.
#[derive(Debug, Clone)]
struct Resolved {
    action: ActionKind,
    exit_after: bool,
    repeat: bool,
}

/// The pure keystroke router — interprets the loaded schema.
pub struct Router {
    /// `Option` only so we can move through the move-based `Engine::next`.
    engine: Option<Engine<ModeTransition>>,
    detector: CapsDetector,
    mods: Mods,
    /// The exact keycodes of the modifiers vogix currently holds down on the
    /// compositor (left vs right kept distinct; passthrough Super included,
    /// swallowed Super not). `mods` answers "is Shift held?" for chord matching;
    /// this answers "which physical key must be released?" so a shutdown or a
    /// disconnect emits a key-up for the SAME keycode that was pressed.
    held_mod_codes: BTreeSet<u16>,
    /// mode name → (chord → binding).
    bindings: HashMap<String, HashMap<Chord, Resolved>>,
    /// mode name → catchall (swallows unbound keys).
    catchall: HashMap<String, bool>,
    /// The paradigm's Super-modifier remap set (e.g. macOS-Command: Super+C →
    /// Ctrl+C), a praxis `RemapSet` consulted via `apply`.
    remaps: RemapSet,
    /// Window classes that are terminals — the remap is context-adjusted there.
    terminal_classes: HashSet<String>,
    /// The focused window's class (fed by the I/O shell from Hyprland's
    /// active-window event stream); drives the terminal-aware remap policy.
    active_class: Option<String>,
    /// Per-mode border SLOTS (semantic keys) for the visibility surface.
    mode_colors: HashMap<String, String>,
    /// The inactive border's role from the schema (LFX21).
    inactive_border: crate::theme::border::BorderRole,
    /// The current theme's semantic palette (slot → "#rrggbb"), the border
    /// slots resolve through it. Seeded/refreshed OFF the keypress path:
    /// once at startup and, when auto-refresh is armed, re-read on a mode
    /// change if the theme state changed since (one mtime stat — mode
    /// changes are human-rate, never per-key).
    semantic: HashMap<String, String>,
    /// Arm the mtime-guarded semantic refresh (the run path; tests seed
    /// `semantic` directly and leave this off so no host files are read).
    semantic_auto: bool,
    semantic_mtime: Option<std::time::SystemTime>,
    /// Timestamp (ms) of the last input event — drives sticky-mode idle revert.
    last_activity: u64,
    /// Idle threshold (ms) after which a sticky mode auto-reverts (loaded).
    sticky_idle_ms: u64,
    caps_target: Option<ModeId>,
    root: ModeId,
    /// Re-emit Super to the compositor instead of swallowing it. True when no
    /// remap paradigm is active (`remap = none`, the flat default) — so Hyprland
    /// sees Super held and pointer binds resolve (Super+drag move/resize,
    /// Super+scroll). False under a remap (macOS Super→Ctrl), where Super stays
    /// hidden and the remap synthesizes the target.
    super_passthrough: bool,
}

impl Router {
    /// Build a router from the loaded schema.
    pub fn new(schema: &Schema) -> Self {
        let graph = schema.build_mode_graph();
        let root = graph.root.clone();
        // "Catchall" (does a mode swallow unbound keys?) is a praxis
        // ModeProperties quality — read it from the built graph, the single
        // source of truth, rather than recomputing kind=="submap" here.
        let catchall: HashMap<String, bool> = graph
            .modes
            .iter()
            .map(|(id, props)| (id.0.clone(), props.catchall))
            .collect();
        let engine = Some(new_input_engine(graph));

        let mut bindings = HashMap::new();
        for (mode_name, mode_spec) in &schema.modes {
            let mut map = HashMap::new();
            for b in mode_spec.bindings.values() {
                if let Some(chord) = parse_chord(&b.key) {
                    map.insert(
                        chord,
                        Resolved {
                            action: parse_action(&b.action),
                            exit_after: b.exit_after,
                            repeat: b.repeat,
                        },
                    );
                }
            }
            // Esc safety-net: a mode's `exit` key always returns to root, so the
            // user can never be stranded (Harel reachable-default; the engine's
            // always-legal ExitToRoot). Synthesized ONLY for catchall (submap)
            // modes — in normal/passthrough modes (app, console) the exit key
            // must reach the focused application (Esc in vim/dialogs/tmux), so we
            // never swallow it there. An explicit binding for the same key wins.
            if *catchall.get(mode_name).unwrap_or(&false)
                && let Some(chord) = mode_spec.exit.as_deref().and_then(parse_chord)
            {
                map.entry(chord).or_insert(Resolved {
                    action: ActionKind::Submap("reset".to_string()),
                    exit_after: false,
                    repeat: false,
                });
            }
            bindings.insert(mode_name.clone(), map);
        }

        // The remap set comes from the loaded interaction paradigm (a praxis
        // preset, e.g. macos_remap) — cited + axiom-checkable, not a hand table.
        let remaps = schema.remap_set();
        // Re-emit Super (HELD) to the compositor whenever every remap target is a
        // copy/paste Ctrl(+Shift) chord — those are synthesized as separate taps
        // (with the held Super briefly masked, see `emit_chord_tap`), so Super can
        // stay held for pointer binds (Super+drag/scroll). The empty set
        // (`remap = none`) is vacuously true. The full macOS remap (21 Ctrl
        // injections) returns false → Super stays swallowed so its synthesized
        // Ctrls aren't shadowed by a held Super.
        let super_passthrough = remaps.remaps.iter().all(|r| {
            matches!(r.to.key, Key::Letter('c') | Key::Letter('v'))
                && r.to.modifiers == [PxMod::Ctrl]
        });

        Self {
            engine,
            detector: CapsDetector::new(schema.tap_hold_ms()),
            mods: Mods::default(),
            held_mod_codes: BTreeSet::new(),
            bindings,
            catchall,
            remaps,
            super_passthrough,
            terminal_classes: schema.terminal_classes.iter().cloned().collect(),
            active_class: None,
            mode_colors: schema
                .mode_colors
                .iter()
                .filter(|(_, c)| !c.slot.is_empty())
                .map(|(m, c)| (m.clone(), c.slot.clone()))
                .collect(),
            inactive_border: schema.inactive_border,
            semantic: HashMap::new(),
            semantic_auto: false,
            semantic_mtime: None,
            last_activity: 0,
            sticky_idle_ms: schema.sticky_idle_ms(),
            caps_target: schema.caps_target().map(ModeId::new),
            root,
        }
    }

    /// True when a STICKY (locked) mode is active — the only kind that idle-reverts.
    fn sticky_active(&self) -> bool {
        self.engine
            .as_ref()
            .expect("engine present")
            .situation()
            .sticky
    }

    /// When (in the event clock) a sticky mode should auto-revert if still idle.
    /// `None` unless a sticky mode is active. The poll loop folds this into its
    /// wake-up deadline.
    pub fn idle_deadline(&self) -> Option<u64> {
        self.sticky_active()
            .then(|| self.last_activity + self.sticky_idle_ms)
    }

    /// Auto-revert a sticky mode to root once it has been idle past the
    /// threshold (a forgotten sticky mode self-heals). No-op otherwise.
    pub fn on_idle(&mut self, now: u64) -> Vec<Effect> {
        let mut fx = Vec::new();
        if self.sticky_active() && now.saturating_sub(self.last_activity) >= self.sticky_idle_ms {
            self.apply_and_note(ModeTransition::ExitToRoot, &mut fx);
        }
        fx
    }

    /// Returns to the root mode, as the I/O shell asks when it finds the session
    /// locked (F3a): a mode entered at the lock would swallow the password's keys.
    /// Every dispatch a binding can send: the relay runs only these (F1c).
    pub fn dispatches(&self) -> std::collections::HashSet<String> {
        self.bindings
            .values()
            .flat_map(HashMap::values)
            .filter_map(|resolved| match &resolved.action {
                ActionKind::Dispatch(action) => Some(action.clone()),
                ActionKind::Submap(_) => None,
            })
            .collect()
    }

    /// Returns to the root mode (F3a, F1c).
    pub fn exit_to_root(&mut self) -> Vec<Effect> {
        let mut fx = Vec::new();
        self.apply_and_note(ModeTransition::ExitToRoot, &mut fx);
        fx
    }

    /// Update the focused-window class (fed by the I/O shell from the Hyprland
    /// active-window event stream). Drives the terminal-aware Super→Ctrl policy.
    pub fn set_active_class(&mut self, class: Option<String>) {
        self.active_class = class;
    }

    /// True when the focused window is a known terminal class.
    fn active_is_terminal(&self) -> bool {
        self.active_class
            .as_ref()
            .is_some_and(|c| self.terminal_classes.contains(c))
    }

    /// The current mode name.
    pub fn mode(&self) -> String {
        self.engine
            .as_ref()
            .expect("engine present")
            .situation()
            .mode
            .0
            .clone()
    }

    /// The graph's root mode name (what "no active mode" reads as).
    pub fn root_mode(&self) -> String {
        self.root.0.clone()
    }

    /// The detector's next poll deadline (ms), if a caps gesture is pending.
    pub fn deadline(&self) -> Option<u64> {
        self.detector.deadline()
    }

    fn at_root(&self) -> bool {
        self.mode() == self.root.0
    }

    fn apply(&mut self, action: ModeTransition) {
        let e = self.engine.take().expect("engine present");
        self.engine = Some(drive(e, action));
    }

    /// Apply a transition and push `ModeChanged` ONLY when the mode actually
    /// changed. Without this guard a no-op transition (e.g. `ReleaseHold` while
    /// already at root, or a tap that exits a mode the engine has already left)
    /// still emitted a `ModeChanged` — which is what produced the spurious
    /// double `mode → app` lines seen in the journal.
    fn apply_and_note(&mut self, action: ModeTransition, fx: &mut Vec<Effect>) {
        let from = self.mode();
        self.apply(action);
        let to = self.mode();
        if from != to {
            fx.push(Effect::ModeChanged(to.clone()));
            self.push_border(&to, fx);
        }
    }

    /// Mode-visibility surface: paint the active-window border for `mode` so the
    /// user can always SEE the current mode (the cure for mode error — Norman
    /// 1981). The mode's SLOT is loaded data; the hex comes from the CURRENT
    /// theme's semantic palette, so a theme switch recolors the cue without a
    /// schema rebuild. A mode with no slot, or a slot the palette can't
    /// resolve, simply isn't painted.
    fn push_border(&mut self, mode: &str, fx: &mut Vec<Effect>) {
        let Some(slot) = self.mode_colors.get(mode).cloned() else {
            return;
        };
        self.maybe_refresh_semantic();
        // The same rule the daemon's theme apply paints by (theme::border).
        let Some(border) =
            crate::theme::border::border_colours(&self.semantic, &slot, self.inactive_border)
        else {
            return;
        };
        fx.push(Effect::Keyword {
            key: "general:col.active_border".into(),
            value: crate::theme::border::hypr_rgb(border.active),
        });
        fx.push(Effect::Keyword {
            key: "general:col.inactive_border".into(),
            value: crate::theme::border::hypr_rgb(border.inactive),
        });
    }

    /// Seed the semantic palette and arm the mtime-guarded auto-refresh (the
    /// run path calls this once at startup; tests use [`Self::set_semantic`]).
    pub fn arm_semantic(&mut self) {
        self.semantic_auto = true;
        self.semantic_mtime = None;
        self.maybe_refresh_semantic();
    }

    /// Inject a semantic palette directly (tests, and any caller that already
    /// resolved one). Leaves auto-refresh off.
    #[cfg_attr(not(test), allow(dead_code))]
    pub fn set_semantic(&mut self, semantic: HashMap<String, String>) {
        self.semantic = semantic;
    }

    /// Re-read the current theme's semantic colors when the theme state file
    /// changed since the last read. One stat on the happy path; full file
    /// reads only after an actual theme switch.
    fn maybe_refresh_semantic(&mut self) {
        if !self.semantic_auto {
            return;
        }
        let state_path = crate::config::Config::state_dir().join("state.toml");
        let mtime = std::fs::metadata(&state_path)
            .and_then(|m| m.modified())
            .ok();
        if mtime == self.semantic_mtime && !self.semantic.is_empty() {
            return;
        }
        self.semantic_mtime = mtime;
        if let Some(colors) = Self::load_semantic() {
            self.semantic = colors;
        }
    }

    /// The current semantic palette: the desktop contract file first (one
    /// read, atomic through the current-theme symlink), the theme sources
    /// second (terminal-only vogix users have no desktop contract).
    fn load_semantic() -> Option<HashMap<String, String>> {
        let contract =
            crate::config::Config::state_dir().join("current-theme/vogix-desktop/theme.json");
        if let Ok(raw) = std::fs::read_to_string(&contract)
            && let Some(sem) = serde_json::from_str::<serde_json::Value>(&raw)
                .ok()
                .and_then(|v| v.get("semantic").cloned())
                .and_then(|s| s.as_object().cloned())
        {
            return Some(
                sem.iter()
                    .filter_map(|(k, v)| v.as_str().map(|s| (k.clone(), s.to_string())))
                    .collect(),
            );
        }
        let (config, state) = crate::state::State::load_with_config().ok()?;
        crate::commands::shader::load_current_theme_colors(&config, &state).ok()
    }

    /// Border effects for the CURRENT mode — painted once at startup so the
    /// visibility cue is correct from the start (a prior session may have left a
    /// non-app border on the compositor across an engine restart).
    pub fn paint_current_mode(&mut self) -> Vec<Effect> {
        let mut fx = Vec::new();
        let mode = self.mode().to_string();
        self.push_border(&mode, &mut fx);
        fx
    }

    /// Poll deadline elapsed — let a pure caps-hold resolve.
    pub fn on_timeout(&mut self, now: u64) -> Vec<Effect> {
        let mut fx = Vec::new();
        if let Some(CapsIntent::HoldStart) = self.detector.feed(CapsEvent::Timeout(now)) {
            self.enter_momentary(&mut fx);
        }
        fx
    }

    /// Process one key event; returns the effects to perform.
    pub fn on_key(&mut self, code: u16, value: i32, now: u64) -> Vec<Effect> {
        let key = KeyCode(code);
        let mut fx = Vec::new();
        self.last_activity = now; // any input resets the sticky-idle timer

        // CapsLock — the mode trigger; never emitted. EXCEPT when no dual-role
        // layer is configured (`caps_target` is None — the flat default): the
        // tap/hold intents would be no-ops, so swallowing it would make CapsLock
        // a dead key. Pass it through so it stays an ordinary CapsLock.
        if is_capslock(key) {
            if self.caps_target.is_none() {
                fx.push(Effect::Emit { code, value });
                return fx;
            }
            let intent = match value {
                1 => self.detector.feed(CapsEvent::CapsDown(now)),
                0 => self.detector.feed(CapsEvent::CapsUp(now)),
                _ => None, // ignore caps auto-repeat
            };
            if let Some(i) = intent {
                self.handle_caps_intent(i, &mut fx);
            }
            return fx;
        }

        // Any other key DOWN may resolve a pending caps-hold (tap-hold-press).
        if value == 1
            && let Some(CapsIntent::HoldStart) = self.detector.feed(CapsEvent::OtherKeyDown(now))
        {
            self.enter_momentary(&mut fx);
        }

        // Modifier keys: track state; re-emit. Shift/Ctrl/Alt always pass through.
        // Super is conditional: when NO remap paradigm is active (`super_passthrough`
        // — the flat default's `remap = none`), re-emit Super so it reaches Hyprland
        // HELD and compositor-side POINTER binds resolve — `bindm` Super+drag
        // (move/resize) and Super+scroll workspace cycling, which the engine cannot
        // serve itself (it grabs keyboards only, not the pointer). Keyboard Super-
        // combos stay vogix-owned either way: the *base* key of a bound/unmapped
        // Super-combo is swallowed below, so Hyprland sees Super held but no base
        // key, and no Hyprland keyboard bind double-fires. When a remap IS active
        // (e.g. macOS Super→Ctrl), Super stays SWALLOWED — the remap synthesizes the
        // target (Ctrl…) and Hyprland must never see the raw Super.
        if let Some(m) = modifier_of(key) {
            if value != 2 {
                self.mods.set(m, value == 1);
            }
            if m != Modifier::Super || self.super_passthrough {
                // Track the exact keycode we now hold on the compositor, so the
                // matching release (shutdown / disconnect) emits the same
                // left/right key — and only for a Super we actually emit.
                match value {
                    1 => {
                        self.held_mod_codes.insert(code);
                    }
                    0 => {
                        self.held_mod_codes.remove(&code);
                    }
                    _ => {}
                }
                fx.push(Effect::Emit { code, value });
            }
            return fx;
        }

        let is_press = value == 1;
        let is_repeat = value == 2;
        let mode = self.mode();
        let chord = Chord {
            mods: self.mods,
            code,
        };

        log::trace!(
            "key {:?} val={value} mode={mode} mods={:?}",
            KeyCode(code),
            self.mods
        );

        // Bound in the current mode?
        if let Some(res) = self.bindings.get(&mode).and_then(|m| m.get(&chord)) {
            let res = res.clone();
            if is_press || (is_repeat && res.repeat) {
                log::debug!(
                    "bound {:?} mode={mode} → {:?} (exit_after={}, repeat={})",
                    KeyCode(code),
                    res.action,
                    res.exit_after,
                    res.repeat
                );
                self.run_binding(&res, is_repeat, &mut fx);
            }
            return fx; // a bound key is always swallowed
        }

        // Paradigm remap (macOS-Command: Super+letter → Ctrl+letter), via the
        // praxis RemapSet. Only when Super is the SOLE modifier — the remap source
        // is `Super + key`, so Super+Shift+C is a *different* combo and must not
        // fire the Super+C remap (which, with Shift held, would inject Ctrl+Shift+C).
        if self.mods
            == (Mods {
                sup: true,
                shift: false,
                ctrl: false,
                alt: false,
            })
            && let Some(key) = keycode_to_key(code)
        {
            let from = KeyCombo::new(key).with_mod(PxMod::Super);
            if let Some(to) = self.remaps.apply(&from).cloned() {
                if is_press {
                    // In a terminal a bare Ctrl+C (VINTR under ISIG) sends SIGINT
                    // to the foreground process group (POSIX termios) — the macOS
                    // copy gesture would KILL the running job. So re-target
                    // copy/paste to the universal terminal combo Ctrl+Shift+C/V,
                    // and suppress every other remap so we never inject readline
                    // control codes (Ctrl+A start-of-line, Ctrl+W kill-word, …).
                    // Real Ctrl+C (no Super) still passes straight through as SIGINT.
                    let target = if self.active_is_terminal() {
                        terminal_copy_paste_target(&to)
                    } else {
                        Some(to.clone())
                    };
                    match target.as_ref().and_then(keycombo_to_chord) {
                        Some(chord) => {
                            log::debug!("remap super+{:?} → {}", KeyCode(code), to.display());
                            self.emit_chord_tap(&chord, &mut fx);
                        }
                        None => {
                            log::debug!("remap suppressed/unmappable: super+{:?}", KeyCode(code))
                        }
                    }
                }
                return fx; // swallow the original super-combo (incl. release/repeat)
            }
        }

        // A Super-combo that matched neither a binding nor a remap is still OWNED
        // by vogix — Super was already swallowed above, so falling through to the
        // passthrough re-emit would type the bare base key (e.g. Super+h → a stray
        // "h") into the focused app. Drop any unmapped Super-combo instead.
        if self.mods.sup {
            if is_press {
                log::debug!("unmapped super-combo swallowed: super+{:?}", KeyCode(code));
            }
            return fx;
        }

        // Unbound: catchall swallows; passthrough re-emits.
        if *self.catchall.get(&mode).unwrap_or(&false) {
            if is_press {
                log::debug!(
                    "unbound {:?} mode={mode} — swallowed (catchall)",
                    KeyCode(code)
                );
            }
        } else {
            log::trace!(
                "unbound {:?} mode={mode} — re-emitted (passthrough)",
                KeyCode(code)
            );
            fx.push(Effect::Emit { code, value });
        }
        fx
    }

    fn run_binding(&mut self, res: &Resolved, is_repeat: bool, fx: &mut Vec<Effect>) {
        match &res.action {
            // Mode switches don't repeat.
            ActionKind::Submap(target) if !is_repeat => {
                let action = if target == "reset" {
                    ModeTransition::ExitToRoot
                } else {
                    ModeTransition::Switch(ModeId::new(target))
                };
                self.apply_and_note(action, fx);
            }
            ActionKind::Submap(_) => {}
            ActionKind::Dispatch(s) => {
                fx.push(Effect::Dispatch(s.clone()));
                if res.exit_after && !is_repeat {
                    self.apply_and_note(ModeTransition::ExitToRoot, fx);
                }
            }
        }
    }

    fn handle_caps_intent(&mut self, intent: CapsIntent, fx: &mut Vec<Effect>) {
        match intent {
            CapsIntent::HoldStart => self.enter_momentary(fx),
            CapsIntent::HoldEnd => self.apply_and_note(ModeTransition::ReleaseHold, fx),
            CapsIntent::Tap => {
                if self.at_root() {
                    if let Some(t) = self.caps_target.clone() {
                        self.apply_and_note(ModeTransition::EnterSticky(t), fx);
                    }
                } else {
                    self.apply_and_note(ModeTransition::ExitToRoot, fx);
                }
            }
        }
    }

    fn enter_momentary(&mut self, fx: &mut Vec<Effect>) {
        // Only enter from root; if already in a (sticky) mode, keep it.
        if self.at_root()
            && let Some(t) = self.caps_target.clone()
        {
            self.apply_and_note(ModeTransition::EnterMomentary(t), fx);
        }
    }

    /// Emit a full press+release of a chord (modifiers wrap the base key).
    ///
    /// If a re-emitted Super is currently held (`super_passthrough`, kept down for
    /// pointer binds) and the synthesized chord does NOT itself want Super, briefly
    /// RELEASE Super around the chord — otherwise the focused app would see e.g.
    /// Super+Ctrl+C instead of Ctrl+C and would not copy. Super is re-pressed after
    /// (the user is still physically holding it). The mask uses the EXACT Meta
    /// key(s) held (left and/or right, read from the tracked held set), so it never
    /// strands a hardcoded left Meta when the right one is held. When Super is
    /// swallowed (the full macOS remap, `super_passthrough = false`) this is a no-op.
    fn emit_chord_tap(&self, c: &Chord, fx: &mut Vec<Effect>) {
        let mask_super = self.super_passthrough && self.mods.sup && !c.mods.sup;
        // The exact Super keycode(s) we currently hold on the compositor, so the
        // mask releases and re-presses the SAME key the user is holding rather
        // than a hardcoded left Meta that would no-op a held right Meta and leave
        // an untracked left Meta stuck down.
        let held_super: Vec<u16> = if mask_super {
            self.held_mod_codes
                .iter()
                .copied()
                .filter(|&code| modifier_of(KeyCode(code)) == Some(Modifier::Super))
                .collect()
        } else {
            Vec::new()
        };
        for code in &held_super {
            fx.push(Effect::Emit {
                code: *code,
                value: 0,
            });
        }
        let mut mod_codes = Vec::new();
        if c.mods.ctrl {
            mod_codes.push(modifier_code(Modifier::Ctrl).0);
        }
        if c.mods.shift {
            mod_codes.push(modifier_code(Modifier::Shift).0);
        }
        if c.mods.alt {
            mod_codes.push(modifier_code(Modifier::Alt).0);
        }
        if c.mods.sup {
            mod_codes.push(modifier_code(Modifier::Super).0);
        }
        for m in &mod_codes {
            fx.push(Effect::Emit { code: *m, value: 1 });
        }
        fx.push(Effect::Emit {
            code: c.code,
            value: 1,
        });
        fx.push(Effect::Emit {
            code: c.code,
            value: 0,
        });
        for m in mod_codes.iter().rev() {
            fx.push(Effect::Emit { code: *m, value: 0 });
        }
        for code in held_super.iter().rev() {
            fx.push(Effect::Emit {
                code: *code,
                value: 1,
            });
        }
    }

    /// Initialize tracked modifier state from the keys physically held at grab
    /// time. The router starts with no modifiers held, so a Shift/Ctrl/Alt still
    /// down across an engine (re)start would be lost — chords would mismatch
    /// until the user re-pressed it. Only modifiers are synced; normal keys are
    /// matched on their own subsequent down events.
    pub fn sync_held_keys(&mut self, held: impl IntoIterator<Item = u16>) {
        for code in held {
            if let Some(m) = modifier_of(KeyCode(code)) {
                self.mods.set(m, true);
                // Record the held keycode (only for a modifier we emit) so a
                // later shutdown/disconnect releases the exact key.
                if m != Modifier::Super || self.super_passthrough {
                    self.held_mod_codes.insert(code);
                }
            }
        }
    }

    /// Key-up effects releasing every modifier vogix currently holds down on the
    /// compositor — for a clean shutdown. The engine re-emits a modifier as the
    /// user holds it; if it exits (SIGTERM on `systemctl stop`/restart) while one
    /// is down, the compositor is left with a stuck modifier that corrupts every
    /// later keystroke (a lockout-class bug). Emits the exact keycode held, so a
    /// right-hand modifier is cleared by its right key, and a passthrough Super is
    /// released too (a swallowed Super was never emitted, so it is not tracked).
    pub fn release_held_modifiers(&self) -> Vec<Effect> {
        self.held_mod_codes
            .iter()
            .map(|&code| Effect::Emit { code, value: 0 })
            .collect()
    }

    /// On a hotplug change, re-derive the held-modifier state from the keyboards
    /// that REMAIN and release any modifier the departed keyboard was holding, so
    /// an unplug-while-held does not leave the compositor with a stuck modifier —
    /// the disconnect counterpart of the shutdown `release_held_modifiers` guard.
    /// A modifier still held on a surviving keyboard is kept. The release emits
    /// the exact keycode held (left vs right), and a passthrough Super too; a
    /// swallowed Super was never emitted, so it is not tracked and not released.
    /// `held` is every key reported held across the surviving devices.
    pub fn resync_held_keys(&mut self, held: impl IntoIterator<Item = u16>) -> Vec<Effect> {
        let survivor_held: BTreeSet<u16> = held.into_iter().collect();
        // Re-derive the chord-matching modifier state from the survivors.
        let mut now = Mods::default();
        for &code in &survivor_held {
            if let Some(m) = modifier_of(KeyCode(code)) {
                now.set(m, true);
            }
        }
        self.mods = now;
        // Release every modifier keycode we hold on the compositor that no
        // surviving keyboard still has down — the departed keyboard's keys.
        let to_release: Vec<u16> = self
            .held_mod_codes
            .iter()
            .copied()
            .filter(|code| !survivor_held.contains(code))
            .collect();
        for code in &to_release {
            self.held_mod_codes.remove(code);
        }
        to_release
            .into_iter()
            .map(|code| Effect::Emit { code, value: 0 })
            .collect()
    }
}

/// If a remap target is copy or paste (Ctrl+C / Ctrl+V), return its
/// terminal-safe equivalent Ctrl+Shift+C / Ctrl+Shift+V (the universal Linux
/// terminal copy/paste). Returns `None` for any other remap, which the caller
/// then suppresses in a terminal. Works on the praxis `KeyCombo`, so the
/// copy/paste identity is the paradigm's `Key::Letter`, not a hardwired keycode.
fn terminal_copy_paste_target(to: &KeyCombo) -> Option<KeyCombo> {
    let is_copy_paste =
        matches!(to.key, Key::Letter('c') | Key::Letter('v')) && to.modifiers == [PxMod::Ctrl];
    is_copy_paste.then(|| {
        KeyCombo::new(to.key.clone())
            .with_mod(PxMod::Ctrl)
            .with_mod(PxMod::Shift)
    })
}

/// Convert a praxis `KeyCombo` to the evdev `Chord` the I/O shell emits. `None`
/// if the key has no evdev keycode (e.g. a mouse button).
pub(crate) fn keycombo_to_chord(combo: &KeyCombo) -> Option<Chord> {
    Some(Chord {
        mods: modifiers_to_mods(&combo.modifiers),
        code: key_to_keycode(&combo.key)?,
    })
}

/// Drain pending bytes from the Hyprland event stream and update the router's
/// active-window class from any `activewindow>>class,title` lines. Returns
/// `true` if the stream closed/errored (the caller drops it and reconnects).
/// The stream is non-blocking; `WouldBlock` just means we've drained it.
fn read_window_events(
    stream: &mut std::os::unix::net::UnixStream,
    buf: &mut String,
    router: &mut Router,
) -> EventRead {
    use std::io::Read;
    let mut chunk = [0u8; 4096];
    let mut read = EventRead::default();
    loop {
        match stream.read(&mut chunk) {
            Ok(0) => {
                // EOF — the compositor closed the stream.
                read.closed = true;
                return read;
            }
            Ok(n) => {
                buf.push_str(&String::from_utf8_lossy(&chunk[..n]));
                while let Some(nl) = buf.find('\n') {
                    let line: String = buf.drain(..=nl).collect();
                    if line.starts_with("activewindow>>") {
                        // Some(class) → that window; None (empty class / focus
                        // lost) → fail-safe to non-terminal.
                        router.set_active_class(super::hypr::parse_activewindow_event(&line));
                    } else if line.starts_with("configreloaded>>") {
                        read.config_reloaded = true;
                    }
                }
            }
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => return read,
            Err(_) => {
                // A real error: reconnect.
                read.closed = true;
                return read;
            }
        }
    }
}

/// What one read of the compositor's event stream saw.
#[derive(Debug, Default, PartialEq, Eq)]
struct EventRead {
    /// The stream ended or failed: drop it and reconnect.
    closed: bool,
    /// The compositor reloaded its config, which resets every value set at
    /// runtime, the mode's border colour among them. Hyprland posts this
    /// only for a reload, never for a `keyword` or `eval`, so repainting on
    /// it cannot feed back.
    config_reloaded: bool,
}

// ── I/O shell ────────────────────────────────────────────────────────────────

/// Path of the input engine's single-instance lock
/// (`$XDG_RUNTIME_DIR/vogix-input.lock`, falling back to `/tmp`).
fn single_instance_lock_path() -> std::path::PathBuf {
    let dir = std::env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    std::path::Path::new(&dir).join("vogix-input.lock")
}

/// Take a non-blocking exclusive advisory lock on `path` (creating it). Returns
/// the held [`std::fs::File`] (keep it alive — the lock releases when it drops),
/// or an error if another process already holds it.
fn lock_exclusive(path: &std::path::Path) -> crate::errors::Result<std::fs::File> {
    use crate::errors::VogixError;
    let file = std::fs::OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(false)
        .open(path)
        .map_err(|e| VogixError::Config(format!("open lock {}: {e}", path.display())))?;
    // LOCK_EX | LOCK_NB: take it, or fail immediately if another fd holds it.
    if let Err(errno) =
        rustix::fs::flock(&file, rustix::fs::FlockOperation::NonBlockingLockExclusive)
    {
        let err = std::io::Error::from(errno);
        return Err(VogixError::Config(format!(
            "another vogix-input already holds {} ({err}); refusing to grab the keyboard \
             (a second engine would collide and drop keystrokes)",
            path.display()
        )));
    }
    Ok(file)
}

/// Acquire the engine's single-instance lock (see [`run`]).
fn acquire_single_instance_lock() -> crate::errors::Result<std::fs::File> {
    lock_exclusive(&single_instance_lock_path())
}

/// Open the uinput emit device, grab the keyboard, and pump events through a
/// [`Router`] built from the loaded schema. Blocks until interrupted.
///
/// **Order matters.** uinput is opened BEFORE the keyboard grab so that an
/// uinput failure (e.g. EACCES because the user isn't in the `uinput` group
/// yet — a stale-session gotcha after a fresh nix rebuild) returns without
/// ever taking the keyboard. The previous order let the grab succeed first,
/// then failed on uinput, then exited; with `Restart=on-failure` that loop
/// briefly stole the keyboard every cycle, breaking login screens and TTY
/// input. Real keystrokes never reach the rest of the system during a grab,
/// so we'd rather refuse to start than half-start.
///
/// VM-tested only until proven on the host (it takes over the keyboard).
pub fn run(
    schema: Schema,
    session_socket: Option<&std::path::Path>,
    serve_users: &[String],
) -> crate::errors::Result<()> {
    use crate::errors::VogixError;
    use evdev::{AttributeSet, EventType, InputEvent};
    use std::os::fd::AsFd;

    // Single-instance guard FIRST, before any grab. Two engines grabbing the
    // same keyboards at once collide and drop keystrokes (observed when a
    // restart overlapped the previous instance). A second instance fails to
    // take this lock and exits cleanly WITHOUT racing the grab. The lock
    // releases when this process exits (fd close), so a clean restart hands off
    // as soon as the old instance is gone. `_instance_lock` must stay bound for
    // the whole run loop to keep the lock held.
    let _instance_lock = acquire_single_instance_lock()?;

    // vogix owns the keyboard regardless of whether a compositor is running.
    // It has two output paths and only ONE of them depends on a compositor:
    //   1. normal keys are re-emitted on the virtual uinput device — read by
    //      the TTY console AND by any Wayland compositor, so typing always
    //      works (this is what makes vogix the universal keybinding layer,
    //      independent of Hyprland);
    //   2. WM actions are sent as best-effort control messages to whatever
    //      compositor is up — if none is, they are simply dropped.
    // So we do NOT gate the grab on a compositor. Discovery is lazy and
    // self-healing (see `execute`): a compositor that appears later, or
    // restarts, is picked up on the next dispatch.
    let mut hypr = super::hypr::Hypr::discover();
    match &hypr {
        Some(h) => log::info!("compositor socket: {}", h.socket_path().display()),
        None => log::warn!(
            "no compositor control socket yet; WM actions are best-effort until one \
             appears (typing still works via re-emit)"
        ),
    }

    // Build the virtual uinput device FIRST. If this fails (most commonly
    // because we don't have rw on /dev/uinput), we exit before grabbing any
    // real keyboard — the user can keep typing into their login screen / TTY
    // while we figure out the permission problem.
    let mut keys = AttributeSet::<KeyCode>::new();
    for c in 1u16..=0x2ff {
        keys.insert(KeyCode(c));
    }
    let mut vdev = evdev::uinput::VirtualDevice::builder()
        .map_err(|e| VogixError::Config(format!("uinput: {e}")))?
        .name(VIRTUAL_NAME)
        .with_keys(&keys)
        .map_err(|e| VogixError::Config(format!("uinput keys: {e}")))?
        .build()
        .map_err(|e| VogixError::Config(format!("uinput build: {e}")))?;

    // Enumerate keyboard-like devices (have the 'A' key) — EXCLUDING our own
    // virtual device. Because uinput is built before this enumerate (so a uinput
    // failure never leaves a real keyboard grabbed), `vogix-input` is already
    // present and itself advertises KEY_A; grabbing it would make the engine
    // capture the very events it re-emits (a feedback loop that drops all
    // passthrough — caught by the VM test's "plain key re-emitted" assertion).
    //
    // Initial enumeration happens once here at startup; keyboards hot-plugged
    // afterwards are picked up by the inotify monitor below (see "Hotplug:"),
    // which grabs them without a service restart.
    // Pick which devices to grab. Two stages, lockout-safe:
    //   BROAD  — every non-self device advertising a normal key (the universe).
    //   NARROW — keep only real text keyboards, dropping the YubiKey/audio HID/etc.
    //            via `DeviceFilter`. The strict filter may only narrow a NON-empty
    //            set; if it would leave nothing (a misconfigured filter), keep the
    //            broad set instead — excluding the user's only keyboard is a total
    //            lockout (`selection`'s fail-safe).
    let filter = schema.device_filter();
    let broad: Vec<(std::path::PathBuf, evdev::Device)> = evdev::enumerate()
        .filter(|(_, d)| {
            d.name() != Some(VIRTUAL_NAME)
                && d.supported_keys()
                    .is_some_and(|k| k.contains(KeyCode::KEY_A))
        })
        .collect();
    let flags: Vec<bool> = broad
        .iter()
        .map(|(_, d)| filter.is_text_keyboard(d))
        .collect();
    let (keep_idx, widened) = super::devfilter::selection(&flags);
    if widened {
        log::warn!(
            "device filter matched no keyboards among {} candidate(s); grabbing all to \
             avoid lockout — check deviceFilter excludeVendors/excludeNameSubstrings",
            broad.len()
        );
    }
    // F1d: the system daemon serves only its users' seat; anyone else's session
    // (a greeter, another user) keeps the keyboard, and nothing passes through vogix.
    let served = served_uids(serve_users);
    let mut seat_watch = session_socket.and_then(|_| watch_seats());
    let mut seat_buf = [0_u8; 4096];
    let mut seat = current_policy(session_socket, &served);
    let keep: HashSet<usize> = if seat == Some(SeatPolicy::Release) {
        log::info!("released every keyboard: the seat's active user is not served");
        HashSet::new()
    } else {
        keep_idx.into_iter().collect()
    };
    // Stable slots: each grabbed keyboard keeps its index for the life of the
    // engine; a slot is `None`d on unplug and reused/extended on hotplug.
    let mut slots: Vec<Option<Grabbed>> = Vec::new();
    for (i, (node, mut d)) in broad.into_iter().enumerate() {
        // Device identity (name/vendor) is hardware metadata, not keystrokes —
        // logging it closes the "is this the right device?" diagnosis gap (the
        // exact confusion of the flaky-keyboard incident) without keylogging.
        let id = d.input_id();
        let (vendor, product) = (id.vendor(), id.product());
        let name = d.name().unwrap_or("?").to_string();
        if keep.contains(&i) {
            // Grab here (was a separate pass): we own the keyboard from now on.
            d.grab()
                .map_err(|e| VogixError::Config(format!("cannot grab keyboard {name:?}: {e}")))?;
            log::info!("grabbing keyboard {name:?} ({vendor:04x}:{product:04x})");
            let leds = locks::Leds::read(&d);
            slots.push(Some(Grabbed {
                dev: d,
                node,
                meta: health::DeviceMeta {
                    name,
                    vendor,
                    product,
                },
                counters: health::Counters::default(),
                leds,
            }));
        } else {
            log::info!(
                "not grabbing {name:?} ({vendor:04x}:{product:04x}) — not a text keyboard / excluded"
            );
        }
    }
    if slots.is_empty() && seat != Some(SeatPolicy::Release) {
        return Err(VogixError::Config("no keyboard devices found".into()));
    }

    let mut router = Router::new(&schema);

    // Resync modifier state: a Shift/Ctrl/Alt still physically held across an
    // engine (re)start would otherwise be lost (the router starts empty),
    // mismatching chords until the user re-presses it.
    for g in slots.iter().flatten() {
        if let Ok(state) = g.dev.get_key_state() {
            router.sync_held_keys(state.iter().map(|k| k.0));
        }
    }

    // Active-window tracking for the context-aware Super→Ctrl remap. The engine
    // grabs evdev, which is blind to the focused window, so the window class
    // (needed to know we're in a terminal) must come from the compositor:
    // subscribe to Hyprland's event socket and SEED the current class. Best
    // effort — with no compositor the remap fails safe (every window treated as
    // non-terminal → plain Ctrl+C, the prior behaviour).
    let mut win_events: Option<std::os::unix::net::UnixStream> = None;
    let mut win_buf = String::new();
    if let Some(h) = hypr.as_ref() {
        router.set_active_class(h.query_active_class());
        win_events = h.connect_events().ok();
    }

    // Paint the current mode's border once at startup, so the mode-visibility cue
    // is correct from the start — a prior session/crash may have left the border
    // at a non-app colour across this engine restart. Publish the mode file for
    // the same reason: the bar's Mode widget reads it, and a stale value from a
    // crashed session would otherwise stand until the first mode change.
    // arm_semantic seeds the theme palette the border slots resolve through
    // (and re-reads it after a theme switch, mtime-guarded, off the key path).
    router.arm_semantic();
    let mut undelivered = Undelivered::default();
    let mut requests = CompositorRequests::default();
    let mut launched = LaunchedApps::default();
    // vogix-auth's lock, pushed (LD2pp): read once now, then on each change.
    let lock_dir = std::env::var_os("XDG_RUNTIME_DIR")
        .map(|run| std::path::PathBuf::from(run).join(super::lock_push::AUTH_DIR));
    let mut lock_push = lock_dir
        .clone()
        .and_then(super::lock_push::LockPushWatch::new);
    if lock_dir
        .is_some_and(|dir| super::lock_push::read_push(&dir) == super::lock_push::LockPush::Locked)
    {
        requests.lock_pushed();
    }
    // The session socket, when the daemon serves one (F1b): bound before the
    // loop, so a bind failure stops the start instead of running unreachable.
    let mut session = session_socket
        .map(super::session_socket::SessionSocket::bind)
        .transpose()
        .map_err(|error| VogixError::Config(format!("cannot bind the session socket: {error}")))?;
    execute(
        &mut vdev,
        &mut hypr,
        &mut requests,
        &mut undelivered,
        session.as_mut(),
        router.paint_current_mode(),
    );
    publish_mode(&router.mode());

    // Lock state for the desktop shell: seeded from the grabbed keyboards'
    // LEDs, republished when an EV_LED event, a hotplug or an unplug changes
    // it. Dropping the publisher — on every return from this function —
    // removes the document.
    let mut lock_state = locks::Publisher::spawn(locks::document_path());
    lock_state.publish(locks::fold(slots.iter().flatten().map(|g| &g.leds)));

    let start = Instant::now();
    let ms = move |start: &Instant| start.elapsed().as_millis() as u64;

    log::info!(
        "vogix input running: grabbed {} keyboard(s), mode = {}",
        slots.iter().flatten().count(),
        router.mode()
    );

    // Observability: per-device flow counters live IN each `Grabbed` slot (so
    // they can never desync from the device set under hotplug); stuck-key
    // tracking + the health snapshot for `vogix input doctor`. Counts + device
    // identity only — never key identity (see [`super::health`]).
    let pid = std::process::id();
    let mut held = health::HeldKeys::default();
    let mut last_snapshot_ms: u64 = 0;
    health::write_snapshot(&build_snapshot(&slots, &held, &router.mode(), 0, pid));

    // Hotplug: watch /dev/input so a keyboard reconnected AFTER startup is grabbed
    // without a service restart (the old once-at-enumerate limitation). inotify is
    // pure-Rust (no libudev); best-effort — a failure just disables hotplug.
    let mut inotify_buf = [0u8; 4096];
    let mut inotify = inotify::Inotify::init().ok();
    if let Some(ino) = inotify.as_mut() {
        if ino
            .watches()
            .add(
                "/dev/input",
                inotify::WatchMask::CREATE | inotify::WatchMask::ATTRIB,
            )
            .is_err()
        {
            log::warn!("vogix input: inotify watch on /dev/input failed — hotplug disabled");
            inotify = None;
        }
    } else {
        log::warn!(
            "vogix input: inotify init failed — hotplug disabled (reconnect needs a restart)"
        );
    }

    // Clean-shutdown self-pipe. On SIGTERM/SIGINT (`systemctl --user stop` or a
    // restart) we must release any modifier we re-emitted, or the compositor is
    // left with a stuck Ctrl/Shift/Alt that corrupts every later keystroke (a
    // lockout-class bug). ctrlc runs its handler on a dedicated thread; it writes
    // one byte to this pipe so the poll loop below wakes and shuts down cleanly.
    // Best-effort: if the pipe or handler can't be installed we skip graceful
    // release rather than fail to start.
    let shutdown_r = match rustix::pipe::pipe() {
        Ok((reader, writer)) => {
            let _ = ctrlc::set_handler(move || {
                let _ = rustix::io::write(&writer, &[1u8]);
            });
            Some(reader)
        }
        Err(_) => None,
    };

    loop {
        // Writes that ended at once (a full queue, no socket) before this poll.
        let answered = apply_outcomes(&mut requests, &mut launched, &mut hypr, &mut undelivered);
        leave_mode_at_lock(
            answered,
            &mut router,
            &mut vdev,
            &mut hypr,
            &mut requests,
            &mut undelivered,
            session.as_mut(),
        );
        // Rebuild the poll set each iteration from the LIVE device slots plus the
        // fixed trailing aux fds. The device count changes under hotplug, so the
        // aux indices can't be constants — derive them from the live count, and
        // map each device poll entry back to its STABLE slot via `fd_slot`. This
        // also eliminates the old fixed-index / `fd=-1`-tombstone bug class.
        let mut pollfds: Vec<rustix::event::PollFd<'_>> = Vec::with_capacity(slots.len() + 3);
        let mut fd_slot: Vec<usize> = Vec::new();
        for (i, slot) in slots.iter().enumerate() {
            if let Some(g) = slot {
                pollfds.push(rustix::event::PollFd::new(
                    &g.dev,
                    rustix::event::PollFlags::IN,
                ));
                fd_slot.push(i);
            }
        }
        let aux_base = pollfds.len();
        // An absent aux fd gets no entry, and its index is None.
        let inotify_idx = watch(&mut pollfds, inotify.as_ref().map(|ino| ino.as_fd()));
        let shutdown_idx = watch(
            &mut pollfds,
            shutdown_r.as_ref().map(|reader| reader.as_fd()),
        );
        let event_idx = watch(
            &mut pollfds,
            win_events.as_ref().map(|stream| stream.as_fd()),
        );
        let seat_idx = watch(&mut pollfds, seat_watch.as_ref().map(|ino| ino.as_fd()));
        let lock_push_idx = watch(
            &mut pollfds,
            lock_push.as_ref().map(super::lock_push::LockPushWatch::fd),
        );
        // The session socket's listener, then its connections (F1b).
        let session_base = pollfds.len();
        if let Some(socket) = session.as_ref() {
            for fd in socket.fds() {
                pollfds.push(rustix::event::PollFd::from_borrowed_fd(
                    fd,
                    rustix::event::PollFlags::IN,
                ));
            }
        }

        // The in-flight compositor write, polled with the devices so a slow
        // compositor never holds a key (LD2, research/LD1.md fix 3).
        if let Some((fd, flags)) = requests.interest() {
            pollfds.push(rustix::event::PollFd::from_borrowed_fd(fd, flags));
        }
        // Each launched app's pidfd: its exit wakes the loop to reap it.
        for fd in launched.fds() {
            pollfds.push(rustix::event::PollFd::from_borrowed_fd(
                fd,
                rustix::event::PollFlags::IN,
            ));
        }

        // Wake at the EARLIEST of: the caps tap-hold deadline, the sticky-idle
        // auto-revert deadline, a 2s retry while the active-window stream is
        // down, and the retry of an owed keyword write. -1 = block indefinitely
        // when nothing is pending.
        let now_ms = ms(&start);
        let mut timeout: i32 = -1;
        for dl in [router.deadline(), router.idle_deadline()]
            .into_iter()
            .flatten()
        {
            let t = dl.saturating_sub(now_ms) as i32;
            timeout = if timeout < 0 { t } else { timeout.min(t) };
        }
        if win_events.is_none() {
            timeout = if timeout < 0 { 2000 } else { timeout.min(2000) };
        }
        if let Some(t) = undelivered.wait_ms(Instant::now()) {
            timeout = if timeout < 0 { t } else { timeout.min(t) };
        }
        // The in-flight compositor write's deadline (LD2, research/LD1.md fix 3).
        if let Some(t) = requests.wait_ms(Instant::now()) {
            timeout = if timeout < 0 { t } else { timeout.min(t) };
        }
        const MILLISECONDS_PER_SECOND: i32 = 1000;
        const NANOSECONDS_PER_MILLISECOND: i64 = 1_000_000;
        let wait = (timeout >= 0).then(|| rustix::event::Timespec {
            tv_sec: i64::from(timeout / MILLISECONDS_PER_SECOND),
            tv_nsec: i64::from(timeout % MILLISECONDS_PER_SECOND) * NANOSECONDS_PER_MILLISECOND,
        });
        let n = match rustix::event::poll(&mut pollfds, wait.as_ref()) {
            Ok(n) => n,
            Err(rustix::io::Errno::INTR) => continue,
            Err(errno) => {
                return Err(VogixError::Config(format!(
                    "poll: {}",
                    std::io::Error::from(errno)
                )));
            }
        };
        // Readiness is copied out so the loop below may change the slots and
        // streams the poll set borrowed.
        let ready: Vec<rustix::event::PollFlags> =
            pollfds.iter().map(rustix::event::PollFd::revents).collect();
        drop(pollfds);
        launched.reap();
        if lock_push_idx.is_some_and(|index| ready[index].contains(rustix::event::PollFlags::IN))
            && lock_push
                .as_mut()
                .is_some_and(|watch| watch.on_ready() == super::lock_push::LockPush::Locked)
        {
            requests.lock_pushed();
        }
        requests.advance(Instant::now());
        let answered = apply_outcomes(&mut requests, &mut launched, &mut hypr, &mut undelivered);
        leave_mode_at_lock(
            answered,
            &mut router,
            &mut vdev,
            &mut hypr,
            &mut requests,
            &mut undelivered,
            session.as_mut(),
        );
        if let Some(socket) = session.as_mut() {
            let signal = socket.on_ready(ready.get(session_base..).unwrap_or_default());
            if signal == super::session_socket::Signal::ReturnToRoot {
                let fx = router.exit_to_root();
                relay_effects(&mut vdev, socket, fx);
            }
        }
        // The seat changed hands (F1d): cut the relay (D4), then grab or release.
        if seat_idx.is_some_and(|index| ready[index].contains(rustix::event::PollFlags::IN)) {
            if let Some(watch) = seat_watch.as_mut() {
                drop(watch.read_events(&mut seat_buf));
            }
            let next = current_policy(session_socket, &served);
            if next != seat {
                if let Some(socket) = session.as_mut() {
                    socket.drop_relays();
                }
                drop(router.exit_to_root());
                match next {
                    Some(SeatPolicy::Release) => {
                        let _ = execute(
                            &mut vdev,
                            &mut hypr,
                            &mut requests,
                            &mut undelivered,
                            None,
                            router.release_held_modifiers(),
                        );
                        slots.iter_mut().for_each(|slot| *slot = None);
                        log::info!("released every keyboard: the seat's active user is not served");
                    }
                    Some(SeatPolicy::Serve(user)) => {
                        if seat == Some(SeatPolicy::Release) {
                            regrab(&mut slots, &filter);
                        }
                        log::info!(
                            "serving {user:?}: grabbed {} keyboard(s)",
                            slots.iter().flatten().count()
                        );
                    }
                    None => {}
                }
                seat = next;
            }
        }
        // Owed keyword writes go out again once due, whatever woke the loop,
        // so steady typing cannot starve them.
        if undelivered.due(Instant::now()) {
            let owed = undelivered.take();
            execute(
                &mut vdev,
                &mut hypr,
                &mut requests,
                &mut undelivered,
                session.as_mut(),
                owed,
            );
        }
        if n == 0 {
            // Lazily (re)connect the active-window stream when the compositor
            // appeared or restarted, re-seeding the class. After a compositor
            // RESTART the cached `hypr` still points at the DEAD instance (it is
            // not None), so we must re-discover whenever the stream is down — not
            // only when hypr is None — or connect_events would hit ECONNREFUSED on
            // the dead .socket2.sock forever and terminal detection would freeze.
            if win_events.is_none() {
                if hypr.is_none() {
                    hypr = super::hypr::Hypr::discover();
                }
                let connected = hypr
                    .as_ref()
                    .and_then(|h| h.connect_events().ok().map(|s| (h.query_active_class(), s)));
                match connected {
                    Some((class, s)) => {
                        router.set_active_class(class);
                        win_events = Some(s);
                        log::debug!("vogix input: active-window stream (re)connected");
                        // A compositor that appeared or restarted starts from
                        // its config's border, not the mode's.
                        execute(
                            &mut vdev,
                            &mut hypr,
                            &mut requests,
                            &mut undelivered,
                            session.as_mut(),
                            router.paint_current_mode(),
                        );
                    }
                    // Connect failed: drop the (possibly stale) handle so the next
                    // pass re-discovers the live instance after a compositor restart.
                    None => hypr = None,
                }
            }
            let now = ms(&start);
            let fx = router.on_timeout(now);
            let lock = execute(
                &mut vdev,
                &mut hypr,
                &mut requests,
                &mut undelivered,
                session.as_mut(),
                fx,
            );
            leave_mode_at_lock(
                lock,
                &mut router,
                &mut vdev,
                &mut hypr,
                &mut requests,
                &mut undelivered,
                session.as_mut(),
            );
            execute(
                &mut vdev,
                &mut hypr,
                &mut requests,
                &mut undelivered,
                session.as_mut(),
                router.on_idle(now),
            );
            health::write_snapshot(&build_snapshot(&slots, &held, &router.mode(), now, pid));
            last_snapshot_ms = now;
            continue;
        }
        // Shutdown signalled → release any modifier we hold, then exit cleanly.
        if shutdown_idx.is_some_and(|index| ready[index].contains(rustix::event::PollFlags::IN)) {
            log::info!("vogix input: shutdown signal received — releasing held modifiers");
            execute(
                &mut vdev,
                &mut hypr,
                &mut requests,
                &mut undelivered,
                session.as_mut(),
                router.release_held_modifiers(),
            );
            // With the engine gone there is no mode: publish the root so the
            // bar's Mode widget doesn't show a mode nothing will ever exit.
            publish_mode(&router.root_mode());
            // Nor any tracked lock state: retract the document.
            drop(lock_state);
            // Let the kernel deliver the key-up events before the uinput fd closes
            // on return (device teardown isn't ordered after the compositor reads
            // them) — otherwise a modifier could be left stuck across the restart.
            std::thread::sleep(std::time::Duration::from_millis(20));
            return Ok(());
        }
        // Hyprland's event stream: active-window class updates (the
        // terminal-aware Super→Ctrl remap), and config reloads, which reset
        // the mode's border, so it is painted again. On close/error → drop +
        // reconnect.
        if event_idx.is_some_and(|index| {
            ready[index].intersects(
                rustix::event::PollFlags::IN
                    | rustix::event::PollFlags::HUP
                    | rustix::event::PollFlags::ERR,
            )
        }) && let Some(stream) = win_events.as_mut()
        {
            let read = read_window_events(stream, &mut win_buf, &mut router);
            if read.config_reloaded {
                execute(
                    &mut vdev,
                    &mut hypr,
                    &mut requests,
                    &mut undelivered,
                    session.as_mut(),
                    router.paint_current_mode(),
                );
            }
            if read.closed {
                win_events = None;
            }
        }
        // Device fds: map each ready poll entry back to its STABLE slot. Done
        // BEFORE the hotplug pass below so an unplugged slot is cleared first —
        // otherwise the path-keyed dedup in handle_hotplug would skip a
        // replacement keyboard that reused the same /dev/input/eventN within one
        // poll wakeup (unplug + replug both pending on a single wakeup).
        for j in 0..aux_base {
            let slot = fd_slot[j];
            let revents = ready[j];
            // An unplugged grabbed keyboard raises POLLHUP/POLLERR (never POLLIN);
            // left in, poll() would report it ready forever and spin at 100% CPU.
            // POLLHUP is the AUTHORITATIVE drop signal: None the slot — the
            // `Grabbed`'s `Device` ungrabs on Drop — so the same-wakeup hotplug
            // below (and any later one) can re-grab the node.
            if revents.intersects(
                rustix::event::PollFlags::HUP
                    | rustix::event::PollFlags::ERR
                    | rustix::event::PollFlags::NVAL,
            ) {
                if let Some(g) = slots[slot].take() {
                    log::info!(
                        "vogix input: keyboard {:?} disconnected — released",
                        g.meta.name
                    );
                    // Re-derive held modifiers from the keyboards that remain and
                    // release any the unplugged device was holding, so a modifier
                    // held at unplug is not left stuck down in the compositor — the
                    // lockout-class bug release_held_modifiers guards on shutdown,
                    // here on the disconnect path, the mirror of the reconnect sync
                    // below.
                    let mut survivor_held: BTreeSet<u16> = BTreeSet::new();
                    for s in slots.iter().flatten() {
                        match s.dev.get_key_state() {
                            Ok(state) => survivor_held.extend(state.iter().map(|k| k.0)),
                            // If a survivor's state can't be read, it contributes
                            // nothing — resync then errs toward releasing (a brief
                            // re-press) over a stuck modifier. Surface it, never
                            // silently.
                            Err(e) => log::warn!(
                                "vogix input: get_key_state failed for {:?} during disconnect resync: {e}",
                                s.meta.name
                            ),
                        }
                    }
                    // Reconcile the stuck-key health tracker to the survivors too,
                    // so the departed device's still-down keys aren't reported
                    // stuck forever by `vogix input doctor`.
                    held.retain_held(&survivor_held, ms(&start));
                    execute(
                        &mut vdev,
                        &mut hypr,
                        &mut requests,
                        &mut undelivered,
                        session.as_mut(),
                        router.resync_held_keys(survivor_held),
                    );
                }
                continue;
            }
            if !revents.contains(rustix::event::PollFlags::IN) {
                continue;
            }
            let Some(g) = slots[slot].as_mut() else {
                continue;
            };
            // Keys go to the router; LED events are the compositor lighting
            // this keyboard's lock state.
            let mut events: Vec<(u16, i32)> = Vec::new();
            match g.dev.fetch_events() {
                Ok(it) => {
                    for e in it {
                        match e.event_type() {
                            EventType::KEY => events.push((e.code(), e.value())),
                            EventType::LED => g.leds.apply(e.code(), e.value()),
                            _ => {}
                        }
                    }
                }
                Err(_) => continue,
            }
            for (code, value) in events {
                let now = ms(&start);
                // CapsLock is the mode trigger — consumed by the tap/hold detector
                // and intentionally HELD for a momentary mode — so exclude it from
                // stuck-key detection (a held mode is not a stuck key).
                if !is_capslock(KeyCode(code)) {
                    held.on_event(code, value, now);
                }
                let fx = router.on_key(code, value, now);
                g.counters.record(&fx, now);
                let lock = execute(
                    &mut vdev,
                    &mut hypr,
                    &mut requests,
                    &mut undelivered,
                    session.as_mut(),
                    fx,
                );
                leave_mode_at_lock(
                    lock,
                    &mut router,
                    &mut vdev,
                    &mut hypr,
                    &mut requests,
                    &mut undelivered,
                    session.as_mut(),
                );
            }
        }
        // Hotplug: a new /dev/input node appeared → grab it if it's a text
        // keyboard (reusing the startup predicate), so a reconnected keyboard
        // works without a service restart. Runs AFTER the drop pass above so a
        // reused devnode isn't masked by a just-disconnected (stale) slot.
        if inotify_idx.is_some_and(|index| ready[index].contains(rustix::event::PollFlags::IN))
            && let Some(ino) = inotify.as_mut()
        {
            if seat == Some(SeatPolicy::Release) {
                // Nothing is grabbed for an unserved user; the events are drained.
                drop(ino.read_events(&mut inotify_buf));
            } else {
                handle_hotplug(ino, &mut inotify_buf, &filter, &mut slots, &mut router);
            }
        }
        // A LED event, a grab or an unplug may have changed the merged lock
        // state; `publish` queues only a change, and never blocks.
        lock_state.publish(locks::fold(slots.iter().flatten().map(|g| &g.leds)));
        // Refresh the health snapshot on a coarse wall-clock interval even under
        // steady typing (the idle branch never fires while keys flow), so `doctor`
        // always sees a fresh per-device view — including the "went silent" tell.
        let now = ms(&start);
        if now.saturating_sub(last_snapshot_ms) >= 1000 {
            last_snapshot_ms = now;
            health::write_snapshot(&build_snapshot(&slots, &held, &router.mode(), now, pid));
        }
        let _ = InputEvent::new; // keep import meaningful across cfgs
    }
}

/// Open + grab a hotplugged `/dev/input` node as a keyboard slot, or `None` if
/// it isn't a real text keyboard (the same `is_text_keyboard` predicate as
/// startup) or can't be opened/grabbed. NOTE: unlike startup, this path has no
/// zero-device fail-safe widening — but it doesn't need one: a reject only leaves
/// THAT node ungrabbed (its keys reach the compositor unremapped — degraded,
/// never a lockout), and the relaxed capability floor (Enter + a modifier +
/// KEY_A) is met by every real keyboard, so a real keyboard is never rejected
/// here. Best-effort; a transient open/grab failure is retried on the device's
/// next inotify event (CREATE then ATTRIB).
fn try_grab_keyboard(
    node: &std::path::Path,
    filter: &super::devfilter::DeviceFilter,
) -> Option<Grabbed> {
    let mut dev = evdev::Device::open(node).ok()?;
    if dev.name() == Some(VIRTUAL_NAME) || !filter.is_text_keyboard(&dev) {
        return None;
    }
    let id = dev.input_id();
    let (vendor, product) = (id.vendor(), id.product());
    let name = dev.name().unwrap_or("?").to_string();
    if let Err(e) = dev.grab() {
        log::warn!("vogix input: cannot grab hotplugged {name:?}: {e}");
        return None;
    }
    log::info!("vogix input: grabbed hotplugged keyboard {name:?} ({vendor:04x}:{product:04x})");
    let leds = locks::Leds::read(&dev);
    Some(Grabbed {
        dev,
        node: node.to_path_buf(),
        meta: health::DeviceMeta {
            name,
            vendor,
            product,
        },
        counters: health::Counters::default(),
        leds,
    })
}

/// The users the daemon serves, by name in `/etc/passwd` (F1d).
fn served_uids(names: &[String]) -> Vec<UserId> {
    let passwd = std::fs::read_to_string("/etc/passwd").unwrap_or_default();
    let names: Vec<&str> = names.iter().map(String::as_str).collect();
    super::session::uids_of(&passwd, &names)
}

/// Watches logind's seat files, as sd-login does (F1d).
fn watch_seats() -> Option<inotify::Inotify> {
    let watch = inotify::Inotify::init().ok()?;
    let mask =
        inotify::WatchMask::MOVED_TO | inotify::WatchMask::DELETE | inotify::WatchMask::CLOSE_WRITE;
    match watch.watches().add(SEATS_DIR, mask) {
        Ok(_) => Some(watch),
        Err(error) => {
            log::warn!("cannot watch {SEATS_DIR}: {error}; the seat is taken as unserved");
            None
        }
    }
}

/// The seat's policy; `None` for the user unit, which always serves its user.
fn current_policy(
    session_socket: Option<&std::path::Path>,
    served: &[UserId],
) -> Option<SeatPolicy> {
    session_socket.map(|_| {
        let seat = std::fs::read_to_string(SEAT0).ok();
        super::session::seat_policy(seat.as_deref(), served)
    })
}

/// Grabs every text keyboard under /dev/input, as at start (F1d).
fn regrab(slots: &mut Vec<Option<Grabbed>>, filter: &super::devfilter::DeviceFilter) {
    let Ok(entries) = std::fs::read_dir("/dev/input") else {
        return;
    };
    for entry in entries.flatten() {
        let node = entry.path();
        let is_event = node
            .file_name()
            .is_some_and(|name| name.to_string_lossy().starts_with("event"));
        if is_event && let Some(grabbed) = try_grab_keyboard(&node, filter) {
            slots.push(Some(grabbed));
        }
    }
}

/// Drain inotify events and grab any newly-appeared text keyboard. Dedups by
/// devnode (inotify fires CREATE then ATTRIB for one node) and reuses a freed
/// (`None`) slot before pushing, so repeated unplug/replug keeps `slots` bounded.
fn handle_hotplug(
    inotify: &mut inotify::Inotify,
    buf: &mut [u8],
    filter: &super::devfilter::DeviceFilter,
    slots: &mut Vec<Option<Grabbed>>,
    router: &mut Router,
) {
    let Ok(events) = inotify.read_events(buf) else {
        return;
    };
    for event in events {
        let Some(name) = event.name else {
            continue;
        };
        // Only /dev/input/event* nodes are evdev devices.
        if !name.to_string_lossy().starts_with("event") {
            continue;
        }
        let node = std::path::Path::new("/dev/input").join(name);
        if slots.iter().flatten().any(|g| g.node == node) {
            continue; // already grabbed
        }
        if let Some(g) = try_grab_keyboard(&node, filter) {
            // A modifier held across the reconnect would otherwise be lost.
            if let Ok(state) = g.dev.get_key_state() {
                router.sync_held_keys(state.iter().map(|k| k.0));
            }
            match slots.iter_mut().find(|s| s.is_none()) {
                Some(free) => *free = Some(g),
                None => slots.push(Some(g)),
            }
        }
    }
}

/// Assemble a health snapshot from the live slots' counters + device identity.
/// Carries NO key identity — `silent_ms` (time since a device's last event) is
/// the "this device went quiet" tell that localises a flaky keyboard to hardware.
fn build_snapshot(
    slots: &[Option<Grabbed>],
    held: &health::HeldKeys,
    mode: &str,
    now_ms: u64,
    pid: u32,
) -> health::HealthSnapshot {
    let devices = slots
        .iter()
        .flatten()
        .map(|g| {
            let silent_ms = if g.counters.last_event_ms == 0 {
                now_ms
            } else {
                now_ms.saturating_sub(g.counters.last_event_ms)
            };
            health::DeviceHealth {
                name: g.meta.name.clone(),
                vendor: g.meta.vendor,
                product: g.meta.product,
                counters: g.counters.clone(),
                silent_ms,
            }
        })
        .collect();
    let (stuck_count, stuck_oldest_ms) = held.stuck(now_ms, health::STUCK_MS);
    health::HealthSnapshot {
        pid,
        uptime_ms: now_ms,
        mode: mode.to_string(),
        devices,
        stuck_count,
        stuck_oldest_ms,
    }
}

/// Keyword writes the compositor has not taken: the latest value per key. A
/// border colour is state, not an event. A write can be lost because the
/// compositor has not answered yet (a session still starting) or is
/// restarting. It is sent again every [`Self::RETRY`] until it lands,
/// unless a newer write for the same key lands first.
#[derive(Debug, Default)]
struct Undelivered {
    keywords: BTreeMap<String, String>,
    /// When the last write attempt failed; `None` while nothing is owed.
    failed_at: Option<Instant>,
}

impl Undelivered {
    const RETRY: Duration = Duration::from_secs(2);

    fn failed(&mut self, key: String, value: String, now: Instant) {
        self.keywords.insert(key, value);
        self.failed_at = Some(now);
    }

    /// A write for `key` landed, so any older value owed for it is stale.
    fn delivered(&mut self, key: &str) {
        self.keywords.remove(key);
        if self.keywords.is_empty() {
            self.failed_at = None;
        }
    }

    fn due(&self, now: Instant) -> bool {
        self.failed_at
            .is_some_and(|at| now.saturating_duration_since(at) >= Self::RETRY)
    }

    /// Milliseconds until the next retry, for the poll timeout.
    fn wait_ms(&self, now: Instant) -> Option<i32> {
        self.failed_at.map(|at| {
            Self::RETRY
                .saturating_sub(now.saturating_duration_since(at))
                .as_millis() as i32
        })
    }

    /// Everything owed, as effects to execute again; a write that fails
    /// again is owed again.
    fn take(&mut self) -> Vec<Effect> {
        self.failed_at = None;
        std::mem::take(&mut self.keywords)
            .into_iter()
            .map(|(key, value)| Effect::Keyword { key, value })
            .collect()
    }
}

/// Where `Effect::Emit` writes key events: the uinput device in the daemon,
/// a device that fails on purpose in tests.
trait KeyEmitter {
    fn emit_keys(&mut self, events: &[evdev::InputEvent]) -> std::io::Result<()>;
}

impl KeyEmitter for evdev::uinput::VirtualDevice {
    fn emit_keys(&mut self, events: &[evdev::InputEvent]) -> std::io::Result<()> {
        self.emit(events)
    }
}

/// Emits one key event. A wedged virtual device would otherwise silently eat
/// all typing, so the failure is surfaced instead of dropped. The key itself
/// is never logged: typing into a wedged device would put a password into
/// the journal one key at a time.
fn emit_key(device: &mut impl KeyEmitter, code: u16, value: i32) {
    use evdev::{EventType, InputEvent};
    if let Err(e) = device.emit_keys(&[InputEvent::new(EventType::KEY.0, code, value)]) {
        log::warn!("uinput emit failed: {e}");
    }
}

/// Adds `fd` to the poll set for reading, and returns its index; an absent fd
/// gets no entry.
fn watch<'fd>(
    pollfds: &mut Vec<rustix::event::PollFd<'fd>>,
    fd: Option<std::os::fd::BorrowedFd<'fd>>,
) -> Option<usize> {
    fd.map(|fd| {
        pollfds.push(rustix::event::PollFd::from_borrowed_fd(
            fd,
            rustix::event::PollFlags::IN,
        ));
        pollfds.len() - 1
    })
}

fn execute(
    vdev: &mut impl KeyEmitter,
    hypr: &mut Option<super::hypr::Hypr>,
    requests: &mut CompositorRequests,
    undelivered: &mut Undelivered,
    session: Option<&mut super::session_socket::SessionSocket>,
    fx: Vec<Effect>,
) -> Option<SessionLock> {
    // The system daemon has no compositor: its relay writes to Hyprland (F1c).
    if let Some(socket) = session {
        relay_effects(vdev, socket, fx);
        return None;
    }
    // Asked once per batch, before its first Hyprland write or mode change (F3a):
    // human-rate, never per plain key.
    requests.begin_batch();
    let lock = None;
    let mut lock_question = LockQuestion::NotAsked;
    for e in fx {
        match e {
            Effect::Emit { code, value } => emit_key(vdev, code, value),
            Effect::Dispatch(action) => {
                lock_question.ask(hypr, requests);
                // An app is launched here into app.slice, not by the compositor,
                // so it never inherits the session's CPU weight (LD2y).
                if let Some(command) = launched_command(&action) {
                    requests.submit_launch(command.to_owned(), Request::Dispatch(action));
                    continue;
                }
                // Best-effort + self-healing: if we have no socket yet (no
                // compositor when we started, or it restarted) try to find one
                // now. A dispatch error means the socket went stale, so drop it
                // and re-discover on the next action. Either way a missing
                // compositor never blocks the engine — the WM action is just
                // dropped while typing (re-emit) keeps working.
                if hypr.is_none() {
                    *hypr = super::hypr::Hypr::discover();
                }
                match hypr.as_ref() {
                    Some(h) => match h.dispatch_command(&action) {
                        Ok(command) => {
                            requests.submit(
                                h.socket_path().clone(),
                                command,
                                Request::Dispatch(action),
                            );
                        }
                        Err(e) => {
                            log::warn!(
                                "dispatch '{action}' failed: {e}; will re-discover compositor"
                            );
                            *hypr = None;
                        }
                    },
                    None => log::warn!("dispatch '{action}' dropped: no compositor socket"),
                }
            }
            Effect::Keyword { key, value } => {
                lock_question.ask(hypr, requests);
                // Mode-visibility surface (border colour). The same self-healing
                // path as Dispatch, and it never blocks the engine; a write that
                // does not land is owed, and `Undelivered` sends it again.
                if hypr.is_none() {
                    *hypr = super::hypr::Hypr::discover();
                }
                match hypr.as_ref() {
                    Some(h) => match h.keyword_command(&key, &value) {
                        Ok(command) => {
                            let socket = h.socket_path().clone();
                            requests.submit(socket, command, Request::Keyword { key, value });
                        }
                        Err(e) => {
                            log::warn!(
                                "keyword '{key} {value}' failed: {e}; will re-discover and retry"
                            );
                            *hypr = None;
                            undelivered.failed(key, value, Instant::now());
                        }
                    },
                    None => {
                        log::warn!("keyword '{key} {value}' owed: no compositor socket yet");
                        undelivered.failed(key, value, Instant::now());
                    }
                }
            }
            Effect::ModeChanged(mode) => {
                // A mode change is asked about too, so a mode with no border
                // write still returns to the root at the lock.
                lock_question.ask(hypr, requests);
                // The desktop shell's MODE cell reads the published mode.
                publish_mode(&mode);
                log::info!("mode → {mode}");
            }
        }
    }
    lock
}

/// The system daemon's effects (F1c): keys are emitted here; dispatches and mode
/// changes go to the session's relay, which gates them on the lock.
fn relay_effects(
    vdev: &mut impl KeyEmitter,
    socket: &mut super::session_socket::SessionSocket,
    fx: Vec<Effect>,
) {
    for effect in fx {
        match effect {
            Effect::Emit { code, value } => emit_key(vdev, code, value),
            Effect::Dispatch(action) => socket.send(&super::session::Event::Dispatch(action)),
            Effect::ModeChanged(mode) => socket.send(&super::session::Event::Mode(mode)),
            // Borders follow the user's theme, which the daemon cannot read.
            Effect::Keyword { .. } => {}
        }
    }
}

/// The batch's answer to `locked`, asked on first need (F3a).
/// Act on the compositor writes that ended: a rejected one drops the handle
/// so the next write re-discovers the compositor, and a keyword is owed again.
fn apply_outcomes(
    requests: &mut CompositorRequests,
    launched: &mut LaunchedApps,
    hypr: &mut Option<super::hypr::Hypr>,
    undelivered: &mut Undelivered,
) -> Option<SessionLock> {
    let mut answered = None;
    for outcome in requests.take_outcomes() {
        match outcome {
            Outcome::Answered(lock) => answered = Some(lock),
            Outcome::Launched(request, child) => {
                log::debug!("launched into app.slice: {request:?}");
                launched.add(child);
            }
            Outcome::Withheld(Request::Dispatch(action)) => {
                log::info!("dispatch '{action}' dropped: locked")
            }
            Outcome::Withheld(Request::Keyword { key, value }) => {
                log::info!("keyword '{key}' owed: locked");
                undelivered.failed(key, value, Instant::now());
            }
            Outcome::Withheld(Request::LockQuestion)
            | Outcome::Delivered(Request::LockQuestion) => {}
            Outcome::Failed(Request::LockQuestion, e) => {
                log::warn!("`locked` query failed: {e}; will re-discover the compositor");
                *hypr = None;
            }
            Outcome::Delivered(Request::Dispatch(action)) => log::debug!("dispatch ok: '{action}'"),
            Outcome::Delivered(Request::Keyword { key, value }) => {
                log::debug!("keyword ok: '{key} {value}'");
                undelivered.delivered(&key);
            }
            Outcome::Failed(Request::Dispatch(action), e) => {
                log::warn!("dispatch '{action}' failed: {e}; will re-discover compositor");
                *hypr = None;
            }
            Outcome::Failed(Request::Keyword { key, value }, e) => {
                log::warn!("keyword '{key} {value}' failed: {e}; will re-discover and retry");
                *hypr = None;
                undelivered.failed(key, value, Instant::now());
            }
        }
    }
    answered
}

/// The command an `exec` action runs, which vogix launches itself (LD2y).
fn launched_command(action: &str) -> Option<&str> {
    let (dispatcher, command) = action.split_once(',')?;
    let command = command.trim();
    (dispatcher.trim() == EXEC_DISPATCHER && !command.is_empty()).then_some(command)
}

/// The Hyprland dispatcher that starts a program.
const EXEC_DISPATCHER: &str = "exec";

/// Whether this batch has asked the lock question yet.
#[derive(Clone, Copy, PartialEq, Eq)]
enum LockQuestion {
    NotAsked,
    Asked,
}

impl LockQuestion {
    /// Ask once per batch, ahead of its first compositor write or mode change
    /// (F3a); the writes queue behind the answer, and keys never wait on it.
    fn ask(&mut self, hypr: &mut Option<super::hypr::Hypr>, requests: &mut CompositorRequests) {
        if *self == Self::Asked {
            return;
        }
        *self = Self::Asked;
        if hypr.is_none() {
            *hypr = super::hypr::Hypr::discover();
        }
        if let Some(h) = hypr.as_ref() {
            let query = super::session_lock::LOCKED_QUERY.to_owned();
            requests.submit(h.socket_path().clone(), query, Request::LockQuestion);
        }
    }
}

/// After a batch that found the session locked, returns the router to its root
/// mode, so the lock's password reaches the lock (F3a).
fn leave_mode_at_lock(
    lock: Option<SessionLock>,
    router: &mut Router,
    vdev: &mut evdev::uinput::VirtualDevice,
    hypr: &mut Option<super::hypr::Hypr>,
    requests: &mut CompositorRequests,
    undelivered: &mut Undelivered,
    session: Option<&mut super::session_socket::SessionSocket>,
) {
    if lock == Some(SessionLock::Locked) && !router.at_root() {
        let fx = router.exit_to_root();
        let _ = execute(vdev, hypr, requests, undelivered, session, fx);
    }
}

/// Publish the active mode to `~/.local/state/vogix/current-mode`, which the
/// desktop shell's MODE cell watches. Best-effort: a write failure never
/// affects input handling.
pub(crate) fn publish_mode(mode: &str) {
    let path = crate::config::Config::state_dir().join("current-mode");
    let _ = std::fs::write(path, mode);
}

#[cfg(test)]
mod tests {
    use super::*;
    use proptest::prelude::*;

    const SCHEMA: &str = r#"{
      "modeGraph": { "root": "app", "modes": {
        "app":     { "parent": null,  "type": "normal" },
        "desktop": { "parent": "app", "type": "submap" },
        "move":    { "parent": "app", "type": "submap" },
        "resize":  { "parent": "app", "type": "submap" },
        "console": { "parent": "app", "type": "passthrough" }
      }},
      "keybindings": { "modKey": "super", "layers": {
        "desktopToggle": { "hold": "capslock", "tapHoldMs": 250, "holdAction": "f23" }
      }},
      "terminalClasses": ["kitty"],
      "modeColors": {
        "desktop": { "slot": "active", "label": "desktop" }
      },
      "modes": {
        "app": { "exit": "escape", "bindings": {
          "ws1": { "key": "super + 1", "action": "workspace, 1" },
          "launcher": { "key": "super + space", "action": "exec, walker" },
          "enterDesktopHold": { "key": "F23", "action": "submap, desktop" }
        }},
        "desktop": { "exit": "escape", "bindings": {
          "focusLeft": { "key": "h", "action": "movefocus, l", "repeat": true },
          "moveShift": { "key": "shift + h", "action": "movewindow, l", "repeat": true },
          "enterMove": { "key": "m", "action": "submap, move" },
          "fullscreen": { "key": "f", "action": "fullscreen" },
          "terminal": { "key": "t", "action": "exec, $TERMINAL", "exitAfter": true },
          "close": { "key": "q", "action": "killactive,", "exitAfter": true }
        }},
        "move": { "exit": "escape", "bindings": {
          "moveLeft": { "key": "h", "action": "movewindow, l", "repeat": true }
        }},
        "resize": { "exit": "escape", "bindings": {} },
        "console": { "bindings": {} }
      }
    }"#;

    fn router() -> Router {
        Router::new(&Schema::from_json(SCHEMA).unwrap())
    }

    // A flat, NO-remap schema (the shipped default's shape): paradigm "none" → an
    // empty remap set → Super is re-emitted (passthrough), not swallowed.
    const SCHEMA_NO_REMAP: &str = r#"{
      "modeGraph": { "root": "app", "modes": { "app": { "parent": null, "type": "normal" } }},
      "keybindings": { "modKey": "super", "paradigm": "none" },
      "modes": { "app": { "exit": "escape", "bindings": {
        "ws1": { "key": "super + 1", "action": "workspace, 1" }
      }}}
    }"#;

    fn router_no_remap() -> Router {
        Router::new(&Schema::from_json(SCHEMA_NO_REMAP).unwrap())
    }

    #[test]
    fn super_reemitted_when_no_remap_active() {
        // Flat default (paradigm "none"): Super passes THROUGH to the compositor so
        // Hyprland sees it held for pointer binds (Super+drag move/resize,
        // Super+scroll) — contrast `router()` (macOS remap) where Super is swallowed.
        let mut r = router_no_remap();
        assert_eq!(
            r.on_key(SUPER, 1, 0),
            vec![Effect::Emit {
                code: SUPER,
                value: 1
            }],
            "no remap → Super re-emitted (held) for compositor pointer binds"
        );
        // A bound Super-combo still dispatches AND swallows its base key, so no
        // Hyprland keyboard bind double-fires (Hyprland sees Super held, no base key).
        let one = KeyCode::KEY_1.0;
        let fx = r.on_key(one, 1, 10);
        assert!(
            fx.iter()
                .any(|e| matches!(e, Effect::Dispatch(s) if s == "workspace, 1")),
            "super+1 dispatches the bound action, got {fx:?}"
        );
        assert!(
            !fx.iter()
                .any(|e| matches!(e, Effect::Emit { code, .. } if *code == one)),
            "the base key is swallowed (not emitted) — no double-fire, got {fx:?}"
        );
        assert_eq!(
            r.on_key(SUPER, 0, 20),
            vec![Effect::Emit {
                code: SUPER,
                value: 0
            }],
            "Super release re-emitted too"
        );
    }

    // The flat default's "copy-paste" paradigm: Super+C/V → Ctrl+C/V, Super still
    // re-emitted (held) for pointer binds.
    const SCHEMA_COPYPASTE: &str = r#"{
      "modeGraph": { "root": "app", "modes": { "app": { "parent": null, "type": "normal" } }},
      "keybindings": { "modKey": "super", "paradigm": "copy-paste" },
      "modes": { "app": { "exit": "escape", "bindings": {
        "ws1": { "key": "super + 1", "action": "workspace, 1" }
      }}}
    }"#;

    fn router_copypaste() -> Router {
        Router::new(&Schema::from_json(SCHEMA_COPYPASTE).unwrap())
    }

    #[test]
    fn copy_paste_remap_keeps_super_held_and_masks_it_for_copy() {
        let mut r = router_copypaste();
        // Super still passes through HELD (the C/V-only remap keeps super_passthrough
        // true) — so Super+drag/scroll pointer binds still resolve.
        assert_eq!(
            r.on_key(SUPER, 1, 0),
            vec![Effect::Emit {
                code: SUPER,
                value: 1
            }],
            "copy-paste remap must NOT swallow Super (pointer binds need it held)"
        );
        // Super+C (GUI) → momentarily RELEASE the held Super, synthesize a CLEAN
        // Ctrl+C, then re-press Super. Without the mask the app sees Super+Ctrl+C.
        assert_eq!(
            r.on_key(C, 1, 10),
            vec![
                Effect::Emit {
                    code: SUPER,
                    value: 0
                },
                Effect::Emit {
                    code: CTRL,
                    value: 1
                },
                Effect::Emit { code: C, value: 1 },
                Effect::Emit { code: C, value: 0 },
                Effect::Emit {
                    code: CTRL,
                    value: 0
                },
                Effect::Emit {
                    code: SUPER,
                    value: 1
                },
            ],
            "Super+C → masked Ctrl+C tap (Super released around it)"
        );
        // Native Ctrl+C (no Super) is UNTOUCHED — passes through as SIGINT.
        r.on_key(SUPER, 0, 20);
        assert_eq!(
            r.on_key(CTRL, 1, 30),
            vec![Effect::Emit {
                code: CTRL,
                value: 1
            }]
        );
        assert!(
            r.on_key(C, 1, 31)
                .contains(&Effect::Emit { code: C, value: 1 }),
            "bare Ctrl+C passes through native (SIGINT), not remapped"
        );
    }

    #[test]
    fn copy_paste_mask_releases_the_held_super_key_not_a_hardcoded_left() {
        // The Super mask must release and re-press the SAME Meta key the user
        // holds. With the RIGHT Meta held, masking a hardcoded LEFTMETA would
        // no-op the release (Right Meta stays down, shadowing the synthesized
        // Ctrl) AND strand an untracked LEFTMETA-down on the compositor — a stuck
        // Super. The mask must use RIGHTMETA, the actual held key.
        let mut r = router_copypaste();
        let rmeta = KeyCode::KEY_RIGHTMETA.0;
        assert_eq!(
            r.on_key(rmeta, 1, 0),
            vec![Effect::Emit {
                code: rmeta,
                value: 1
            }],
            "Right Meta re-emitted held (passthrough)"
        );
        assert_eq!(
            r.on_key(C, 1, 10),
            vec![
                Effect::Emit {
                    code: rmeta,
                    value: 0
                },
                Effect::Emit {
                    code: CTRL,
                    value: 1
                },
                Effect::Emit { code: C, value: 1 },
                Effect::Emit { code: C, value: 0 },
                Effect::Emit {
                    code: CTRL,
                    value: 0
                },
                Effect::Emit {
                    code: rmeta,
                    value: 1
                },
            ],
            "Super+C with RIGHT Meta held masks RIGHTMETA, never a hardcoded LEFTMETA"
        );
        // Releasing Right Meta clears it cleanly — no stray Meta left down.
        assert_eq!(
            r.on_key(rmeta, 0, 20),
            vec![Effect::Emit {
                code: rmeta,
                value: 0
            }]
        );
    }

    const CAPS: u16 = KeyCode::KEY_CAPSLOCK.0;
    const H: u16 = KeyCode::KEY_H.0;
    const Q: u16 = KeyCode::KEY_Q.0;
    const M: u16 = KeyCode::KEY_M.0;
    const A: u16 = KeyCode::KEY_A.0;
    const C: u16 = KeyCode::KEY_C.0;
    const SUPER: u16 = KeyCode::KEY_LEFTMETA.0;
    const CTRL: u16 = KeyCode::KEY_LEFTCTRL.0;
    const ESC: u16 = KeyCode::KEY_ESC.0;
    const SPACE: u16 = KeyCode::KEY_SPACE.0;

    #[test]
    fn caps_hold_plus_h_focuses_then_release_returns_to_app() {
        let mut r = router();
        // caps down (pending), then h down → resolves hold → enter desktop, focus.
        assert!(r.on_key(CAPS, 1, 0).is_empty());
        let fx = r.on_key(H, 1, 10);
        assert!(fx.contains(&Effect::ModeChanged("desktop".into())));
        assert!(fx.contains(&Effect::Dispatch("movefocus, l".into())));
        assert_eq!(r.mode(), "desktop");
        // h up is swallowed (bound key), caps up → back to app.
        let _ = r.on_key(H, 0, 20);
        let fx = r.on_key(CAPS, 0, 30);
        assert!(fx.contains(&Effect::ModeChanged("app".into())));
        assert_eq!(r.mode(), "app");
    }

    #[test]
    fn caps_tap_toggles_sticky_desktop() {
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        let fx = r.on_key(CAPS, 0, 50); // quick click → tap
        assert!(fx.contains(&Effect::ModeChanged("desktop".into())));
        assert_eq!(r.mode(), "desktop");
        // a key now stays in desktop (sticky); release doesn't exit.
        let fx = r.on_key(H, 1, 100);
        assert!(fx.contains(&Effect::Dispatch("movefocus, l".into())));
        assert_eq!(r.mode(), "desktop");
        // click caps again → exit.
        r.on_key(CAPS, 1, 200);
        let fx = r.on_key(CAPS, 0, 240);
        assert!(fx.contains(&Effect::ModeChanged("app".into())));
        assert_eq!(r.mode(), "app");
    }

    #[test]
    fn sticky_mode_auto_reverts_after_idle() {
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        r.on_key(CAPS, 0, 50); // tap → sticky desktop
        assert_eq!(r.mode(), "desktop");
        // Not yet idle → no revert.
        assert!(r.on_idle(1000).is_empty());
        assert_eq!(r.mode(), "desktop");
        // Past the idle threshold → auto-revert to app (forgotten sticky heals).
        let fx = r.on_idle(50 + crate::input::schema::DEFAULT_STICKY_IDLE_MS + 1);
        assert!(fx.contains(&Effect::ModeChanged("app".into())));
        assert_eq!(r.mode(), "app");
    }

    #[test]
    fn momentary_mode_does_not_idle_revert() {
        // Only STICKY modes idle-revert; a held (momentary) mode is user-maintained.
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        r.on_key(H, 1, 10); // caps-hold+h → momentary desktop
        assert_eq!(r.mode(), "desktop");
        assert!(
            r.on_idle(crate::input::schema::DEFAULT_STICKY_IDLE_MS + 100)
                .is_empty(),
            "a momentary mode must not idle-revert"
        );
        assert_eq!(r.mode(), "desktop");
    }

    #[test]
    fn mode_change_paints_the_border_surface() {
        // Entering a mode with a configured SLOT paints the active-window
        // border resolved through the CURRENT theme's palette (the
        // mode-visibility surface — the cure for mode error). The palette is
        // seeded directly: auto-refresh stays off in tests.
        let mut r = router();
        r.set_semantic(HashMap::from([
            ("active".to_string(), "#89b4fa".to_string()),
            ("foreground_border".to_string(), "#313244".to_string()),
        ]));
        r.on_key(CAPS, 1, 0);
        let fx = r.on_key(CAPS, 0, 50); // tap → sticky desktop
        assert!(fx.contains(&Effect::ModeChanged("desktop".into())));
        assert!(
            fx.contains(&Effect::Keyword {
                key: "general:col.active_border".into(),
                value: "rgb(89b4fa)".into()
            }),
            "entering desktop must paint the active border, got {fx:?}"
        );
        assert!(
            fx.contains(&Effect::Keyword {
                key: "general:col.inactive_border".into(),
                value: "rgb(313244)".into()
            }),
            "entering desktop must paint the inactive border, got {fx:?}"
        );
    }

    #[test]
    fn unresolvable_border_slot_paints_nothing() {
        // No palette seeded (and auto-refresh off): the mode change still
        // fires, the border just isn't painted — never a bogus color.
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        let fx = r.on_key(CAPS, 0, 50);
        assert!(fx.contains(&Effect::ModeChanged("desktop".into())));
        assert!(
            !fx.iter()
                .any(|e| matches!(e, Effect::Keyword { key, .. } if key.contains("border"))),
            "an unresolvable slot must not paint, got {fx:?}"
        );
    }

    #[test]
    fn the_event_stream_reports_a_config_reload() {
        use std::io::Write;
        let (mut hyprland, mut ours) = std::os::unix::net::UnixStream::pair().unwrap();
        ours.set_nonblocking(true).unwrap();
        let mut r = router();
        let mut buf = String::new();
        hyprland
            .write_all(b"workspace>>2\nactivewindow>>kitty,shell\n")
            .unwrap();
        assert_eq!(
            read_window_events(&mut ours, &mut buf, &mut r),
            EventRead::default(),
            "no reload, stream open"
        );
        hyprland
            .write_all(b"configreloaded>>\nactivewindow>>firefox,x\n")
            .unwrap();
        assert_eq!(
            read_window_events(&mut ours, &mut buf, &mut r),
            EventRead {
                closed: false,
                config_reloaded: true
            }
        );
        // A child forked by a parallel test holds a copy of the descriptor
        // until its exec closes it, so dropping ours need not end the stream.
        // shutdown ends it whatever copies exist (FL1).
        let forked_copy = hyprland.try_clone().unwrap();
        hyprland.shutdown(std::net::Shutdown::Both).unwrap();
        drop(hyprland);
        assert!(read_window_events(&mut ours, &mut buf, &mut r).closed);
        drop(forked_copy);
    }

    #[test]
    fn an_owed_keyword_is_retried_until_it_lands() {
        let t0 = Instant::now();
        let mut owed = Undelivered::default();
        assert_eq!(owed.wait_ms(t0), None, "nothing owed, no wake");
        owed.failed("general:col.active_border".into(), "rgb(6c5d52)".into(), t0);
        assert!(!owed.due(t0));
        assert_eq!(owed.wait_ms(t0), Some(2000));
        let later = t0 + Undelivered::RETRY;
        assert!(owed.due(later));
        assert_eq!(owed.wait_ms(later), Some(0));
        assert_eq!(
            owed.take(),
            vec![Effect::Keyword {
                key: "general:col.active_border".into(),
                value: "rgb(6c5d52)".into(),
            }]
        );
        assert!(
            !owed.due(later + Undelivered::RETRY),
            "taken, not owed twice"
        );
        // It failed again: owed again, a full interval from the new failure.
        owed.failed(
            "general:col.active_border".into(),
            "rgb(6c5d52)".into(),
            later,
        );
        assert!(!owed.due(later));
        owed.delivered("general:col.active_border");
        assert_eq!(owed.wait_ms(later), None, "landed, nothing owed");
    }

    #[test]
    fn a_newer_value_supersedes_an_owed_one() {
        let t0 = Instant::now();
        let mut owed = Undelivered::default();
        owed.failed("general:col.active_border".into(), "rgb(111111)".into(), t0);
        owed.failed(
            "general:col.inactive_border".into(),
            "rgb(313244)".into(),
            t0,
        );
        // The next mode's colour failed too: only it is owed for the key.
        owed.failed("general:col.active_border".into(), "rgb(222222)".into(), t0);
        let fx = owed.take();
        assert_eq!(fx.len(), 2);
        assert!(fx.contains(&Effect::Keyword {
            key: "general:col.active_border".into(),
            value: "rgb(222222)".into(),
        }));
        // A newer write that landed makes the owed value for its key stale,
        // and the other key stays owed.
        owed.failed("general:col.active_border".into(), "rgb(111111)".into(), t0);
        owed.failed(
            "general:col.inactive_border".into(),
            "rgb(313244)".into(),
            t0,
        );
        owed.delivered("general:col.active_border");
        assert_eq!(
            owed.take(),
            vec![Effect::Keyword {
                key: "general:col.inactive_border".into(),
                value: "rgb(313244)".into(),
            }]
        );
    }

    #[test]
    fn enter_move_submode_then_exit_after_close() {
        let mut r = router();
        // sticky desktop
        r.on_key(CAPS, 1, 0);
        r.on_key(CAPS, 0, 50);
        // m → switch to move
        let fx = r.on_key(M, 1, 100);
        assert!(fx.contains(&Effect::ModeChanged("move".into())));
        assert_eq!(r.mode(), "move");
        // h in move → movewindow
        let fx = r.on_key(H, 1, 150);
        assert!(fx.contains(&Effect::Dispatch("movewindow, l".into())));
    }

    #[test]
    fn exit_after_returns_to_app() {
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        r.on_key(CAPS, 0, 50); // sticky desktop
        let fx = r.on_key(Q, 1, 100); // q = killactive, exitAfter
        assert!(fx.contains(&Effect::Dispatch("killactive,".into())));
        assert!(fx.contains(&Effect::ModeChanged("app".into())));
        assert_eq!(r.mode(), "app");
    }

    #[test]
    fn repeat_only_refires_repeatable_bindings() {
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        r.on_key(CAPS, 0, 50); // sticky desktop
        // press h, then auto-repeat (value 2) → both dispatch movefocus.
        let p = r.on_key(H, 1, 100);
        let rep = r.on_key(H, 2, 130);
        assert!(p.contains(&Effect::Dispatch("movefocus, l".into())));
        assert!(rep.contains(&Effect::Dispatch("movefocus, l".into())));
    }

    #[test]
    fn super_c_remaps_to_ctrl_c() {
        let mut r = router();
        // hold Super (swallowed), press c → emit Ctrl down, c, c up, Ctrl up.
        assert!(r.on_key(SUPER, 1, 0).is_empty(), "super is swallowed");
        let fx = r.on_key(C, 1, 10);
        assert_eq!(
            fx,
            vec![
                Effect::Emit {
                    code: CTRL,
                    value: 1
                },
                Effect::Emit { code: C, value: 1 },
                Effect::Emit { code: C, value: 0 },
                Effect::Emit {
                    code: CTRL,
                    value: 0
                },
            ]
        );
    }

    #[test]
    fn unmapped_super_combo_is_swallowed_not_typed() {
        // Super+h is neither an app binding nor a remap; vogix OWNS Super, so it
        // must be swallowed — never re-emit a bare 'h' into the focused app.
        let mut r = router();
        assert!(r.on_key(SUPER, 1, 0).is_empty(), "super is swallowed");
        let fx = r.on_key(H, 1, 10);
        assert!(
            fx.is_empty(),
            "an unmapped super-combo must be swallowed, not typed, got {fx:?}"
        );
    }

    #[test]
    fn remap_does_not_fire_with_an_extra_modifier_held() {
        // Super+Shift+C must NOT fire the Super+C→Ctrl+C remap (Shift is physically
        // held, so it would wrongly become Ctrl+Shift+C). With no super+shift+c
        // binding it is swallowed — never a synthesized Ctrl chord.
        let mut r = router();
        let shift = KeyCode::KEY_LEFTSHIFT.0;
        r.on_key(SUPER, 1, 0);
        r.on_key(shift, 1, 5); // shift down (tracked + re-emitted)
        let fx = r.on_key(C, 1, 10);
        assert!(
            !fx.iter()
                .any(|e| matches!(e, Effect::Emit { code, .. } if *code == CTRL)),
            "super+shift+c must not synthesize a Ctrl chord, got {fx:?}"
        );
    }

    #[test]
    fn super_c_in_terminal_is_ctrl_shift_c_not_sigint() {
        // POSIX termios: a bare Ctrl+C in a terminal sends SIGINT. In a terminal
        // the macOS copy gesture must become Ctrl+Shift+C, never bare Ctrl+C.
        let mut r = router();
        r.set_active_class(Some("kitty".into())); // a declared terminal class
        assert!(r.on_key(SUPER, 1, 0).is_empty());
        let shift = KeyCode::KEY_LEFTSHIFT.0;
        assert_eq!(
            r.on_key(C, 1, 10),
            vec![
                Effect::Emit {
                    code: CTRL,
                    value: 1
                },
                Effect::Emit {
                    code: shift,
                    value: 1
                },
                Effect::Emit { code: C, value: 1 },
                Effect::Emit { code: C, value: 0 },
                Effect::Emit {
                    code: shift,
                    value: 0
                },
                Effect::Emit {
                    code: CTRL,
                    value: 0
                },
            ],
            "Super+C in a terminal must be Ctrl+Shift+C, not bare Ctrl+C (SIGINT)"
        );
    }

    #[test]
    fn non_copy_remap_suppressed_in_terminal() {
        // Super+A → Ctrl+A would be readline start-of-line; suppress it entirely
        // in a terminal rather than inject a control code.
        let mut r = router();
        r.set_active_class(Some("kitty".into()));
        r.on_key(SUPER, 1, 0);
        let fx = r.on_key(A, 1, 10);
        assert!(
            fx.is_empty(),
            "a non-copy/paste remap must be suppressed in a terminal, got {fx:?}"
        );
    }

    #[test]
    fn super_c_in_gui_app_is_plain_ctrl_c() {
        // Outside a terminal (and on unknown/None class — fail-safe), the normal
        // macOS-Command remap applies: Super+C → Ctrl+C.
        let mut r = router();
        r.set_active_class(Some("firefox".into())); // not a terminal class
        r.on_key(SUPER, 1, 0);
        assert_eq!(
            r.on_key(C, 1, 10),
            vec![
                Effect::Emit {
                    code: CTRL,
                    value: 1
                },
                Effect::Emit { code: C, value: 1 },
                Effect::Emit { code: C, value: 0 },
                Effect::Emit {
                    code: CTRL,
                    value: 0
                },
            ]
        );
    }

    #[test]
    fn super_number_dispatches_workspace_not_passthrough() {
        let mut r = router();
        r.on_key(SUPER, 1, 0);
        let fx = r.on_key(KeyCode::KEY_1.0, 1, 10);
        assert!(fx.contains(&Effect::Dispatch("workspace, 1".into())));
    }

    #[test]
    fn super_space_dispatches_launcher() {
        // Regression: Super+Space (launcher) stopped working on the live host.
        let mut r = router();
        assert!(r.on_key(SUPER, 1, 0).is_empty(), "super swallowed");
        let fx = r.on_key(KeyCode::KEY_SPACE.0, 1, 10);
        assert!(
            fx.contains(&Effect::Dispatch("exec, walker".into())),
            "super+space must dispatch the launcher, got {fx:?}"
        );
        assert!(
            !fx.contains(&Effect::Emit {
                code: KeyCode::KEY_SPACE.0,
                value: 1
            }),
            "super+space must be swallowed, not typed as a space"
        );
    }

    #[test]
    fn app_mode_passes_through_typing() {
        let mut r = router();
        // plain 'a' in app mode → emitted (typing works).
        let fx = r.on_key(A, 1, 0);
        assert_eq!(fx, vec![Effect::Emit { code: A, value: 1 }]);
    }

    #[test]
    fn app_mode_passes_through_space() {
        // Regression (live host): every letter typed but Space did not. In app
        // (passthrough) mode a bare Space — Super NOT held — must re-emit as a
        // literal space; it must NOT match the `super + space` launcher binding,
        // nor be swallowed. (`super_space_dispatches_launcher` covers Super-held.)
        let mut r = router();
        let down = r.on_key(SPACE, 1, 0);
        assert_eq!(
            down,
            vec![Effect::Emit {
                code: SPACE,
                value: 1
            }],
            "bare Space must type a space in app mode, got {down:?}"
        );
        // release re-emits too (a half-emitted space would stick the key).
        let up = r.on_key(SPACE, 0, 5);
        assert_eq!(
            up,
            vec![Effect::Emit {
                code: SPACE,
                value: 0
            }],
            "bare Space release must re-emit, got {up:?}"
        );
    }

    #[test]
    fn desktop_catchall_swallows_unbound_keys() {
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        r.on_key(CAPS, 0, 50); // sticky desktop
        // 'a' has no desktop binding → swallowed (catchall), not emitted.
        let fx = r.on_key(A, 1, 100);
        assert!(
            fx.is_empty(),
            "catchall must swallow unbound keys, got {fx:?}"
        );
    }

    #[test]
    fn esc_exits_catchall_mode_but_passes_through_in_app() {
        let mut r = router();
        // In app (normal/passthrough) mode Esc must reach the app — re-emitted,
        // never swallowed — even though app declares exit="escape".
        let fx = r.on_key(ESC, 1, 0);
        assert_eq!(
            fx,
            vec![Effect::Emit {
                code: ESC,
                value: 1
            }],
            "Esc must pass through in app (not a catchall mode)"
        );
        assert_eq!(r.mode(), "app");
        // Enter sticky desktop (a catchall mode), then Esc is the safety-net exit.
        r.on_key(CAPS, 1, 10);
        r.on_key(CAPS, 0, 50);
        assert_eq!(r.mode(), "desktop");
        let fx = r.on_key(ESC, 1, 100);
        assert!(
            fx.contains(&Effect::ModeChanged("app".into())),
            "Esc must exit a catchall mode to root, got {fx:?}"
        );
        assert!(
            !fx.contains(&Effect::Emit {
                code: ESC,
                value: 1
            }),
            "Esc is swallowed (consumed as the exit) inside a catchall mode"
        );
        assert_eq!(r.mode(), "app");
    }

    #[test]
    fn caps_tap_just_under_threshold_is_sticky_not_hold() {
        // A lone caps press released just UNDER tapHoldMs (250) is a TAP (enters
        // sticky), never mis-resolved as a hold — the boundary the loaded VM
        // clock can't reliably hit, pinned here with the injected clock.
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        let fx = r.on_key(CAPS, 0, 240); // 240 < 250 → tap
        assert!(
            fx.contains(&Effect::ModeChanged("desktop".into())),
            "240ms lone caps must be a sticky tap, got {fx:?}"
        );
        assert_eq!(r.mode(), "desktop");
    }

    #[test]
    fn caps_hold_at_threshold_is_momentary_not_tap() {
        // A lone caps held to tapHoldMs resolves as a hold on the poll timeout
        // (momentary); releasing returns to app — never left sticky.
        let mut r = router();
        r.on_key(CAPS, 1, 0);
        let fx = r.on_timeout(250); // deadline reached → hold
        assert!(
            fx.contains(&Effect::ModeChanged("desktop".into())),
            "250ms timeout must be a momentary hold, got {fx:?}"
        );
        let fx = r.on_key(CAPS, 0, 300); // release → back to app (NOT sticky)
        assert!(fx.contains(&Effect::ModeChanged("app".into())));
        assert_eq!(r.mode(), "app");
    }

    #[test]
    fn grab_resync_picks_up_a_held_modifier() {
        // A modifier physically held when the engine grabs must be tracked, so a
        // restart mid-hold doesn't lose it (the Mods-starts-empty stuck class).
        let mut r = router();
        r.sync_held_keys([KeyCode::KEY_LEFTSHIFT.0]);
        // And a clean shutdown then releases exactly that modifier — no stuck Shift.
        assert_eq!(
            r.release_held_modifiers(),
            vec![Effect::Emit {
                code: KeyCode::KEY_LEFTSHIFT.0,
                value: 0
            }]
        );
    }

    #[test]
    fn release_held_modifiers_releases_only_what_is_held() {
        let mut r = router();
        // Nothing held → nothing to release.
        assert!(r.release_held_modifiers().is_empty());
        // Ctrl down (tracked + re-emitted), then a clean shutdown releases it.
        r.on_key(CTRL, 1, 0);
        assert_eq!(
            r.release_held_modifiers(),
            vec![Effect::Emit {
                code: CTRL,
                value: 0
            }]
        );
        // Releasing it normally clears the state (no double-release on shutdown).
        r.on_key(CTRL, 0, 10);
        assert!(r.release_held_modifiers().is_empty());
    }

    #[test]
    fn disconnect_resync_releases_a_modifier_the_unplugged_device_held() {
        // A keyboard holding Shift unplugs. vogix re-derives the held modifiers
        // from the devices that remain (none here), so Shift must be released —
        // otherwise the compositor is left with a stuck Shift, the same
        // lockout-class bug release_held_modifiers() guards on shutdown, on the
        // disconnect path. The mirror of grab_resync_picks_up_a_held_modifier.
        let mut r = router();
        r.sync_held_keys([KeyCode::KEY_LEFTSHIFT.0]);
        assert_eq!(
            r.resync_held_keys(std::iter::empty::<u16>()),
            vec![Effect::Emit {
                code: KeyCode::KEY_LEFTSHIFT.0,
                value: 0
            }]
        );
        // Idempotent: Shift is no longer tracked, so a second resync is a no-op.
        assert!(r.resync_held_keys(std::iter::empty::<u16>()).is_empty());
    }

    #[test]
    fn disconnect_resync_keeps_a_modifier_still_held_on_another_device() {
        // Two keyboards both hold Shift; one unplugs. Shift is STILL held on the
        // survivor, so re-deriving from the remaining set must NOT release it —
        // releasing all held modifiers on any disconnect would be the wrong fix.
        let mut r = router();
        r.sync_held_keys([KeyCode::KEY_LEFTSHIFT.0]);
        assert!(r.resync_held_keys([KeyCode::KEY_LEFTSHIFT.0]).is_empty());
    }

    #[test]
    fn disconnect_resync_releases_every_modifier_the_unplugged_device_held() {
        // Shift+Ctrl held on the keyboard that unplugs, nothing remains: both are
        // released (order is the release set's deterministic keycode order).
        let mut r = router();
        r.sync_held_keys([KeyCode::KEY_LEFTSHIFT.0, CTRL]);
        let mut released: Vec<u16> = r
            .resync_held_keys(std::iter::empty::<u16>())
            .into_iter()
            .map(|e| match e {
                Effect::Emit { code, value: 0 } => code,
                other => panic!("expected a key-up, got {other:?}"),
            })
            .collect();
        released.sort_unstable();
        assert_eq!(released, vec![CTRL, KeyCode::KEY_LEFTSHIFT.0]);
    }

    #[test]
    fn disconnect_resync_ignores_non_modifier_keys() {
        // A surviving device reporting a letter held is not a modifier: re-derive
        // tracks only modifiers and emits no spurious release for the letter.
        let mut r = router();
        r.sync_held_keys([KeyCode::KEY_LEFTSHIFT.0]);
        assert!(
            r.resync_held_keys([KeyCode::KEY_LEFTSHIFT.0, KeyCode::KEY_A.0])
                .is_empty()
        );
    }

    #[test]
    fn disconnect_resync_releases_the_exact_left_or_right_key_held() {
        // The release must emit the SAME physical keycode that was held: a held
        // RIGHT Ctrl clears with RIGHTCTRL-up, not a normalized LEFTCTRL-up, which
        // would not clear the right-set modifier in the compositor.
        let mut r = router();
        let rctrl = KeyCode::KEY_RIGHTCTRL.0;
        r.on_key(rctrl, 1, 0); // hold Right Ctrl (re-emitted as RIGHTCTRL)
        assert_eq!(
            r.resync_held_keys(std::iter::empty::<u16>()),
            vec![Effect::Emit {
                code: rctrl,
                value: 0
            }]
        );
    }

    #[test]
    fn disconnect_resync_releases_passthrough_super() {
        // In the default passthrough config Super is re-emitted HELD (for pointer
        // binds), so it can be stuck. A keyboard holding Super that unplugs must
        // have Super released.
        let mut r = router_no_remap();
        let meta = KeyCode::KEY_LEFTMETA.0;
        r.on_key(meta, 1, 0); // re-emitted held in passthrough
        assert_eq!(
            r.resync_held_keys(std::iter::empty::<u16>()),
            vec![Effect::Emit {
                code: meta,
                value: 0
            }]
        );
    }

    #[test]
    fn disconnect_resync_does_not_release_a_swallowed_super() {
        // Under a remap paradigm Super is swallowed (never emitted to the
        // compositor), so there is nothing stuck — resync emits no Super release.
        let mut r = router(); // macOS remap: super_passthrough = false
        r.on_key(KeyCode::KEY_LEFTMETA.0, 1, 0); // swallowed, not emitted
        assert!(r.resync_held_keys(std::iter::empty::<u16>()).is_empty());
    }

    #[test]
    fn release_held_modifiers_emits_the_exact_held_keycode() {
        // The shutdown release must also use the physical keycode held: a held
        // Right Shift clears with RIGHTSHIFT-up.
        let mut r = router();
        let rshift = KeyCode::KEY_RIGHTSHIFT.0;
        r.on_key(rshift, 1, 0);
        assert_eq!(
            r.release_held_modifiers(),
            vec![Effect::Emit {
                code: rshift,
                value: 0
            }]
        );
    }

    #[test]
    fn right_hand_modifiers_match_left_swallow_and_reemit() {
        let mut r = router();
        // Right Super is swallowed exactly like left (a user pressing the right
        // Super expects the same ownership), producing no passthrough.
        assert!(
            r.on_key(KeyCode::KEY_RIGHTMETA.0, 1, 0).is_empty(),
            "RIGHTMETA must be swallowed like LEFTMETA"
        );
        // Right Shift/Ctrl/Alt pass through (re-emitted) so typing/app shortcuts work.
        for code in [
            KeyCode::KEY_RIGHTSHIFT.0,
            KeyCode::KEY_RIGHTCTRL.0,
            KeyCode::KEY_RIGHTALT.0,
        ] {
            assert_eq!(
                r.on_key(code, 1, 0),
                vec![Effect::Emit { code, value: 1 }],
                "right-hand non-super modifier must re-emit"
            );
        }
    }

    #[test]
    fn caps_autorepeat_produces_no_intent_and_no_deadline_drift() {
        let mut r = router();
        r.on_key(CAPS, 1, 0); // pending
        let dl = r.deadline();
        // CapsLock auto-repeat (value==2) must be ignored: no effects, deadline unchanged.
        assert!(
            r.on_key(CAPS, 2, 50).is_empty(),
            "caps repeat must produce no effect"
        );
        assert_eq!(
            r.deadline(),
            dl,
            "caps repeat must not extend/reset the deadline"
        );
        assert_eq!(r.mode(), "app", "caps repeat must not change mode");
    }

    proptest! {
        // The Router had no property test. Fuzz arbitrary (code, value, time)
        // streams and assert the integration never panics and never escapes to an
        // undeclared mode (the layer proptests cover the detector/engine in
        // isolation; this covers their composition through on_key).
        #[test]
        fn router_never_panics_and_stays_in_a_valid_mode(
            events in proptest::collection::vec((1u16..600u16, 0i32..3i32, 0u64..3000u64), 0..300)
        ) {
            let mut r = router();
            let valid = ["app", "desktop", "move", "resize", "console"];
            for (code, value, t) in events {
                let _ = r.on_key(code, value, t);
                let _ = r.on_timeout(t);
                prop_assert!(valid.contains(&r.mode().as_str()), "escaped to invalid mode {}", r.mode());
            }
        }
    }

    #[test]
    fn pure_caps_hold_via_timeout_enters_then_release_exits() {
        let mut r = router();
        r.on_key(CAPS, 1, 0); // pending
        let fx = r.on_timeout(250); // deadline → hold resolves
        assert!(fx.contains(&Effect::ModeChanged("desktop".into())));
        assert_eq!(r.mode(), "desktop");
        let fx = r.on_key(CAPS, 0, 400); // release → back to app
        assert!(fx.contains(&Effect::ModeChanged("app".into())));
        assert_eq!(r.mode(), "app");
    }

    // The single-instance guard: a second engine must not take the lock while
    // one already holds it (overlapping grabs collide and drop keystrokes).
    #[test]
    fn single_instance_lock_is_exclusive() {
        let path =
            std::env::temp_dir().join(format!("vogix-input-test-{}.lock", std::process::id()));
        let _ = std::fs::remove_file(&path);

        let held = super::lock_exclusive(&path).expect("first instance takes the lock");
        assert!(
            super::lock_exclusive(&path).is_err(),
            "a second instance must be refused while the first holds the lock"
        );
        drop(held); // first instance exits → lock releases

        // Dropping the file does not release the flock instantly in a process
        // that forks: a concurrently spawned child holds copies of every fd
        // until its exec, and a copy keeps the open-file-description — and its
        // flock — alive (O_CLOEXEC clears at exec, not at fork). Other tests
        // in this binary spawn processes, so retry the re-acquire with a
        // deadline; what the guard promises is that a NEW engine can take the
        // lock once the old one is gone, not that the kernel forgets the lock
        // in the same microsecond.
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(5);
        let reacquired = loop {
            match super::lock_exclusive(&path) {
                Ok(f) => break f,
                Err(_) if std::time::Instant::now() < deadline => {
                    std::thread::sleep(std::time::Duration::from_millis(10));
                }
                Err(e) => panic!("lock still held 5s after release: {e}"),
            }
        };
        drop(reacquired);
        let _ = std::fs::remove_file(&path);
    }
}

#[cfg(test)]
mod emit_failure_log_tests {
    use super::*;
    use std::sync::{Mutex, Once};

    /// One captured log record: the thread that logged it, its level, its text.
    struct CapturedRecord {
        thread: std::thread::ThreadId,
        level: log::Level,
        text: String,
    }

    struct CapturingLogger;

    static CAPTURED: Mutex<Vec<CapturedRecord>> = Mutex::new(Vec::new());
    static INSTALL: Once = Once::new();

    impl log::Log for CapturingLogger {
        fn enabled(&self, _: &log::Metadata) -> bool {
            true
        }
        fn log(&self, record: &log::Record) {
            CAPTURED.lock().unwrap().push(CapturedRecord {
                thread: std::thread::current().id(),
                level: record.level(),
                text: record.args().to_string(),
            });
        }
        fn flush(&self) {}
    }

    fn install_capturing_logger() {
        INSTALL.call_once(|| {
            log::set_logger(&CapturingLogger).expect("no other logger in this test binary");
            log::set_max_level(log::LevelFilter::Trace);
        });
    }

    /// Records logged by the calling thread only, so parallel tests don't mix.
    fn records_of_this_thread() -> Vec<(log::Level, String)> {
        let me = std::thread::current().id();
        CAPTURED
            .lock()
            .unwrap()
            .iter()
            .filter(|r| r.thread == me)
            .map(|r| (r.level, r.text.clone()))
            .collect()
    }

    /// A virtual device that has wedged: every write fails.
    struct WedgedDevice;

    const WEDGED_ERROR: &str = "virtual device wedged";

    impl KeyEmitter for WedgedDevice {
        fn emit_keys(&mut self, _: &[evdev::InputEvent]) -> std::io::Result<()> {
            Err(std::io::Error::other(WEDGED_ERROR))
        }
    }

    /// A key typed into a password field while the device is wedged.
    const PASSWORD_KEY: KeyCode = KeyCode::KEY_P;
    /// evdev's value for a key press.
    const PRESS: i32 = 1;

    #[test]
    fn emit_failure_is_logged_without_the_key() {
        install_capturing_logger();
        emit_key(&mut WedgedDevice, PASSWORD_KEY.0, PRESS);

        let records = records_of_this_thread();
        let warnings: Vec<&String> = records
            .iter()
            .filter(|(level, _)| *level == log::Level::Warn)
            .map(|(_, text)| text)
            .collect();
        assert!(
            warnings.iter().any(|text| text.contains(WEDGED_ERROR)),
            "the failure is still surfaced: {warnings:?}"
        );
        for (_, text) in &records {
            assert!(
                !text.contains(&PASSWORD_KEY.0.to_string())
                    && !text.contains(&format!("{PASSWORD_KEY:?}"))
                    && !text.contains("code=")
                    && !text.contains("value="),
                "no keycode or key value reaches the log: {text:?}"
            );
        }
    }
}

#[cfg(test)]
mod slow_compositor_tests {
    //! LD2 (research/LD1.md, fix 3): a key that follows a binding in one batch
    //! reaches the device without waiting on the compositor's reply.
    use super::*;
    use std::io::{Read, Write};
    use std::path::{Path, PathBuf};
    use std::sync::mpsc::{Receiver, channel};
    use std::time::Duration;

    /// How long the stub compositor takes to answer a write.
    const SLOW_REPLY: Duration = Duration::from_millis(300);
    /// The most a key after a binding may wait: research/LD1.md asks 5 ms; the test allows 50 ms for a loaded build, still well under the 150 and 300 ms a blocking path takes (LD2pp3, the architect).
    const KEY_DEADLINE: Duration = Duration::from_millis(50);
    /// How long the test waits for the stub to report the write it was sent.
    const WRITE_SEEN_WITHIN: Duration = Duration::from_secs(2);
    const REQUEST_BUFFER: usize = 4096;
    const STATUS_REQUEST: &str = "j/status";
    const STATUS_REPLY: &str = r#"{"configProvider": "hyprlang"}"#;
    const LOCKED_REQUEST: &str = "locked";
    const UNLOCKED_REPLY: &str = "false";
    const OK_REPLY: &str = "ok";
    const BINDING_ACTION: &str = "exec true";
    const KEY_A: u16 = 30;
    const KEY_DOWN: i32 = 1;

    /// A device that records when each key reached it.
    struct RecordingDevice {
        emitted_at: Vec<Instant>,
    }

    impl KeyEmitter for RecordingDevice {
        fn emit_keys(&mut self, _: &[evdev::InputEvent]) -> std::io::Result<()> {
            self.emitted_at.push(Instant::now());
            Ok(())
        }
    }

    /// A compositor that answers its engine and lock questions at once and every
    /// write only after `SLOW_REPLY`, and reports each write it was sent.
    fn slow_compositor(dir: &Path) -> (PathBuf, Receiver<String>) {
        let socket = dir.join(".socket.sock");
        let listener = std::os::unix::net::UnixListener::bind(&socket).expect("bind the stub");
        let (sent, writes) = channel();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { return };
                let mut request = [0_u8; REQUEST_BUFFER];
                let read = stream.read(&mut request).unwrap_or_default();
                let request = String::from_utf8_lossy(&request[..read]).into_owned();
                let reply = match request.as_str() {
                    STATUS_REQUEST => STATUS_REPLY,
                    LOCKED_REQUEST => UNLOCKED_REPLY,
                    _ => {
                        std::thread::sleep(SLOW_REPLY);
                        drop(sent.send(request));
                        OK_REPLY
                    }
                };
                drop(stream.write_all(reply.as_bytes()));
            }
        });
        (socket, writes)
    }

    #[test]
    fn a_key_after_a_binding_does_not_wait_on_a_slow_compositor() {
        let dir = tempfile::tempdir().expect("a socket folder");
        let (socket, writes) = slow_compositor(dir.path());
        let mut hypr = Some(super::super::hypr::Hypr::at(socket));
        let mut device = RecordingDevice {
            emitted_at: Vec::new(),
        };
        let mut undelivered = Undelivered::default();
        let mut requests = CompositorRequests::default();
        // The engine is asked once per handle; the batch runs in the steady state.
        let _provider = hypr.as_ref().and_then(super::super::hypr::Hypr::provider);
        let fx = vec![
            Effect::Dispatch(BINDING_ACTION.to_owned()),
            Effect::Emit {
                code: KEY_A,
                value: KEY_DOWN,
            },
        ];
        let start = Instant::now();
        let _lock = execute(
            &mut device,
            &mut hypr,
            &mut requests,
            &mut undelivered,
            None,
            fx,
        );
        let waited = device
            .emitted_at
            .first()
            .expect("the key was emitted")
            .duration_since(start);
        assert!(
            waited < KEY_DEADLINE,
            "LD2-KEY-HELD: the key after a binding waited {waited:?} on the compositor"
        );
        let settle_by = Instant::now() + WRITE_SEEN_WITHIN;
        // The lock answer ends first (LD2j), then the binding's write.
        let mut outcomes = Vec::new();
        while !outcomes.iter().any(|o| {
            matches!(
                o,
                Outcome::Delivered(Request::Dispatch(_)) | Outcome::Failed(Request::Dispatch(_), _)
            )
        }) && Instant::now() <= settle_by
        {
            requests.advance(Instant::now());
            outcomes.extend(requests.take_outcomes());
            std::thread::sleep(KEY_DEADLINE);
        }
        assert!(
            matches!(
                outcomes.as_slice(),
                [
                    Outcome::Answered(SessionLock::Unlocked),
                    Outcome::Delivered(Request::Dispatch(_))
                ]
            ),
            "the binding's write ended as {outcomes:?}"
        );
        let write = writes
            .recv_timeout(WRITE_SEEN_WITHIN)
            .expect("the binding reached the compositor");
        assert!(
            write.contains(BINDING_ACTION),
            "the compositor got {write:?}"
        );
    }
}

#[cfg(test)]
mod lock_question_tests {
    //! LD2j (research/LD1.md fix 3): the lock question is asked without
    //! blocking keys. While its answer is pending, a batch's compositor writes
    //! wait behind it; a Locked answer drops them (F3a), and plain keys go out.
    use super::*;
    use std::io::{Read, Write};
    use std::path::{Path, PathBuf};
    use std::sync::mpsc::{Receiver, channel};
    use std::time::Duration;

    const SLOW_UNLOCKED: Duration = Duration::from_millis(300);
    const SLOW_LOCKED: Duration = Duration::from_millis(150);
    /// The most a plain key may wait: research/LD1.md asks 5 ms; the test allows 50 ms for a loaded build, still well under the 150 and 300 ms a blocking path takes (LD2pp3, the architect).
    const KEY_DEADLINE: Duration = Duration::from_millis(50);
    /// How long the test lets the compositor writes play out.
    const SETTLE_WITHIN: Duration = Duration::from_secs(1);
    const REQUEST_BUFFER: usize = 4096;
    const STATUS_REQUEST: &str = "j/status";
    const STATUS_REPLY: &str = r#"{"configProvider": "hyprlang"}"#;
    const LOCKED_REQUEST: &str = "locked";
    const UNLOCKED_REPLY: &str = "false";
    const LOCKED_REPLY: &str = "true";
    const OK_REPLY: &str = "ok";
    const BINDING_ACTION: &str = "exec true";
    const KEY_A: u16 = 30;
    const KEY_DOWN: i32 = 1;

    /// One request the stub compositor answered, and when it answered.
    struct Seen {
        request: String,
        answered_at: Instant,
    }

    struct RecordingDevice {
        emitted_at: Vec<Instant>,
    }

    impl KeyEmitter for RecordingDevice {
        fn emit_keys(&mut self, _: &[evdev::InputEvent]) -> std::io::Result<()> {
            self.emitted_at.push(Instant::now());
            Ok(())
        }
    }

    /// A compositor that answers the lock question with `lock_reply` after
    /// `lock_delay` and everything else at once, and reports each answer.
    fn compositor(
        dir: &Path,
        lock_delay: Duration,
        lock_reply: &'static str,
    ) -> (PathBuf, Receiver<Seen>) {
        let socket = dir.join(".socket.sock");
        let listener = std::os::unix::net::UnixListener::bind(&socket).expect("bind the stub");
        let (sent, seen) = channel();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { return };
                let mut request = [0_u8; REQUEST_BUFFER];
                let read = stream.read(&mut request).unwrap_or_default();
                let request = String::from_utf8_lossy(&request[..read]).into_owned();
                let reply = match request.as_str() {
                    STATUS_REQUEST => STATUS_REPLY,
                    LOCKED_REQUEST => {
                        std::thread::sleep(lock_delay);
                        lock_reply
                    }
                    _ => OK_REPLY,
                };
                drop(stream.write_all(reply.as_bytes()));
                drop(sent.send(Seen {
                    request,
                    answered_at: Instant::now(),
                }));
            }
        });
        (socket, seen)
    }

    /// Run one batch, a binding then a plain key, and let its writes play out:
    /// how long the key waited, and what the compositor answered.
    fn binding_then_key(lock_delay: Duration, lock_reply: &'static str) -> (Duration, Vec<Seen>) {
        let dir = tempfile::tempdir().expect("a socket folder");
        let (socket, seen) = compositor(dir.path(), lock_delay, lock_reply);
        let mut hypr = Some(super::super::hypr::Hypr::at(socket));
        let mut device = RecordingDevice {
            emitted_at: Vec::new(),
        };
        let mut requests = CompositorRequests::default();
        let mut undelivered = Undelivered::default();
        // The engine is asked once per handle; the batch runs in the steady state.
        let _provider = hypr.as_ref().and_then(super::super::hypr::Hypr::provider);
        let fx = vec![
            Effect::Dispatch(BINDING_ACTION.to_owned()),
            Effect::Emit {
                code: KEY_A,
                value: KEY_DOWN,
            },
        ];
        let start = Instant::now();
        let _lock = execute(
            &mut device,
            &mut hypr,
            &mut requests,
            &mut undelivered,
            None,
            fx,
        );
        let waited = device
            .emitted_at
            .first()
            .expect("the key was emitted")
            .duration_since(start);
        let settle_by = Instant::now() + SETTLE_WITHIN;
        while Instant::now() < settle_by {
            requests.advance(Instant::now());
            drop(requests.take_outcomes());
            std::thread::sleep(KEY_DEADLINE);
        }
        (
            waited,
            seen.try_iter()
                .filter(|s| s.request != STATUS_REQUEST)
                .collect(),
        )
    }

    #[test]
    fn a_slow_unlocked_answer_holds_the_binding_not_the_key() {
        let (waited, seen) = binding_then_key(SLOW_UNLOCKED, UNLOCKED_REPLY);
        assert!(
            waited < KEY_DEADLINE,
            "LD2J-KEY-HELD: the key waited {waited:?} on the lock question"
        );
        let lock = seen
            .iter()
            .find(|s| s.request == LOCKED_REQUEST)
            .expect("the lock question was asked");
        let binding = seen
            .iter()
            .find(|s| s.request.contains(BINDING_ACTION))
            .expect("the binding was sent");
        assert!(
            binding.answered_at >= lock.answered_at,
            "the binding went out before the lock answer"
        );
    }

    #[test]
    fn a_locked_answer_drops_the_binding_and_keys_still_go_out() {
        let (waited, seen) = binding_then_key(SLOW_LOCKED, LOCKED_REPLY);
        assert!(
            waited < KEY_DEADLINE,
            "LD2J-KEY-HELD: the key waited {waited:?} on the lock question"
        );
        assert!(
            seen.iter().any(|s| s.request == LOCKED_REQUEST),
            "the lock question was asked"
        );
        assert!(
            !seen.iter().any(|s| s.request.contains(BINDING_ACTION)),
            "LD2J-SENT-WHILE-LOCKED: the binding reached a locked session"
        );
    }
}
