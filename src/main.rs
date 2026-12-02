mod cache;
mod cli;
mod commands;
mod config;
mod display;
mod engine;
mod errors;
mod fsutil;
mod history;
mod input;
mod machine;
mod reload;
mod scheme;
mod sensors;
mod shader;
mod state;
mod symlink;
mod template;
mod terminal_palette;
mod theme;

use cli::{
    CacheCommands, Cli, Commands, InputCommands, LogLevel, ModesCommands, SessionCommands,
    ShaderCommands, ThemeCommands,
};
use commands::{
    handle_cache_clean, handle_completions, handle_daemon, handle_input_check, handle_input_doctor,
    handle_input_help, handle_input_run, handle_list, handle_modes_confusion, handle_modes_recent,
    handle_modes_stats, handle_session_list, handle_session_restore, handle_session_restore_file,
    handle_session_save, handle_session_undo, handle_status,
};
use engine::{ShaderParam, VogixAction};
use errors::Result;
use log::{debug, error, info, warn};
use std::collections::HashMap;

fn main() {
    // A child started through the trampoline runs nothing of vogix's own.
    machine::reactor::exec_unblocked_if_asked();
    // Rust ignores SIGPIPE, so writing to a pipe whose reader has closed
    // (`vogix completions bash | head`, `vogix theme list | grep -q`) surfaces
    // as a BrokenPipe error, which println! and clap_complete turn into a
    // panic. vogix exits quietly with 0 instead, the conventional CLI behaviour.
    quiet_on_broken_pipe();

    let cli = Cli::parse_args();
    init_logging(cli.log_level);

    if let Err(e) = run(&cli) {
        if matches!(&e, errors::VogixError::Io(io) if io.kind() == std::io::ErrorKind::BrokenPipe) {
            std::process::exit(0);
        }
        error!("{}", e);
        std::process::exit(1);
    }
}

/// A closed output pipe ends vogix quietly with exit 0, as SIG_DFL on
/// SIGPIPE did, without the unsafe signal call (research/vu1.md, decision B).
/// `println!` and the completion writer panic on EPIPE; this hook turns that
/// one panic into the quiet exit and leaves every other panic to the default.
fn quiet_on_broken_pipe() {
    let default = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        let payload = info.payload();
        let message = payload
            .downcast_ref::<String>()
            .map(String::as_str)
            .or_else(|| payload.downcast_ref::<&str>().copied())
            .unwrap_or_default();
        if message.contains("Broken pipe") {
            std::process::exit(0);
        }
        default(info);
    }));
}
/// Initialise `env_logger`. A `--log-level` flag (if given) overrides `RUST_LOG`;
/// otherwise `RUST_LOG` — or the built-in `info` default — applies. Either way
/// the level flows to stderr/journald, so `journalctl --user -u vogix-input`
/// shows whatever the unit's `RUST_LOG=vogix=<level>` (or this flag) selects.
fn init_logging(level: Option<LogLevel>) {
    let mut builder =
        env_logger::Builder::from_env(env_logger::Env::default().default_filter_or("info"));
    if let Some(level) = level {
        builder.parse_filters(level.as_filter());
    }
    builder.format_timestamp(None).format_target(false).init();
}

