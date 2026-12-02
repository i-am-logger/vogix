use crate::scheme::Scheme;
use clap::{Parser, Subcommand, ValueEnum};

#[derive(Parser)]
#[command(name = env!("CARGO_PKG_NAME"))]
#[command(author = env!("CARGO_PKG_AUTHORS"))]
#[command(version = env!("CARGO_PKG_VERSION"))]
#[command(about = env!("CARGO_PKG_DESCRIPTION"), long_about = None)]
pub struct Cli {
    /// Log verbosity. Overrides the `RUST_LOG` env var when set; otherwise
    /// `RUST_LOG` (or the built-in `info` default) applies. The systemd units
    /// set `RUST_LOG=vogix=<level>`; this flag is the ad-hoc equivalent for a
    /// one-off `vogix input run` / `vogix daemon` from a shell.
    #[arg(long, value_enum, global = true)]
    pub log_level: Option<LogLevel>,

    #[command(subcommand)]
    pub command: Commands,
}

/// Log verbosity levels, mapped 1:1 onto `env_logger`/`log` filter strings.
#[derive(Copy, Clone, Debug, PartialEq, Eq, ValueEnum)]
pub enum LogLevel {
    Error,
    Warn,
    Info,
    Debug,
    Trace,
}

impl LogLevel {
    /// The `env_logger` filter string for this level.
    pub fn as_filter(self) -> &'static str {
        match self {
            LogLevel::Error => "error",
            LogLevel::Warn => "warn",
            LogLevel::Info => "info",
            LogLevel::Debug => "debug",
            LogLevel::Trace => "trace",
        }
    }
}

#[derive(Subcommand)]
pub enum Commands {
    /// Manage themes (colors, schemes, variants)
    Theme {
        #[command(subcommand)]
        command: ThemeCommands,
    },

    /// The greeter's runtime follow (SDDM theme sync)
    Greeter {
        #[command(subcommand)]
        command: GreeterCommands,
    },

    /// Machine surfaces (LEDs, command devices, the VT palette) that follow
    /// the machine owner's published palette
    Machine {
        #[command(subcommand)]
        command: MachineCommands,
    },

    /// The sensors manifest's live inputs, for the desktop
    Sensors {
        #[command(subcommand)]
        command: SensorsCommands,
    },
    /// Manage desktop sessions (save/restore workspaces)
    Session {
        #[command(subcommand)]
        command: SessionCommands,
    },

    /// Generate shell completions
    Completions {
        /// Shell to generate completions for
        shell: CompletionShell,
    },

    /// Manage the template cache
    Cache {
        #[command(subcommand)]
        command: CacheCommands,
    },

    /// Toggle monochromatic screen shader
    Shader {
        #[command(subcommand)]
        command: ShaderCommands,
    },

    /// Resolution, scale and monitor layout, changed at runtime over the Nix baseline
    Display {
        #[command(subcommand)]
        command: DisplayCommands,
    },

    /// Switch desktop mode (normal, focus, gaming, presentation, etc.)
    Mode {
        /// Target mode name
        target: String,
    },

    /// Inspect submap-mode telemetry captured by the daemon
    Modes {
        #[command(subcommand)]
        command: ModesCommands,
    },

    /// Run the vogix daemon (session auto-save, event monitoring)
    Daemon,

    /// Talk to the Hyprland compositor in whichever IPC dialect it runs
    /// (legacy hyprlang or the Lua engine) — for keybindings and scripts that
    /// would otherwise hardcode `hyprctl dispatch`/`keyword` legacy syntax
    Hypr {
        #[command(subcommand)]
        command: HyprCommands,
    },

    /// Talk to the vogix desktop shell (bar, notifications, lock, launcher).
    /// These verbs are the CONTRACT: keybindings, reload entries and consumer
    /// modules call these — never the shell's transport directly
    Desktop {
        #[command(subcommand)]
        command: DesktopCommands,
    },

    /// Ontology-driven input engine (keybinding modes)
    Input {
        #[command(subcommand)]
        command: InputCommands,
    },
}

#[derive(Subcommand)]
pub enum InputCommands {
    /// Validate the loaded input schema's mode graph + engine invariants
    Check {
        /// Path to the input schema JSON (defaults to ~/.local/state/vogix/input.json)
        #[arg(long)]
        config: Option<String>,
    },
    /// Run the input engine: grab evdev, drive the mode statechart, dispatch
    /// window actions to Hyprland's IPC socket, and re-emit normal keys via
    /// uinput. vogix is the sole input engine (it took over from the older
    /// kanata + Hyprland-submaps split).
    Run {
        /// Path to the input schema JSON (defaults to ~/.local/state/vogix/input.json)
        #[arg(long)]
        config: Option<String>,
        /// Serve the session socket here: only the active seat user's relay is admitted (F1b)
        #[arg(long)]
        session_socket: Option<std::path::PathBuf>,
        /// The users whose seat the daemon serves; anyone else's keeps the keyboard (F1d)
        #[arg(long, value_delimiter = ',')]
        serve_users: Vec<String>,
    },
    /// Read-only diagnostics for a running engine: which keyboards are grabbed
    /// and their event flow (so a silent device localises a fault to the
    /// hardware, not the engine). Never grabs the keyboard, never logs keystrokes.
    Doctor {
        /// Repaint continuously instead of printing one snapshot.
        #[arg(long)]
        watch: bool,
    },
    /// Show the keybindings of the resolved input schema (the live paradigm's
    /// nav merged with the overlay), materialized from the engine's single
    /// resolved schema — the engine-side replacement for the Nix help scripts.
    Keys {
        /// Print the help text to stdout instead of showing it via $LAUNCHER/notify-send.
        #[arg(long)]
        print: bool,
        /// Path to the input schema JSON (defaults to ~/.local/state/vogix/input.json)
        #[arg(long)]
        config: Option<String>,
    },
}

