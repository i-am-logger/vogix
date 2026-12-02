# Desktop shell options for Vogix
#
# Defines programs.vogix.desktop.* — the vogix desktop shell (bars,
# notifications, lock, launcher, …), rendered by quickshell from the
# contract files `theme.json` + `desktop.json`.
#
# Bare fragment in the behavior-options shape, merged into
# `options.programs.vogix` by home-manager/options.nix.
{ lib }:

let
  inherit (lib) mkOption mkEnableOption types literalExpression;
  defaults = import ./defaults.nix { };
  v16 = import ../lib/vogix16.nix { inherit lib; };

  # A surface color token: a semantic SLOT (one of the 16 praxis keys) plus
  # an alpha. `background = "background"` coerces to `{ slot; alpha = 1.0; }`
  # — the praxis projection is SlotMapping { slot, target_key, Rgba { alpha } }.
  tokenType = types.coercedTo types.str (slot: { inherit slot; }) (types.submodule {
    options = {
      slot = mkOption {
        type = types.enum v16.semanticKeys;
        description = "Semantic slot this token resolves through the current theme.";
      };
      alpha = mkOption {
        type = types.numbers.between 0.0 1.0;
        default = 1.0;
        description = "Opacity applied to the resolved color.";
      };
    };
  });

  # A layout entry on a bar of one orientation: a name from the first-party
  # plugins (desktop/plugins/; a layout or variant name) that renders on that orientation, or `custom/<name>`
  # for a custom cell. A widget its manifest confines to the other
  # orientation is not of this type, so the option rejects it.
  registry = import ./registry.nix;
  widgetNames = orientation:
    let
      placeable = types.enum registry.placeable.${orientation};
    in
    types.listOf (types.either
      (placeable // { description = "widget that renders on a ${orientation} bar (${placeable.description})"; })
      (types.strMatching registry.customPattern));

  # A launcher menu entry. `action` is a shell command; `submenu` nests one
  # level; `when` guards visibility (entry shown
  # only while the command exits 0, re-evaluated on menu open).
  menuLeafOptions = {
    id = mkOption {
      type = types.str;
      description = "Stable identifier (used by `vogix desktop menu --summon <id>`).";
    };
    icon = mkOption {
      type = types.str;
      default = "";
      description = "Glyph shown before the label (a Nerd Font icon, or empty).";
    };
    label = mkOption {
      type = types.str;
      description = "Text shown in the menu.";
    };
    action = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Shell command run on selection (null for a pure submenu entry).";
    };
    when = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Guard command; the entry is shown only while it exits 0.";
    };
  };
  menuEntryType = types.submodule {
    options = menuLeafOptions // {
      submenu = mkOption {
        type = types.listOf (types.submodule { options = menuLeafOptions; });
        default = [ ];
        description = "Nested entries opened in place of running an action.";
      };
    };
  };

  # A custom cell: a command's output in the Flight Deck stat-cell shape,
  # placed in a bar layout as `custom/<name>`.
  customCellType = types.submodule ({ name, ... }: {
    options = {
      title = mkOption {
        type = types.str;
        default = name;
        description = "The cell's break-title (drawn uppercase; cut to four characters on a vertical bar).";
      };
      command = mkOption {
        type = types.nonEmptyStr;
        example = "checkupdates | wc -l";
        description = ''
          Shell command, run with `sh -c`, whose standard output the cell
          shows. A non-zero exit shows ERR in the danger color until a run
          succeeds.
        '';
      };
      output = mkOption {
        type = types.enum [ "text" "json" ];
        default = "text";
        description = ''
          How the command's output reads. `text`: the first non-empty line
          (every line, with `stream`). `json`: one object
          `{ "text": "…", "state": "normal" | "warning" | "danger", "meter": 0.0–1.0 }`
          (one per line with `stream`); `state` colors the value the way
          the stat cells' thresholds do and `meter` puts a gauge before
          it — both optional.
        '';
      };
      interval = mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
        description = ''
          Seconds between runs, counted from the latest result. Null runs
          the command only when the cell first appears, when a `watch`
          file changes, after a click, and on
          `vogix desktop custom refresh <name>`.
        '';
      };
      watch = mkOption {
        type = types.listOf (types.strMatching "/.*");
        default = [ ];
        example = [ "/run/user/1000/vpn-state" ];
        description = ''
          Absolute paths of files whose change (a write, a replacement, a
          creation) re-runs the command. A path's parent directory must
          exist, and the command must not write the file itself.
        '';
      };
      stream = mkOption {
        type = types.bool;
        default = false;
        description = ''
          The command keeps running and every line it prints replaces the
          value (a `--follow` style producer). A refresh relaunches it only
          once it has exited.
        '';
      };
      onClick = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = ''
          Shell command run on click; the cell re-runs its own command
          once it finishes. With none, a click re-runs the command.
        '';
      };
      widest = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "999";
        description = "A sample of the widest value: the cell reserves its width, so changing output never reflows the bar.";
      };
    };
  });

  launcherModeNames = [ "apps" "files" "calc" "emoji" "ssh" "clipboard" "theme" "background" ];

  barEdges = [ "top" "bottom" "left" "right" ];

  # warn/danger pair for one meter; units differ per metric (percent for
  # cpu/gpu/memory/swap, °C for cpuTemp, RPM for fan) — the description
  # carries them.
  thresholdPair = metric: unit: {
    warn = mkOption {
      type = types.ints.positive;
      default = defaults.meters.thresholds.${metric}.warn;
      description = "${metric} level (${unit}) at which the meter turns warning-colored.";
    };
    danger = mkOption {
      type = types.ints.positive;
      default = defaults.meters.thresholds.${metric}.danger;
      description = "${metric} level (${unit}) at which the meter turns danger-colored.";
    };
  };