fn run(cli: &Cli) -> Result<()> {
    match &cli.command {
        // ── Read-only commands — no engine needed ──
        Commands::Theme {
            command: ThemeCommands::List { scheme, variants },
        } => handle_list(scheme.as_ref(), *variants),

        Commands::Theme {
            command: ThemeCommands::Status,
        } => handle_status(),

        Commands::Session {
            command: SessionCommands::List,
        } => handle_session_list(),

        Commands::Session {
            command: SessionCommands::Save { name },
        } => handle_session_save(name),

        Commands::Session {
            command:
                SessionCommands::Restore {
                    name,
                    json,
                    dry_run,
                },
        } => {
            if let Some(path) = json {
                handle_session_restore_file(path, *dry_run)
            } else {
                handle_session_restore(name, *dry_run)
            }
        }

        Commands::Session {
            command: SessionCommands::Undo,
        } => handle_session_undo(),

        Commands::Shader {
            command: ShaderCommands::Status,
        } => commands::shader::handle_shader_status(),

        Commands::Completions { shell } => handle_completions(*shell),

        Commands::Hypr { command } => commands::hypr::handle_hypr(command),

        Commands::Desktop { command } => commands::desktop::handle_desktop(command),
        Commands::Sensors { command } => commands::sensors::handle_sensors(command),

        Commands::Display { command } => commands::display::handle_display(command),

        Commands::Greeter { command } => commands::greeter::handle_greeter(command),

        Commands::Machine { command } => commands::machine::handle_machine(command),

        Commands::Cache {
            command: CacheCommands::Clean,
        } => handle_cache_clean(),

        Commands::Daemon => handle_daemon(),

        Commands::Input {
            command: InputCommands::Check { config },
        } => handle_input_check(config.as_deref()),

        Commands::Input {
            command:
                InputCommands::Run {
                    config,
                    session_socket,
                    serve_users,
                },
        } => handle_input_run(config.as_deref(), session_socket.as_deref(), serve_users),

        Commands::Input {
            command: InputCommands::Doctor { watch },
        } => handle_input_doctor(*watch),

        Commands::Input {
            command: InputCommands::Keys { print, config },
        } => handle_input_help(*print, config.as_deref()),

        Commands::Modes {
            command: ModesCommands::Recent { count },
        } => handle_modes_recent(*count),

        Commands::Modes {
            command: ModesCommands::Stats,
        } => handle_modes_stats(),

        Commands::Modes {
            command: ModesCommands::Confusion { threshold_ms },
        } => handle_modes_confusion(*threshold_ms),

        // ── Undo/redo — restore from history, not engine ──
        Commands::Theme {
            command: ThemeCommands::Undo,
        } => handle_theme_undo(),

        Commands::Theme {
            command: ThemeCommands::Redo,
        } => handle_theme_redo(),

        Commands::Theme {
            command:
                ThemeCommands::Levels {
                    colors,
                    palette,
                    theme_json,
                },
        } => handle_theme_levels(colors, *palette, theme_json),

        // ── State-mutating commands — go through praxis engine ──
        _ => run_with_engine(&cli.command),
    }
}

/// Route state-mutating commands through the praxis engine.
/// Flow: load state → resolve action → engine.next() → save history → save state → side effects
fn run_with_engine(command: &Commands) -> Result<()> {
    let (config, state) = state::State::load_with_config()?;

    // Translate CLI command to VogixAction (variant resolution happens here)
    let action = cli_to_action(command, &state, &config)?;
    debug!("Action: {}", action.describe());

    // Run through engine (preconditions checked, pure state transition)
    let engine = engine::create_engine(state.clone());
    let engine = match engine.next(action) {
        Ok(e) => e,
        Err(err) => {
            let violations = match err {
                pr4xis::engine::EngineError::Violated { violations, .. } => violations,
                pr4xis::engine::EngineError::LogicalError { counterexample, .. } => {
                    return Err(errors::VogixError::Config(format!(
                        "Engine error: {}",
                        counterexample.meta().description.as_str()
                    )));
                }
            };
            for v in &violations {
                let m = v.meta();
                error!("{}: {}", m.name.as_str(), m.description.as_str());
            }
            return Ok(());
        }
    };

    let new_state = engine.situation();

    // Refresh is intentionally a no-op state transition — its whole purpose is
    // to re-run side effects (templates, symlinks, app reloads, apply hooks, shader).
    // For all other actions, skip when nothing actually changed.
    let is_refresh = matches!(
        command,
        Commands::Theme {
            command: ThemeCommands::Refresh { .. },
        },
    );
    if !is_refresh && *new_state == state {
        info!("No changes to apply");
        return Ok(());
    }

    // Verify theme-variant exists before committing state (prevents persisting
    // invalid state if the theme was deleted) — but only when the theme/variant
    // actually changed, or on Refresh. Shader/mode-only actions never touch the
    // theme directory, so they must not abort just because a stale theme package
    // referenced by on-disk state was removed.
    if is_refresh
        || new_state.current_theme != state.current_theme
        || new_state.current_variant != state.current_variant
    {
        theme::verify_theme_variant_exists(&new_state.current_theme, &new_state.current_variant)?;
    }

    // Side effects first — if they fail, state is NOT persisted
    let applied = execute_side_effects(command, &config, new_state)?;

    // Refresh deliberately produces no state change; don't pollute history.
    if *new_state != state {
        // Commit: push history and persist state only after side effects succeed
        let mut hist = history::History::load()?;
        hist.push(&state);
        hist.save()?;
        new_state.save()?;
        debug!("State saved: {}", new_state.describe());
    }

    // The machine surfaces follow committed state: publish only now.
    if let Some(applied) = &applied {
        publish_machine_palette(new_state, applied);
    }

    Ok(())
}