#[derive(Subcommand)]
pub enum HyprCommands {
    /// Run a dispatcher, written in the legacy action form ("movefocus, l",
    /// "togglespecialworkspace, console") — translated for the Lua engine
    Dispatch {
        /// The action, one argument (quote it)
        action: String,
    },
    /// Set one or more config keywords, as KEY VALUE pairs
    /// (e.g. general:gaps_out 5 general:gaps_in 6) — one atomic write
    Keyword {
        /// Alternating KEY VALUE arguments
        #[arg(num_args = 2.., value_names = ["KEY", "VALUE"])]
        args: Vec<String>,
    },
}

#[derive(Subcommand)]
pub enum DesktopCommands {
    /// Ask the running shell to re-read theme.json and desktop.json. With no
    /// shell instance (TTY, tests, shell disabled) this exits 0 quietly — it
    /// runs on every theme switch and must never fail one
    Reload,
    /// Validate desktop.json: every surface token's slot is one of the 16
    /// praxis semantic keys (resolving in the palette when a theme is
    /// active) with alpha in [0,1], every bar widget is one the shell knows
    /// or a defined custom cell, every custom cell is well-formed, and every
    /// launcher menu and custom cell command is valid shell quoting —
    /// parsing as a vogix command when it runs vogix. To desktop.json what
    /// `vogix input check` is to input.json; home-manager runs it on the
    /// desktop.json it builds
    Check {
        /// Path to desktop.json (defaults to ~/.local/state/vogix/desktop.json)
        #[arg(long)]
        config: Option<String>,
    },
    /// Report whether a shell instance is running (and the bar state)
    Status,
    /// What the HUD samples right now, one word per source, e.g.
    /// "spectrum:running scope:idle vu-out:on vu-mic:on stats:cpu,uptime".
    /// A tap is running, stopping (asked to stop, its process not exited
    /// yet), off (no visible widget), idle (nothing playing), waiting for
    /// PipeWire or a default sink, retrying after an exit, or parked after
    /// repeated failures; a VU monitor is off, idle or on;
    /// stats lists the samplers running, or none
    Meters,
    /// The readings behind the stat cells, as one JSON object: cpu, memory,
    /// swap, gpu (0..1), cpuTempC and fanRpm, each null (or empty) while
    /// its stat is not sampled; the df capacity per mount (`mounts`), the
    /// gauges the mounts cell shows, whether the root is RAM-backed, and
    /// the kernel device behind each gauge
    Stats,
    /// What the PRIVACY cell shows, e.g. "mic:off screencast:on": whether an
    /// application is capturing the microphone, and whether a screen capture
    /// session is running
    Privacy,
    /// What the VU cells show, as one JSON object: the output meter's two
    /// columns (`out`) and the microphone meter (`mic`) in dBFS, each null
    /// while its monitor is not capturing, and `stepDb`, the dB one step of
    /// the meter spans
    Vu,
    /// Set the desktop's type size one rung of its scale from your own size,
    /// -2..+2; 0 is exactly font.size
    TypeSize {
        #[arg(allow_hyphen_values = true)]
        step: crate::state::TypeStep,
    },
    /// Show an app in one of its four views: window, docked-side (left|right),
    /// docked-bar or popup (bottom|left|right). The shell places it; the app
    /// never places itself
    Place {
        /// The app's id
        app: String,
        view: crate::commands::placement::View,
        edge: Option<crate::commands::placement::Edge>,
    },
    /// Control the bar surface
    Bar {
        #[command(subcommand)]
        command: BarCommands,
    },
    /// Control the notification surface (the shell's own server)
    Notify {
        #[command(subcommand)]
        command: NotifyCommands,
    },
    /// Lock the session (the shell's WlSessionLock + PAM). Fails LOUDLY when
    /// no shell is running or locking is refused — a locker that silently
    /// doesn't lock is worse than none
    Lock {
        /// Wait up to SECS for the compositor to report the lock SECURE
        /// (every output covered) and fail if it doesn't get there
        #[arg(long, value_name = "SECS")]
        wait_secure: Option<f64>,
        #[command(subcommand)]
        command: Option<LockCommands>,
    },
    /// Restart the shell. REFUSED while the session is locked: the lock
    /// lives in the shell process, so a restart would unlock the screen
    Restart,
    /// Control the wallpaper (the theme's background set)
    Background {
        #[command(subcommand)]
        command: BackgroundCommands,
    },
    /// Open the launcher overlay (apps, files, calc, emoji, ssh, clipboard,
    /// theme and background pickers)
    Launcher {
        /// Provider mode (default: apps)
        #[arg(long)]
        mode: Option<String>,
        /// Initial query
        #[arg(long)]
        query: Option<String>,
    },
    /// Open the root menu loaded from desktop.json (or one entry by id)
    Menu {
        /// Open (or run) this entry instead of the root menu
        #[arg(long)]
        summon: Option<String>,
    },
    /// The power menu; with an action, run it directly without the menu
    Power {
        #[command(subcommand)]
        action: Option<PowerCommands>,
    },
    /// dmenu mode: read items from stdin, show the shell's picker, print the
    /// chosen line to stdout (exit 1 on cancel)
    Select {
        /// Prompt shown above the picker
        #[arg(short, long)]
        prompt: Option<String>,
    },
    /// dmenu mode: free-text entry — print the typed line (exit 1 on cancel)
    Input {
        /// Prompt shown above the field
        #[arg(short, long)]
        prompt: Option<String>,
    },
    /// Toggle a bar panel popup (audio, audio-out, audio-in, network,
    /// bluetooth, power, monitor, tailscale, calendar, weather, agents,
    /// control, notifications); no name prints which one is open
    Panel {
        /// Panel to toggle
        name: Option<String>,
        /// Close whatever panel is open
        #[arg(long)]
        close: bool,
    },
    /// Night light (hyprsunset with the configured temperature)
    Nightlight {
        #[command(subcommand)]
        state: SwitchCommands,
    },
    /// Hold every idle stage open (screensaver, dim, lock, screen-off, suspend)
    StayAwake {
        #[command(subcommand)]
        state: SwitchCommands,
    },
    /// Timed reminders, fired through the shell's notification server
    Remind {
        #[command(subcommand)]
        command: RemindCommands,
    },
    /// Custom cells: the commands desktop.json `custom` defines, shown on a
    /// bar as `custom/<NAME>`
    Custom {
        #[command(subcommand)]
        command: CustomCommands,
    },
    /// What the LANG cell shows: the keyboard it follows, that keyboard's
    /// layouts, the active one, and CapsLock as the input engine publishes it
    Keyboard,
    /// The dev gallery: every surface's tokens rendered as swatches
    Gallery {
        /// Close it instead of opening
        #[arg(long)]
        close: bool,
    },
    /// Flash the on-screen display (volume/brightness/caps/custom)
    Osd {
        /// What to flash: volume, mic, brightness, caps, numlock, custom, …
        kind: String,
        /// Gauge position in percent (omit for no gauge)
        #[arg(long)]
        value: Option<u8>,
        /// Render the muted style
        #[arg(long)]
        muted: bool,
        /// Free-text label overriding the derived one
        #[arg(long)]
        message: Option<String>,
    },
}