in
{
  desktop = mkOption {
    description = "The vogix desktop shell.";
    default = { };
    # `submodule` reads the font family's own priority (greeterFamily, LFX22).
    type = types.submodule (submodule: {
      options = {
        enable = mkEnableOption "the vogix desktop shell (bar, notifications, lock, launcher)";

        # The host's display baseline (D1d); see display.nix.
        display = (import ./display.nix { inherit lib; }).option;

        detailedLogs = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Keep quickshell's detailed log for the shell
            (`$XDG_RUNTIME_DIR/quickshell/by-id/<id>/log.qslog`): every
            internal DEBUG record, among them a pair per PipeWire loop
            iteration and one per file read — hundreds a second while the
            meters run, each formatted and written as it happens, for the
            whole session. Off, the shell runs with `--no-detailed-logs`
            and those records are never produced; warnings and errors
            still reach the journal and `qs log`.
          '';
        };

        font = {
          family = mkOption {
            type = types.str;
            default = defaults.font.family;
            description = "Shell UI font family.";
          };
          # The greeter runs outside his home, where liquid's Inter (a home
          # package) is not installed: it gets his family if he set one (a
          # definition above mkDefault's priority), else the shipped family,
          # under either look (LFX22, the architect's call).
          greeterFamily = mkOption {
            type = types.str;
            internal = true;
            readOnly = true;
            default =
              if submodule.options.font.family.highestPrio < 1000
              then submodule.config.font.family
              else defaults.font.family;
            description = "The greeter's font family: his own, else the shipped one.";
          };
          # Readouts (numbers) keep their own family: the words family unless
          # set, and JetBrains Mono under liquid by mkDefault (LFX27).
          numbersFamily = mkOption {
            type = types.str;
            default = submodule.config.font.family;
            defaultText = literalExpression "config.programs.vogix.desktop.font.family";
            description = "Font family for numeric readouts; defaults to the UI font family.";
          };
          size = mkOption {
            type = types.ints.positive;
            default = defaults.font.size;
            description = "Base font size (logical px); shell type scale derives from it.";
          };
        };

        # One bar per screen edge, each on every monitor. `size` is the
        # thickness: height for top/bottom, width for left/right. Sections
        # are start/center/end along the bar's axis (start = left on a
        # horizontal bar, top on a vertical one). The names a section takes
        # are the plugins' layout and variant names (desktop/plugins/,
        # registry.nix), less the ones their manifests confine to the other bar
        # orientation.
        # `custom/<name>` places a `custom` cell.
        bars = lib.genAttrs barEdges (edge: {
          enable = mkOption {
            type = types.bool;
            default = defaults.bars.${edge}.enable;
            description = "Render the ${edge} bar (one per monitor).";
          };
          size = mkOption {
            type = types.nullOr types.ints.positive;
            default = null;
            description = ''
              Bar thickness in logical px (height for a horizontal bar, width for a vertical one). A set
              value is used as given. null (the default): the tuned thickness
              (${toString defaults.bars.${edge}.size} px at the shipped font.size) follows the type root
              like every other size.
            '';
          };
          layout = {
            start = mkOption {
              type = widgetNames (registry.edgeOrientation edge);
              default = defaults.bars.${edge}.layout.start;
              description = "Widgets in the ${edge} bar's start section, in order.";
            };
            center = mkOption {
              type = widgetNames (registry.edgeOrientation edge);
              default = defaults.bars.${edge}.layout.center;
              description = "Widgets in the ${edge} bar's center section, in order.";
            };
            end = mkOption {
              type = widgetNames (registry.edgeOrientation edge);
              default = defaults.bars.${edge}.layout.end;
              description = "Widgets in the ${edge} bar's end section, in order.";
            };
          };
        });

        custom = mkOption {
          type = types.attrsOf customCellType;
          default = { };
          example = literalExpression ''
            {
              updates = { command = "checkupdates | wc -l"; interval = 3600; widest = "999"; };
              vpn = { command = "cat /run/user/1000/vpn-state"; watch = [ "/run/user/1000/vpn-state" ]; };
            }
          '';
          description = ''
            Custom cells, each showing the output of a command. A bar
            places one by naming `custom/<name>` in a layout section
            (names: letters, digits, `-`, `_`). The command runs once however
            many bars and screens show the cell, and only while one of them
            is on screen: shown, not parked, the session unlocked and the
            screens on. A cell back on screen runs its command only if its
            result is older than its interval, or a watched file changed or
            a refresh came while it was away.
          '';
        };

        apps = mkOption {
          type = types.listOf types.str;
          default = [ ];
          example = [ "media" ];
          description = ''
            The vogix apps installed on this desktop, by id (each a folder
            desktop/apps/<id>/ with its manifest). Exactly these and no others;
            none by default. An id vogix does not ship fails at evaluation.
          '';
        };

        plugins = mkOption {
          type = types.attrsOf (types.submodule {
            options = {
              enable = mkOption {
                type = types.bool;
                default = true;
                description = "Whether the plugin is loaded. Every first-party plugin is on by default.";
              };
              settings = mkOption {
                type = types.attrsOf types.anything;
                default = { };
                description = "The plugin's own settings, passed to it as written.";
              };
              placement = mkOption {
                type = types.submodule {
                  options = {
                    section = mkOption {
                      type = types.nullOr (types.enum [ "start" "center" "end" ]);
                      default = null;
                      description = "The bar section the plugin goes in; null, its manifest's defaultSection.";
                    };
                    group = mkOption {
                      type = types.nullOr (types.strMatching "[a-z][a-z0-9-]*");
                      default = null;
                      description = "A named frame the host draws around plugins placed together (for example `sky`); null, none.";
                    };
                  };
                };
                default = { };
                description = "Where the host places the plugin.";
              };
            };
          });
          default = { };
          example = literalExpression ''{ "vogix.clock".enable = false; }'';
          description = ''
            Per-plugin overrides, keyed by plugin id (`vogix.<name>` for the
            plugins vogix ships, in desktop/plugins/). desktop.json lists each
            enabled plugin with its store path. An id vogix ships no plugin
            for fails evaluation. A bar still places a first-party plugin's
            widget by its short name (`clock`).
          '';
        };

        # The HUD's data-density knobs: the audio meters, the history ring
        # buffers behind the graphs, and the stat thresholds that drive
        # positional meter coloring (via surfaces.meter).
        meters = {
          spectrum = {
            enable = mkOption {
              type = types.bool;
              default = defaults.meters.spectrum.enable;
              description = "Run the cava audio spectrum. The subprocess runs only while a spectrum widget is on a shown bar, the screen is in use (not locked, blanked by the idle stage or under the screensaver) and something is playing.";
            };
            bars = mkOption {
              type = types.ints.positive;
              default = defaults.meters.spectrum.bars;
              description = "Spectrum bands per stereo channel.";
            };
          };
          vu = {
            floorDb = mkOption {
              type = types.ints.between (-90) (-10);
              default = defaults.meters.vu.floorDb;
              description = "Bottom of the VU meters' dB window (0 dBFS is the top).";
            };
          };
          history = mkOption {
            type = types.ints.positive;
            default = defaults.meters.history;
            description = "Samples kept per stat graph (ring buffer length).";
          };
          sampleMs = mkOption {
            type = types.ints.between 50 5000;
            default = defaults.meters.sampleMs;
            description = "cpu and network sample period in ms (the readouts' liveliness). Memory, disk I/O and GPU sample once a second, temperature every 3 s, filesystems every 30 s and uptime once a minute.";
          };
          mounts = mkOption {
            type = types.listOf types.str;
            default = defaults.meters.mounts;
            description = ''
              Capacity gauges for the stat-mounts cell, in order: absolute
              mount points (measured by a 30 s df) plus the literal `swap`,
              which reads the meminfo figures. A path this host does not
              mount is omitted from the bar, never rendered as 0%. `/` is
              also omitted while the root is RAM-backed (tmpfs or ramfs, the
              impermanence layout), whose storage is on the other mounts.
            '';
          };
          thresholds = {
            cpu = thresholdPair "cpu" "percent";
            gpu = thresholdPair "gpu" "percent";
            cpuTemp = thresholdPair "cpuTemp" "°C";
            fan = thresholdPair "fan" "RPM";
            memory = thresholdPair "memory" "percent";
            swap = thresholdPair "swap" "percent";
          };
        };

        notifications = {
          enable = mkOption {
            type = types.bool;
            default = defaults.notifications.enable;
            description = "Run the shell's notification server (the org.freedesktop.Notifications owner).";
          };
          defaultTimeout = mkOption {
            type = types.ints.positive;
            default = defaults.notifications.defaultTimeout;
            description = "Popup lifetime in ms for normal notifications. Critical ones never expire.";
          };
          maxVisible = mkOption {
            type = types.ints.positive;
            default = defaults.notifications.maxVisible;
            description = "Most popups shown at once; the rest queue.";
          };
          feedLifetime = mkOption {
            type = types.ints.positive;
            default = defaults.notifications.feedLifetime;
            description = "Lifetime in ms of a feed line (a low-urgency or transient notification). Positive: 0 would mean never expire.";
          };
          groupWindow = mkOption {
            type = types.ints.unsigned;
            default = defaults.notifications.groupWindow;
            description = "How long in ms after a card a second card from the same app merges into it; 0 means never merge.";
          };
          appRules = mkOption {
            type = types.attrsOf (types.submodule {
              options = {
                timeout = mkOption {
                  type = types.nullOr types.ints.positive;
                  default = null;
                  description = "Popup lifetime in ms for this app (null = the default).";
                };
                accent = mkOption {
                  type = types.nullOr (types.enum v16.semanticKeys);
                  default = null;
                  description = "Semantic slot for this app's popup accent/border.";
                };
                bypassDnd = mkOption {
                  type = types.bool;
                  default = false;
                  description = "Show this app's popups even in do-not-disturb.";
                };
              };
            });
            default = defaults.notifications.appRules;
            description = "Per-app notification rules, keyed by app name.";
          };
        };

        osd = {
          enable = mkOption {
            type = types.bool;
            default = defaults.osd.enable;
            description = "Render the on-screen display (volume/brightness flashes).";
          };
          timeout = mkOption {
            type = types.ints.positive;
            default = defaults.osd.timeout;
            description = "How long an OSD flash stays visible, in ms.";
          };
        };

        polkit = {
          enable = mkOption {
            type = types.bool;
            default = defaults.polkit.enable;
            description = "Run the shell's polkit authentication agent.";
          };
        };

        lock = {
          enable = mkOption {
            type = types.bool;
            default = defaults.lock.enable;
            description = "The shell's session lock (WlSessionLock + PAM).";
          };
          pamService = mkOption {
            type = types.str;
            default = defaults.lock.pamService;
            description = ''
              PAM service the lock authenticates against. The shell REFUSES to
              lock when /etc/pam.d/<service> is absent — never an unlockable
              screen. vogix's NixOS module declares the default service.
            '';
          };
        };

        background = {
          enable = mkOption {
            type = types.bool;
            default = defaults.background.enable;
            description = "Render the per-screen wallpaper layer from the theme's background set.";
          };
          animate = mkOption {
            type = types.enum [ "always" "on-ac" "never" ];
            default = defaults.background.animate;
            description = "When live background kinds (shader/video) may animate; every setting pauses them while the idle dim stage is up.";
          };
          scanlines = mkOption {
            type = types.bool;
            default = defaults.background.scanlines;
            description = "Overlay a subtle CRT scanline shader on the shell's chrome surfaces (bars, notifications).";
          };
        };

        decorations = {
          focusBrackets = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Deprecated; does nothing. The focus-bracket overlay is retired:
              the focused window is shown by Hyprland's border, coloured by the
              theme's roles. The option is kept so existing configurations
              still evaluate, and setting it to true logs a warning.
            '';
          };
        };

        launcher = {
          enable = mkOption {
            type = types.bool;
            default = defaults.launcher.enable;
            description = "The shell's launcher overlay (apps, files, calc, emoji, ssh, clipboard, pickers, menu, dmenu mode).";
          };
          modes = lib.genAttrs launcherModeNames (mode: {
            enable = mkOption {
              type = types.bool;
              default = defaults.launcher.modes.${mode}.enable;
              description = "Offer the ${mode} launcher mode.";
            };
          });
          menu = mkOption {
            type = types.listOf menuEntryType;
            default = defaults.launcher.menu;
            description = "The root menu (opened by `vogix desktop menu`); a loaded list, never hardcoded in the shell.";
          };
        };

        power = {
          enable = mkOption {
            type = types.bool;
            default = defaults.power.enable;
            description = "The shell's power menu (lock, logout, suspend, reboot, poweroff).";
          };
        };

        weather = {
          enable = mkOption {
            type = types.bool;
            default = defaults.weather.enable;
            description = "The weather widget/panel (wttrbar, refreshed every 30 minutes).";
          };
          location = mkOption {
            type = types.str;
            default = defaults.weather.location;
            description = "Location passed to wttrbar (empty = wttr.in geolocation).";
          };
        };

        nightlight = {
          temperature = mkOption {
            type = types.ints.positive;
            default = defaults.nightlight.temperature;
            description = "Color temperature (K) hyprsunset applies while night light is on.";
          };
        };

        sensors = {
          manifest = mkOption {
            type = types.nullOr types.path;
            default = null;
            description = ''
              mynixos's sensors manifest (sensors.json, schema 1) naming this
              machine's hardware sensors. vogix never guesses the file: unset,
              no sensor cell is drawn, and `vogix desktop check` says so.
            '';
          };
        };

        idle = {
          screensaver = mkOption {
            type = types.nullOr types.ints.positive;
            default = defaults.idle.screensaver;
            description = "Seconds of idle before the screensaver overlay (null = never).";
          };
          dim = mkOption {
            type = types.nullOr types.ints.positive;
            default = defaults.idle.dim;
            description = "Seconds of idle before the screens dim (null = never).";
          };
          lock = mkOption {
            type = types.nullOr types.ints.positive;
            default = defaults.idle.lock;
            description = "Seconds of idle before the session locks (null = never).";
          };
          screenOff = mkOption {
            type = types.nullOr types.ints.positive;
            default = defaults.idle.screenOff;
            description = "Seconds of idle before displays power off (null = never).";
          };
          suspend = mkOption {
            type = types.nullOr types.ints.positive;
            default = defaults.idle.suspend;
            description = "Seconds of idle before the machine suspends (null = never).";
          };
        };

        surfaces = mkOption {
          type = types.attrsOf (types.attrsOf tokenType);
          default = { };
          description = ''
            Per-surface color tokens ({ slot, alpha }, or a bare slot name).
            Surfaces are free-form names (bar, popup, notification, lock, …);
            `vogix desktop check` rejects a slot outside the 16 semantic keys,
            an alpha outside [0,1] and a slot the current theme does not
            resolve. Defaults for the shipped surfaces merge underneath
            (defaults.nix).
          '';
        };
      };
    });
  };
}