/// Undo last theme change — restore previous state from history
fn handle_theme_undo() -> Result<()> {
    let (config, state) = state::State::load_with_config()?;
    let mut hist = history::History::load()?;

    match hist.undo(&state) {
        Some(mut prev) => {
            // History snapshots carry the current_mode captured when they were
            // pushed, but the daemon owns current_mode and updates it out-of-band
            // (via save_current_mode, no history push). Carry the live mode forward
            // so a theme undo doesn't revert the interaction mode to a stale value.
            prev.current_mode = state.current_mode.clone();
            // Side effects first — if they fail, state is NOT persisted (same as engine flow)
            let applied = execute_side_effects(
                &Commands::Theme {
                    command: ThemeCommands::Refresh { quiet: false },
                },
                &config,
                &prev,
            )?;
            // state.toml is the commit the machine surfaces follow: publish
            // once it is saved, whether or not the history write then fails.
            prev.save()?;
            if let Some(applied) = &applied {
                publish_machine_palette(&prev, applied);
            }
            hist.save()?;
            info!("Undo → {}", prev.describe());
            Ok(())
        }
        None => {
            info!("Nothing to undo");
            Ok(())
        }
    }
}

/// Redo last undone theme change
/// `vogix theme levels`: a theme.json completed with its levels, printed.
fn handle_theme_levels(
    colors: &std::path::Path,
    palette: theme::loader::LevelsPalette,
    theme_json: &std::path::Path,
) -> Result<()> {
    let colors: HashMap<String, serde_json::Value> =
        serde_json::from_str(&std::fs::read_to_string(colors)?)?;
    let colors: HashMap<String, String> = colors
        .into_iter()
        .filter_map(|(key, value)| value.as_str().map(|hex| (key, hex.to_owned())))
        .collect();
    let document = std::fs::read_to_string(theme_json)?;
    println!(
        "{}",
        theme::loader::theme_json_with_levels(&document, &colors, palette)?
    );
    Ok(())
}

fn handle_theme_redo() -> Result<()> {
    let (config, state) = state::State::load_with_config()?;
    let mut hist = history::History::load()?;

    match hist.redo(&state) {
        Some(mut next) => {
            // Carry the live (daemon-owned) current_mode forward — see handle_theme_undo.
            next.current_mode = state.current_mode.clone();
            // Side effects first — if they fail, state is NOT persisted (same as engine flow)
            let applied = execute_side_effects(
                &Commands::Theme {
                    command: ThemeCommands::Refresh { quiet: false },
                },
                &config,
                &next,
            )?;
            // state.toml is the commit the machine surfaces follow: publish
            // once it is saved, whether or not the history write then fails.
            next.save()?;
            if let Some(applied) = &applied {
                publish_machine_palette(&next, applied);
            }
            hist.save()?;
            info!("Redo → {}", next.describe());
            Ok(())
        }
        None => {
            info!("Nothing to redo");
            Ok(())
        }
    }
}