/// Which of the newest popup's actions, as its card shows them.
#[derive(Clone, Copy, Debug, PartialEq, Eq, clap::ValueEnum)]
pub enum NotificationAction {
    First,
    Second,
    Third,
}

#[derive(Subcommand)]
pub enum NotifyCommands {
    /// Run the newest popup's first, second or third action (the notification
    /// mode's 1, 2 and 3)
    Action {
        #[arg(value_enum)]
        action: NotificationAction,
    },
    /// Dismiss the newest popup (or every popup with --all)
    Dismiss {
        #[arg(long)]
        all: bool,
    },
    /// Do-not-disturb: critical and rule-exempt popups still show
    Dnd {
        #[command(subcommand)]
        state: DndCommands,
    },
    /// Print recent notifications (works without a running shell)
    History {
        /// How many entries, newest last
        #[arg(short = 'n', long, default_value_t = 20)]
        count: usize,
    },
}

#[derive(Subcommand)]
pub enum DndCommands {
    On,
    Off,
    Toggle,
    Status,
}

#[derive(Subcommand)]
pub enum LockCommands {
    /// Print the lock state: unlocked, locked (engaging) or secure
    Status,
}

#[derive(Subcommand)]
pub enum BackgroundCommands {
    /// Override the wallpaper with an image file (persists across restarts)
    Set {
        /// Absolute path to the image
        path: String,
    },
    /// Cycle to the next background in the theme's set (clears an override)
    Next,
    /// Drop the override and return to the theme's first background
    Clear,
    /// Print what the wallpaper layer is showing
    Status,
}

#[derive(Subcommand)]
pub enum SwitchCommands {
    On,
    Off,
    Toggle,
    Status,
}

#[derive(Subcommand)]
pub enum RemindCommands {
    /// Set a reminder
    Add {
        /// What to be reminded of
        text: String,
        /// Delay, e.g. 10m, 1h30m, 45s (a bare number is minutes)
        #[arg(long = "in", value_name = "DURATION", value_parser = parse_duration_ms)]
        delay_ms: u64,
    },
    /// List pending reminders
    List,
    /// Drop every pending reminder
    Clear,
    /// Print `due` whenever a reminder's time passes, the wall clock moves or the
    /// file is saved (the desktop runs it; the shell compares and fires)
    Watch {
        /// The shell's reminders.json
        #[arg(long)]
        file: std::path::PathBuf,
    },
}

#[derive(Subcommand)]
pub enum CustomCommands {
    /// Run the cell's command now — the event-driven refresh, for whatever
    /// just changed the state the cell shows. While no bar showing the cell
    /// is on screen, it runs once one is
    Refresh {
        /// The cell's name (its key under desktop.json `custom`)
        name: String,
    },
    /// Print what the cell shows: its value, "failed: …", "pending", or
    /// "inactive" while no bar shows it
    Status {
        /// The cell's name (its key under desktop.json `custom`)
        name: String,
    },
}

#[derive(Subcommand)]
pub enum GreeterCommands {
    /// Copy the live theme (theme.json + the current background reference)
    /// into /var/lib/vogix/greeter so the SDDM greeter follows the palette.
    /// Wired as a themeApply hook by programs.vogix.greeter.sync
    Sync,
}

#[derive(Subcommand)]
pub enum MachineCommands {
    /// Run a machine owner in the foreground. Each is a system unit's
    /// ExecStart; it reads /etc/vogix/machine.json and the palette published
    /// into its drop zone
    Serve {
        #[command(subcommand)]
        owner: ServeCommands,
    },
    /// Show the machine owner, the published palette and each machine owner
    /// unit's state. Exits 1 when a surface is in error, an owner unit is
    /// faulted, an owner unit the config declares has no status, or the
    /// published palette is rejected
    Status,
    /// Check a machine config — or, with --palette, a published palette.json
    /// — with the same loader the machine owners use, and summarize it.
    /// Exits 1 when it is rejected
    Validate {
        /// The file to check. Default: /etc/vogix/machine.json, or with
        /// --palette the palette.json in the drop zone that config names,
        /// whose slots are then matched against the config's devices
        path: Option<std::path::PathBuf>,
        /// Check a published palette.json (drop-zone rules: a regular file,
        /// not a symlink, owned by its directory's owner) instead of a
        /// machine config
        #[arg(long)]
        palette: bool,
    },