/// Translate CLI command to VogixAction.
/// Variant resolution (filesystem I/O) happens here — before the pure engine.
fn cli_to_action(
    command: &Commands,
    state: &state::State,
    config: &config::Config,
) -> Result<VogixAction> {
    match command {
        Commands::Theme {
            command:
                ThemeCommands::Set {
                    scheme,
                    theme,
                    variant,
                    ..
                },
        } => {
            // Resolve variant: exact name, or directional (light/lighter/dark/darker).
            // On a theme switch with no variant, keep the current illumination.
            let resolved_variant = if let Some(v) = variant {
                let theme_name = theme.as_deref().unwrap_or(&state.current_theme);
                let is_switch = theme.as_deref().is_some_and(|t| t != state.current_theme);
                Some(commands::theme_change::resolve_variant(
                    theme_name,
                    v,
                    &state.current_variant,
                    is_switch,
                )?)
            } else if theme.is_some() && theme.as_deref() != Some(&state.current_theme) {
                // Theme changed, no variant specified — match the current illumination.
                commands::theme_change::resolve_illumination_variant(
                    state,
                    theme.as_deref().unwrap(),
                )?
            } else {
                None
            };

            Ok(VogixAction::SetTheme {
                scheme: *scheme,
                theme: theme.clone(),
                variant: resolved_variant,
            })
        }

        Commands::Theme {
            command: ThemeCommands::Refresh { .. },
        } => Ok(VogixAction::Refresh),

        Commands::Shader {
            command:
                ShaderCommands::On {
                    intensity,
                    brightness,
                    saturation,
                },
        } => Ok(VogixAction::ShaderOn {
            // Fall back to the user's configured shader defaults (not hardcoded
            // 0.5/1.0/1.0) when a flag is omitted; the engine only reaches its own
            // constants when config.shader is absent entirely.
            intensity: (*intensity).or(config.shader.as_ref().map(|c| c.intensity)),
            brightness: (*brightness).or(config.shader.as_ref().map(|c| c.brightness)),
            saturation: (*saturation).or(config.shader.as_ref().map(|c| c.saturation)),
        }),

        Commands::Shader {
            command: ShaderCommands::Off,
        } => Ok(VogixAction::ShaderOff),

        Commands::Shader {
            command: ShaderCommands::Toggle,
        } => {
            // Seed the off→on direction from configured shader defaults so a
            // toggle honors config.shader instead of the hardcoded constants.
            let (intensity, brightness, saturation) = config
                .shader
                .as_ref()
                .map(|c| (c.intensity, c.brightness, c.saturation))
                .unwrap_or((0.5, 1.0, 1.0));
            Ok(VogixAction::ShaderToggle {
                intensity,
                brightness,
                saturation,
            })
        }

        Commands::Shader {
            command: ShaderCommands::Intensity { value },
        } => Ok(VogixAction::ShaderParam {
            param: ShaderParam::Intensity,
            value: *value,
        }),

        Commands::Shader {
            command: ShaderCommands::Brightness { value },
        } => Ok(VogixAction::ShaderParam {
            param: ShaderParam::Brightness,
            value: *value,
        }),

        Commands::Shader {
            command: ShaderCommands::Saturation { value },
        } => Ok(VogixAction::ShaderParam {
            param: ShaderParam::Saturation,
            value: *value,
        }),

        Commands::Mode { target } => Ok(VogixAction::ModeChange {
            target: target.clone(),
        }),

        _ => unreachable!("non-mutating commands handled before engine"),
    }
}

/// What a theme apply's side effects produced that the machine palette is
/// built from.
struct ThemeApply {
    /// The theme's slot colours, as the apply hooks received them; `None`
    /// when they could not be loaded.
    colors: Option<HashMap<String, String>>,
}