    /// Show what the OpenRGB server serves — controllers, modes, colours —
    /// through a read-only second SDK client that sends no writes
    Inspect {
        /// Print the decoded controller descriptions as JSON
        #[arg(long)]
        json: bool,
        /// Also write each controller's raw REQUEST_CONTROLLER_DATA payload
        /// and a manifest.json into DIR (created if needed)
        #[arg(long, value_name = "DIR")]
        capture: Option<std::path::PathBuf>,
        /// Offer at most this SDK protocol version instead of machine.json's
        /// maxProtocol
        #[arg(long, value_name = "VERSION", value_parser = clap::value_parser!(u32).range(5..=6))]
        max_protocol: Option<u32>,
    },
}

#[derive(Subcommand)]
pub enum ServeCommands {
    /// The local owner (vogix-machine.service, as root): the kernel's VT
    /// palette and the command devices. Sends READY=1 after its first VT
    /// palette reconcile; SIGHUP forces a re-apply. Exits 78 when the
    /// machine config or the drop zone is unusable
    Local,
    /// vogix-openrgb.service: apply the owner's published palette to the
    /// OpenRGB controllers machine.json selects
    Openrgb,
}

#[derive(Subcommand)]
pub enum PowerCommands {
    /// Lock the session (through the shell, loud on failure)
    Lock,
    /// End the compositor session
    Logout,
    /// systemctl suspend (goes through sleep.target, so the lock engages first)
    Suspend,
    /// systemctl reboot
    Reboot,
    /// systemctl poweroff
    Poweroff,
}

#[derive(Subcommand)]
pub enum BarCommands {
    /// Slide bars back in
    Show {
        /// Which edge (top|bottom|left|right|all)
        #[arg(default_value = "all", value_parser = BAR_EDGES)]
        edge: String,
    },
    /// Park bars off-screen (they stay warm; ~20ms to return)
    Hide {
        /// Which edge (top|bottom|left|right|all)
        #[arg(default_value = "all", value_parser = BAR_EDGES)]
        edge: String,
    },
    /// Toggle between shown and hidden ("all" follows the top bar's state)
    Toggle {
        /// Which edge (top|bottom|left|right|all)
        #[arg(default_value = "all", value_parser = BAR_EDGES)]
        edge: String,
    },
    /// Per-edge state, e.g. "top:shown bottom:shown left:hidden right:off"
    Status,
    /// Where each placed widget sits, one line per widget: screen, edge,
    /// widget name, then x y width height on that screen in logical pixels
    /// (e.g. "DP-1 top clock 3712 26 112 48"), as when its bar is shown
    Geometry,
}

/// The bar edges the shell knows, plus "all".
pub const BAR_EDGES: [&str; 5] = ["top", "bottom", "left", "right", "all"];

/// "10m", "1h30m", "45s", "2d" → milliseconds; a bare number is minutes.
/// The `--in` value parser, so a malformed delay is a parse error like any
/// other bad argument.
pub fn parse_duration_ms(spec: &str) -> Result<u64, String> {
    let mut total: u64 = 0;
    let mut digits = String::new();
    for c in spec.chars() {
        if c.is_ascii_digit() {
            digits.push(c);
            continue;
        }
        let n: u64 = digits
            .parse()
            .map_err(|_| format!("bad duration '{spec}' (use e.g. 10m, 1h30m, 45s)"))?;
        digits.clear();
        let unit_ms: u64 = match c {
            's' => 1000,
            'm' => 60 * 1000,
            'h' => 60 * 60 * 1000,
            'd' => 24 * 60 * 60 * 1000,
            _ => return Err(format!("bad duration unit '{c}' in '{spec}' (s, m, h, d)")),
        };
        total = n
            .checked_mul(unit_ms)
            .and_then(|ms| total.checked_add(ms))
            .ok_or_else(|| format!("duration '{spec}' is too long"))?;
    }
    if !digits.is_empty() {
        let n: u64 = digits
            .parse()
            .map_err(|_| format!("bad duration '{spec}'"))?;
        total = n
            .checked_mul(60 * 1000)
            .and_then(|ms| total.checked_add(ms))
            .ok_or_else(|| format!("duration '{spec}' is too long"))?;
    }
    if total == 0 {
        return Err(format!(
            "duration '{spec}' is zero (use e.g. 10m, 1h30m, 45s)"
        ));
    }
    Ok(total)
}

#[derive(Subcommand)]
pub enum ModesCommands {
    /// Show the most recent N transitions from modes.log
    Recent {
        /// Number of transitions to show (default 20)
        #[arg(short = 'n', long, default_value_t = 20)]
        count: usize,
    },
    /// Per-mode dwell-time histogram across the entire log
    Stats,
    /// Re-entries within a short window — likely accidental or canceled
    Confusion {
        /// Threshold in milliseconds; re-entries faster than this are flagged
        #[arg(short = 't', long, default_value_t = 1000)]
        threshold_ms: u64,
    },
}

#[derive(Subcommand)]
pub enum ShaderCommands {
    /// Turn shader on (applies current theme's monochromatic tint)
    On {
        /// Blend intensity [0.0..1.0]
        #[arg(short = 'i', long)]
        intensity: Option<f32>,

        /// Brightness multiplier [0.1..2.0]
        #[arg(short = 'b', long)]
        brightness: Option<f32>,

        /// Color saturation [0.0..2.0]
        #[arg(short = 's', long)]
        saturation: Option<f32>,
    },
    /// Turn shader off
    Off,
    /// Toggle shader on/off
    Toggle,
    /// Show shader status and current parameters
    Status,
    /// Set blend intensity [0.0..1.0]
    Intensity {
        /// Intensity value
        value: f32,
    },
    /// Set brightness multiplier [0.1..2.0]
    Brightness {
        /// Brightness value
        value: f32,
    },
    /// Set color saturation [0.0..2.0]
    Saturation {
        /// Saturation value
        value: f32,
    },
}

#[derive(Subcommand)]
pub enum ThemeCommands {
    /// List available themes
    #[command(alias = "ls")]
    List {
        /// Filter by scheme (vogix16, base16, base24, ansi16)
        #[arg(short = 's', long)]
        scheme: Option<Scheme>,

        /// Show variants for each theme
        #[arg(long)]
        variants: bool,
    },

    /// Show current theme status
    Status,

    /// Set theme, variant, or scheme
    Set {
        /// Color scheme (vogix16, base16, base24, ansi16)
        #[arg(short = 's', long)]
        scheme: Option<Scheme>,

        /// Theme name
        #[arg(short = 't', long)]
        theme: Option<String>,

        /// Variant (e.g., dark, light, dawn, moon, darker, lighter)
        #[arg(short = 'v', long)]
        variant: Option<String>,

        /// Suppress non-error output
        #[arg(short = 'q', long)]
        quiet: bool,
    },

    /// Refresh current theme (reapply without changes)
    Refresh {
        /// Suppress non-error output
        #[arg(short = 'q', long)]
        quiet: bool,
    },

    /// Undo last theme change
    Undo,

    /// Redo last undone theme change
    Redo,

    /// Print a theme.json with its design-system levels filled in: the build
    /// step home-manager runs once per theme, cached in the store, so Nix
    /// evaluation never computes them (decisions/0247)
    Levels {
        /// The theme's colours: a JSON object of key to hex
        #[arg(long)]
        colors: std::path::PathBuf,
        /// Which palette the levels come from
        #[arg(long, value_enum)]
        palette: crate::theme::loader::LevelsPalette,
        /// The theme.json to complete
        theme_json: std::path::PathBuf,
    },
}

#[derive(Subcommand)]
pub enum SessionCommands {
    /// Save current desktop session
    Save {
        /// Session name (default: "last")
        #[arg(default_value = "last")]
        name: String,
    },

    /// Restore a saved desktop session
    Restore {
        /// Session name (default: "last")
        #[arg(default_value = "last")]
        name: String,

        /// Restore from a JSON file path instead of a named session
        #[arg(long)]
        json: Option<String>,

        /// Validate and print session without launching apps
        #[arg(long)]
        dry_run: bool,
    },

    /// List saved sessions
    #[command(alias = "ls")]
    List,

    /// Undo last window change (restore from autosave stack)
    Undo,
}

#[derive(Subcommand)]
pub enum CacheCommands {
    /// Remove stale cache entries from old template versions
    Clean,
}

#[derive(Copy, Clone, PartialEq, Eq, PartialOrd, Ord, ValueEnum)]
pub enum CompletionShell {
    Bash,
    Zsh,
    Fish,
    Pwsh,
    Elvish,
}