/// Execute the side effects of the engine's state transition, before it is
/// committed.
/// A theme apply (`set`, `refresh`, and the undo/redo replays) returns what
/// the machine palette is published from.
fn execute_side_effects(
    command: &Commands,
    config: &config::Config,
    state: &state::State,
) -> Result<Option<ThemeApply>> {
    let applied = match command {
        Commands::Theme {
            command: ThemeCommands::Set { quiet, .. },
        }
        | Commands::Theme {
            command: ThemeCommands::Refresh { quiet },
        } => {
            // Template rendering
            if let Some(cache_path) = commands::refresh::maybe_render_templates(config, state)? {
                debug!(
                    "Using template-rendered configs from: {}",
                    cache_path.display()
                );
            }

            // Symlink update
            let symlink_manager = symlink::SymlinkManager::new();
            symlink_manager.update_current_symlink(&state.current_theme, &state.current_variant)?;

            // App reload
            let reload_dispatcher = reload::ReloadDispatcher::new();
            let reload_result = reload_dispatcher.reload_apps(config, *quiet);

            // Load theme colors for validation and the apply hooks
            let colors = match &config.theme_sources {
                Some(theme_sources) => {
                    let variant_path = cache::paths::theme_variant_path(
                        theme_sources,
                        &state.current_scheme,
                        &state.current_theme,
                        &state.current_variant,
                    );
                    match theme::load_theme_colors(&variant_path, state.current_scheme) {
                        Ok(colors) => {
                            // Validate palette against praxis axioms
                            let palette =
                                theme::palette::build_palette(&colors, state.current_scheme);
                            let expected = state.current_scheme.slot_count();
                            if palette.len() < expected {
                                warn!(
                                    "Theme palette has {} slots, expected {} for {}",
                                    palette.len(),
                                    expected,
                                    state.current_scheme
                                );
                            }
                            if let Some(pol) = theme::palette::polarity(&palette) {
                                debug!("Theme polarity: {:?}", pol);
                            }
                            for failure in theme::palette::validate(&palette) {
                                warn!("Theme axiom: {}", failure);
                            }

                            let polarity = theme::variant_polarity(
                                &state.current_scheme,
                                &state.current_theme,
                                &state.current_variant,
                            );
                            reload_dispatcher.run_apply_hooks(config, &colors, &polarity, *quiet);
                            Some(colors)
                        }
                        Err(e) => {
                            warn!("Theme colors not loaded: {}", e);
                            None
                        }
                    }
                }
                None => None,
            };

            // Shader auto-apply
            if let Err(e) = commands::shader::maybe_apply_shader(config, state) {
                warn!("Shader apply failed: {}", e);
            }

            // Repaint the current mode's border from the NEW palette — the
            // mode's slot is data (input.json), the hex just changed. The new
            // state is passed in: it reaches disk only after these effects.
            commands::daemon::paint_mode_border(config, state, &state.current_mode);

            if !reload_result.not_running.is_empty() {
                debug!(
                    "Not running, so not reloaded (they read the theme when they start): {}",
                    reload_result.not_running.join(", ")
                );
            }
            let theme_variant = format!("{}-{}", state.current_theme, state.current_variant);
            if reload_result.has_failures() {
                warn!(
                    "Applied: {} ({}/{} reloaded, {} failed)",
                    theme_variant,
                    reload_result.success_count,
                    reload_result.total_count,
                    reload_result.failed_apps.len()
                );
            } else {
                info!("Applied: {}", theme_variant);
            }
            Some(ThemeApply { colors })
        }

        Commands::Shader { .. } => {
            // Apply or clear shader based on new state
            if let Err(e) = commands::shader::maybe_apply_shader(config, state) {
                warn!("Shader apply failed: {}", e);
            }
            None
        }

        Commands::Mode { target } => {
            // Dispatch Hyprland submap change — "app" maps to "reset" (default
            // submap). Over the provider-aware socket handle: the Lua engine
            // takes `hl.dsp.submap("<name>")`, not the legacy string.
            let submap = if target == "app" { "reset" } else { target };
            match input::hypr::Hypr::discover() {
                Some(hypr) => match hypr.dispatch(&format!("submap, {submap}")) {
                    Ok(()) => info!("Mode: {} → {}", state.current_mode, target),
                    Err(e) => warn!("Mode switch failed: {}", e),
                },
                None => warn!("Hyprland not running; mode not dispatched"),
            }
            None
        }

        _ => None,
    };

    Ok(applied)
}

/// Publish the machine palette from a theme apply, once its state is
/// committed (or, for a refresh, once its side effects ran). Publishing
/// never fails the apply: every outcome is a log line.
fn publish_machine_palette(state: &state::State, applied: &ThemeApply) {
    let console_file = match state::State::state_dir() {
        Ok(dir) => dir
            .join("current-theme")
            .join(machine::publish::CONSOLE_PALETTE),
        Err(e) => {
            warn!("Machine palette not published: {e}");
            return;
        }
    };
    let input = machine::publish::Applied {
        scheme: state.current_scheme,
        theme: &state.current_theme,
        variant: &state.current_variant,
        colors: applied.colors.as_ref(),
        console_file: &console_file,
    };
    let config_path = std::path::Path::new(machine::config::MACHINE_CONFIG_PATH);
    match machine::publish::publish(config_path, &input) {
        Ok(machine::publish::Published::NotConfigured) => {
            debug!(
                "No {}: no machine palette to publish",
                config_path.display()
            )
        }
        Ok(machine::publish::Published::NotOwner { owner }) => {
            info!("Machine surfaces follow '{owner}'; this user's theme is not published to them")
        }
        Ok(machine::publish::Published::Unchanged { path }) => {
            debug!("Machine palette unchanged: {}", path.display())
        }
        Ok(machine::publish::Published::Written { path }) => {
            info!("Published the machine palette: {}", path.display())
        }
        Err(e) => warn!("Machine palette not published: {e}"),
    }
}