impl Cli {
    pub fn parse_args() -> Self {
        Self::parse()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // ── CLI parsing tests ──

    #[test]
    fn test_parse_theme_list() {
        let cli = Cli::try_parse_from(["vogix", "theme", "list"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Theme {
                command: ThemeCommands::List { .. }
            }
        ));
    }

    #[test]
    fn test_parse_theme_status() {
        let cli = Cli::try_parse_from(["vogix", "theme", "status"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Theme {
                command: ThemeCommands::Status
            }
        ));
    }

    #[test]
    fn test_parse_theme_set_with_flags() {
        let cli = Cli::try_parse_from(["vogix", "theme", "set", "-t", "catppuccin", "-v", "mocha"])
            .unwrap();
        if let Commands::Theme {
            command: ThemeCommands::Set { theme, variant, .. },
        } = cli.command
        {
            assert_eq!(theme.unwrap(), "catppuccin");
            assert_eq!(variant.unwrap(), "mocha");
        } else {
            panic!("Expected Theme Set command");
        }
    }

    #[test]
    fn test_parse_theme_refresh() {
        let cli = Cli::try_parse_from(["vogix", "theme", "refresh"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Theme {
                command: ThemeCommands::Refresh { .. }
            }
        ));
    }

    #[test]
    fn test_parse_session_save_default() {
        let cli = Cli::try_parse_from(["vogix", "session", "save"]).unwrap();
        if let Commands::Session {
            command: SessionCommands::Save { name },
        } = cli.command
        {
            assert_eq!(name, "last");
        } else {
            panic!("Expected Session Save command");
        }
    }

    #[test]
    fn test_parse_session_save_named() {
        let cli = Cli::try_parse_from(["vogix", "session", "save", "work"]).unwrap();
        if let Commands::Session {
            command: SessionCommands::Save { name },
        } = cli.command
        {
            assert_eq!(name, "work");
        } else {
            panic!("Expected Session Save command");
        }
    }

    #[test]
    fn test_parse_session_restore() {
        let cli = Cli::try_parse_from(["vogix", "session", "restore"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Session {
                command: SessionCommands::Restore { .. }
            }
        ));
    }

    #[test]
    fn test_parse_session_list() {
        let cli = Cli::try_parse_from(["vogix", "session", "list"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Session {
                command: SessionCommands::List
            }
        ));
    }

    #[test]
    fn test_parse_daemon() {
        let cli = Cli::try_parse_from(["vogix", "daemon"]).unwrap();
        assert!(matches!(cli.command, Commands::Daemon));
    }

    #[test]
    fn test_parse_cache_clean() {
        let cli = Cli::try_parse_from(["vogix", "cache", "clean"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Cache {
                command: CacheCommands::Clean
            }
        ));
    }

    // ── Shader command tests ──

    #[test]
    fn test_parse_shader_on() {
        let cli = Cli::try_parse_from(["vogix", "shader", "on"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Shader {
                command: ShaderCommands::On { .. }
            }
        ));
    }

    #[test]
    fn test_parse_shader_on_with_params() {
        let cli = Cli::try_parse_from(["vogix", "shader", "on", "-i", "0.5", "-b", "1.2"]).unwrap();
        if let Commands::Shader {
            command:
                ShaderCommands::On {
                    intensity,
                    brightness,
                    saturation,
                },
        } = cli.command
        {
            assert!((intensity.unwrap() - 0.5).abs() < 0.01);
            assert!((brightness.unwrap() - 1.2).abs() < 0.01);
            assert!(saturation.is_none());
        } else {
            panic!("Expected Shader On");
        }
    }

    #[test]
    fn test_parse_shader_off() {
        let cli = Cli::try_parse_from(["vogix", "shader", "off"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Shader {
                command: ShaderCommands::Off
            }
        ));
    }

    #[test]
    fn test_parse_shader_toggle() {
        let cli = Cli::try_parse_from(["vogix", "shader", "toggle"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Shader {
                command: ShaderCommands::Toggle
            }
        ));
    }

    // ── Property: all valid subcommands parse without error ──

    #[test]
    fn test_all_subcommands_parse() {
        let valid_commands = [
            vec!["vogix", "theme", "list"],
            vec!["vogix", "theme", "status"],
            vec!["vogix", "theme", "set", "-t", "test"],
            vec!["vogix", "theme", "set", "-v", "darker"],
            vec!["vogix", "theme", "set", "-s", "base16"],
            vec!["vogix", "theme", "refresh"],
            vec!["vogix", "session", "save"],
            vec!["vogix", "session", "save", "myname"],
            vec!["vogix", "session", "restore"],
            vec!["vogix", "session", "restore", "myname"],
            vec!["vogix", "session", "list"],
            vec!["vogix", "daemon"],
            vec!["vogix", "cache", "clean"],
            vec!["vogix", "shader", "on"],
            vec!["vogix", "shader", "off"],
            vec!["vogix", "shader", "toggle"],
        ];
        for args in &valid_commands {
            assert!(
                Cli::try_parse_from(args).is_ok(),
                "Failed to parse: {:?}",
                args
            );
        }
    }

    #[test]
    fn test_parse_desktop_meters() {
        let cli = Cli::try_parse_from(["vogix", "desktop", "meters"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Desktop {
                command: DesktopCommands::Meters
            }
        ));
        assert!(Cli::try_parse_from(["vogix", "desktop", "meters", "extra"]).is_err());
    }

    #[test]
    fn test_parse_desktop_privacy() {
        let cli = Cli::try_parse_from(["vogix", "desktop", "privacy"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Desktop {
                command: DesktopCommands::Privacy
            }
        ));
        assert!(Cli::try_parse_from(["vogix", "desktop", "privacy", "extra"]).is_err());
    }

    #[test]
    fn test_parse_desktop_vu() {
        let cli = Cli::try_parse_from(["vogix", "desktop", "vu"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Desktop {
                command: DesktopCommands::Vu
            }
        ));
        assert!(Cli::try_parse_from(["vogix", "desktop", "vu", "extra"]).is_err());
    }

    /// TSZ1: the type step takes -2..+2 and nothing else.
    #[test]
    fn test_parse_desktop_type_size() {
        use crate::state::TypeStep;
        let parsed = Cli::try_parse_from(["vogix", "desktop", "type-size", "-2"]).unwrap();
        assert!(matches!(
            parsed.command,
            Commands::Desktop {
                command: DesktopCommands::TypeSize {
                    step: TypeStep::MinusTwo
                }
            }
        ));
        assert!(Cli::try_parse_from(["vogix", "desktop", "type-size", "3"]).is_err());
    }

    #[test]
    fn test_parse_desktop_bar_geometry() {
        let cli = Cli::try_parse_from(["vogix", "desktop", "bar", "geometry"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Desktop {
                command: DesktopCommands::Bar {
                    command: BarCommands::Geometry
                }
            }
        ));
        assert!(Cli::try_parse_from(["vogix", "desktop", "bar", "geometry", "top"]).is_err());
    }

    #[test]
    fn test_parse_machine_validate() {
        let cli = Cli::try_parse_from(["vogix", "machine", "validate", "/etc/vogix/machine.json"])
            .unwrap();
        assert!(matches!(
            cli.command,
            Commands::Machine {
                command: MachineCommands::Validate { path: Some(ref path), palette: false }
            } if path == std::path::Path::new("/etc/vogix/machine.json")
        ));
        let cli = Cli::try_parse_from([
            "vogix",
            "machine",
            "validate",
            "--palette",
            "/var/lib/vogix/machine/palette.json",
        ])
        .unwrap();
        assert!(matches!(
            cli.command,
            Commands::Machine {
                command: MachineCommands::Validate {
                    path: Some(_),
                    palette: true
                }
            }
        ));
        for (argv, palette) in [
            (&["vogix", "machine", "validate"][..], false),
            (&["vogix", "machine", "validate", "--palette"][..], true),
        ] {
            let cli = Cli::try_parse_from(argv).unwrap();
            assert!(
                matches!(
                    cli.command,
                    Commands::Machine {
                        command: MachineCommands::Validate { path: None, palette: p }
                    } if p == palette
                ),
                "{argv:?}"
            );
        }
    }

    #[test]
    fn test_parse_machine_serve() {
        let cli = Cli::try_parse_from(["vogix", "machine", "serve", "local"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Machine {
                command: MachineCommands::Serve {
                    owner: ServeCommands::Local
                }
            }
        ));
        assert!(Cli::try_parse_from(["vogix", "machine", "serve"]).is_err());
        assert!(Cli::try_parse_from(["vogix", "machine", "serve", "remote"]).is_err());
    }

    #[test]
    fn test_parse_machine_status() {
        let cli = Cli::try_parse_from(["vogix", "machine", "status"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Machine {
                command: MachineCommands::Status
            }
        ));
        assert!(Cli::try_parse_from(["vogix", "machine", "status", "extra"]).is_err());
    }

    #[test]
    fn test_parse_machine_serve_openrgb() {
        let cli = Cli::try_parse_from(["vogix", "machine", "serve", "openrgb"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Machine {
                command: MachineCommands::Serve {
                    owner: ServeCommands::Openrgb
                }
            }
        ));
        assert!(Cli::try_parse_from(["vogix", "machine", "serve"]).is_err());
        assert!(Cli::try_parse_from(["vogix", "machine", "serve", "openrgb", "extra"]).is_err());
    }

    #[test]
    fn test_parse_machine_inspect() {
        let cli = Cli::try_parse_from(["vogix", "machine", "inspect"]).unwrap();
        assert!(matches!(
            cli.command,
            Commands::Machine {
                command: MachineCommands::Inspect {
                    json: false,
                    capture: None,
                    max_protocol: None
                }
            }
        ));
        let cli = Cli::try_parse_from([
            "vogix",
            "machine",
            "inspect",
            "--json",
            "--capture",
            "/tmp/cap",
            "--max-protocol",
            "5",
        ])
        .unwrap();
        assert!(matches!(
            cli.command,
            Commands::Machine {
                command: MachineCommands::Inspect {
                    json: true,
                    capture: Some(ref dir),
                    max_protocol: Some(5)
                }
            } if dir == std::path::Path::new("/tmp/cap")
        ));
        for bad in ["4", "7", "six"] {
            assert!(
                Cli::try_parse_from(["vogix", "machine", "inspect", "--max-protocol", bad])
                    .is_err(),
                "{bad}"
            );
        }
    }

    // ── Property: invalid subcommands fail gracefully ──

    #[test]
    fn test_invalid_commands_fail() {
        assert!(Cli::try_parse_from(["vogix", "invalid"]).is_err());
        assert!(Cli::try_parse_from(["vogix", "theme", "invalid"]).is_err());
        assert!(Cli::try_parse_from(["vogix", "session", "invalid"]).is_err());
    }

    #[test]
    fn test_parse_desktop_custom() {
        for verb in ["refresh", "status"] {
            let cli = Cli::try_parse_from(["vogix", "desktop", "custom", verb, "updates"]).unwrap();
            let Commands::Desktop {
                command: DesktopCommands::Custom { command },
            } = cli.command
            else {
                panic!("expected desktop custom");
            };
            let name = match command {
                CustomCommands::Refresh { name } | CustomCommands::Status { name } => name,
            };
            assert_eq!(name, "updates");
        }
        assert!(Cli::try_parse_from(["vogix", "desktop", "custom", "refresh"]).is_err());
    }

    // ── Reminder delays ──

    #[test]
    fn test_parse_duration_ms() {
        assert_eq!(parse_duration_ms("45s"), Ok(45_000));
        assert_eq!(parse_duration_ms("10m"), Ok(600_000));
        assert_eq!(parse_duration_ms("1h30m"), Ok(5_400_000));
        assert_eq!(parse_duration_ms("2d"), Ok(172_800_000));
        assert_eq!(parse_duration_ms("5"), Ok(300_000));
        assert!(parse_duration_ms("").is_err());
        assert!(parse_duration_ms("0m").is_err());
        assert!(parse_duration_ms("10x").is_err());
        assert!(parse_duration_ms("m").is_err());
        assert!(parse_duration_ms("99999999999999999999d").is_err());
        assert!(parse_duration_ms("999999999999999d").is_err());
    }

    #[test]
    fn test_remind_watch_takes_the_file() {
        // QG4b: the desktop runs the reminder clock as `remind watch --file`.
        let parsed = Cli::try_parse_from([
            "vogix",
            "desktop",
            "remind",
            "watch",
            "--file",
            "/run/reminders.json",
        ]);
        assert!(parsed.is_ok(), "remind watch parses: {:?}", parsed.err());
    }

    #[test]
    fn test_remind_add_takes_the_delay_as_a_flag() {
        let cli =
            Cli::try_parse_from(["vogix", "desktop", "remind", "add", "Tea", "--in", "1h30m"])
                .unwrap();
        let Commands::Desktop {
            command:
                DesktopCommands::Remind {
                    command: RemindCommands::Add { text, delay_ms },
                },
        } = cli.command
        else {
            panic!("expected desktop remind add");
        };
        assert_eq!(text, "Tea");
        assert_eq!(delay_ms, 5_400_000);

        // The delay is a flag, never a second positional.
        assert!(Cli::try_parse_from(["vogix", "desktop", "remind", "add", "Tea", "10m"]).is_err());
        assert!(
            Cli::try_parse_from(["vogix", "desktop", "remind", "add", "Tea", "--in", "10x"])
                .is_err()
        );
    }

    // ── docs/cli.md is the reference for this parser ──

    const CLI_MD: &str = include_str!("../docs/cli.md");

    /// The argv of every `vogix …` example in docs/cli.md's code blocks:
    /// the trailing `# comment` dropped, and cut where a shell operator
    /// (a redirection, a pipe, a command separator) ends the command.
    fn doc_examples() -> Vec<Vec<String>> {
        let mut examples = Vec::new();
        let mut in_code = false;
        for line in CLI_MD.lines() {
            if line.trim_start().starts_with("```") {
                in_code = !in_code;
                continue;
            }
            let code = line.split(" #").next().unwrap_or_default().trim();
            if !in_code || !code.starts_with("vogix ") {
                continue;
            }
            let words = shlex::split(code)
                .unwrap_or_else(|| panic!("docs/cli.md: unbalanced quoting in `{code}`"));
            examples.push(
                words
                    .into_iter()
                    .take_while(|w| !matches!(w.as_str(), "<" | ">" | ">>" | "|" | "&&" | ";"))
                    .collect(),
            );
        }
        examples
    }

    /// Every runnable command path: each leaf subcommand, plus each
    /// command that also runs with its subcommand left out.
    fn command_paths(cmd: &clap::Command, prefix: &mut Vec<String>, out: &mut Vec<String>) {
        let subs: Vec<&clap::Command> = cmd
            .get_subcommands()
            .filter(|s| s.get_name() != "help")
            .collect();
        if (subs.is_empty() || !cmd.is_subcommand_required_set()) && !prefix.is_empty() {
            out.push(prefix.join(" "));
        }
        for sub in subs {
            prefix.push(sub.get_name().to_string());
            command_paths(sub, prefix, out);
            prefix.pop();
        }
    }

    #[test]
    fn every_cli_doc_example_parses() {
        let examples = doc_examples();
        assert!(examples.len() > 50, "docs/cli.md lost its examples");
        for argv in &examples {
            if let Err(e) = Cli::try_parse_from(argv) {
                panic!("docs/cli.md: `{}` does not parse:\n{e}", argv.join(" "));
            }
        }
    }

    #[test]
    fn every_command_has_a_doc_example() {
        use clap::CommandFactory;

        let examples = doc_examples();
        let mut paths = Vec::new();
        command_paths(&Cli::command(), &mut Vec::new(), &mut paths);
        assert!(paths.iter().any(|p| p == "desktop bar status"));
        let missing: Vec<&String> = paths
            .iter()
            .filter(|path| {
                let want: Vec<&str> = path.split(' ').collect();
                !examples
                    .iter()
                    .any(|argv| argv.len() > want.len() && argv[1..=want.len()] == want[..])
            })
            .collect();
        assert!(
            missing.is_empty(),
            "docs/cli.md has no example for: {missing:?}"
        );
    }

    /// The panel verb's help names exactly the panels the shell knows
    /// (desktop/Services/Panels.qml `known`).
    #[test]
    fn the_panel_help_names_every_panel_the_shell_knows() {
        use clap::CommandFactory;

        const PANELS_QML: &str = include_str!("../desktop/Services/Panels.qml");
        let list = PANELS_QML
            .split("property list<string> known: [")
            .nth(1)
            .and_then(|rest| rest.split(']').next())
            .expect("Panels.qml declares its known panels");
        let mut known: Vec<&str> = list
            .split(',')
            .map(|name| name.trim().trim_matches('"'))
            .filter(|name| !name.is_empty())
            .collect();
        known.sort_unstable();

        let cli = Cli::command();
        let about = cli
            .find_subcommand("desktop")
            .and_then(|d| d.find_subcommand("panel"))
            .and_then(|p| p.get_about())
            .expect("the panel verb has help text")
            .to_string();
        let named = about
            .split_once('(')
            .and_then(|(_, rest)| rest.split_once(')'))
            .map(|(names, _)| names)
            .expect("the panel help lists its panels in parentheses");
        let mut named: Vec<&str> = named.split(',').map(str::trim).collect();
        named.sort_unstable();
        assert_eq!(named, known);
    }
}

#[derive(Subcommand, Debug)]
pub enum DisplayCommands {
    /// Run the display daemon (holds the 15 s revert)
    Serve,
    /// Show each monitor's mode, scale and recommended scale
    List,
    /// Print the current layout as my.hardware.display, to paste into a host
    ExportNix {
        /// Export what a saved `hyprctl -j monitors all` reply shows, without asking
        /// the daemon or Hyprland; no display.toml override is applied
        #[arg(long, value_name = "PATH")]
        monitors_file: Option<std::path::PathBuf>,
    },
    /// Change a monitor; mode, scale and power changes revert in 15 s unless confirmed
    Set {
        /// Connector (DP-1) or full description
        monitor: String,
        /// A mode the monitor offers, as WIDTHxHEIGHT@HZ
        #[arg(long)]
        mode: Option<String>,
        /// A scale that gives whole logical pixels, such as 1.5
        #[arg(long)]
        scale: Option<String>,
        /// The logical position, as XxY
        #[arg(long)]
        position: Option<String>,
        /// Rotation and flip, 0-7
        #[arg(long)]
        transform: Option<u8>,
        /// Turn the monitor on
        #[arg(long, conflicts_with = "disable")]
        enable: bool,
        /// Turn the monitor off
        #[arg(long)]
        disable: bool,
    },
    /// Keep the pending change
    Confirm,
    /// Undo the pending change now
    Revert,
    /// Return a monitor, or the whole profile, to the Nix layout
    Reset {
        /// Connector or description; all monitors when omitted
        monitor: Option<String>,
    },
    /// Tell the daemon the session locked (sent by vogix's lock surface)
    Locked,
    /// Tell the daemon the session unlocked
    Unlocked,
}

/// `vogix sensors` subcommands.
#[derive(Subcommand, Debug)]
pub enum SensorsCommands {
    /// Print the power supply's input files (total power, temperature) as JSON; null when there is none
    PowerSupply {
        /// The sensors manifest (desktop.json's sensors.manifest)
        manifest: std::path::PathBuf,
    },
    /// Print one part's power and temperature input files as JSON (null when absent)
    Part {
        /// The part: processor, graphics, memory, power-supply or storage
        #[arg(value_enum)]
        kind: crate::sensors::Kind,
        /// The sensors manifest (desktop.json's sensors.manifest)
        manifest: std::path::PathBuf,
    },
}
