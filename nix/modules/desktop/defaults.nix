# Vogix desktop shell defaults
#
# Opinionated defaults for the shell surfaces. All values can be overridden
# via programs.vogix.desktop.*.
#
# Surface color tokens are `{ slot, alpha }` — slot is one of the 16 praxis
# semantic keys, resolved against the CURRENT theme's `theme.json` at
# runtime (one lookup in the shell, identical in QML and Rust). No hex here,
# ever: a vogix theme is a palette, and the shell follows it live.
_:

{
  font = {
    family = "Fira Code Nerd Font";
    size = 21;
  };

  # The HUD: four bars on every monitor. Sections run start→end along the
  # bar's axis. A widget its manifest confines to one bar orientation
  # (desktop/plugins/<name>/manifest.json) appears only on bars of it — the
  # layout options' type holds it there. `size` here is each bar's tuned
  # thickness in px at tunedFontSize: desktop.json's size with sizing "tuned",
  # which the shell scales with the type root unless bars.<edge>.size is set.
  # The type root every tuned px size is measured at, bar thicknesses and
  # Metrics.px sizes alike: its one home (decisions/0241). The renderer writes
  # it as desktop.json's font.reference.
  tunedFontSize = 21;

  bars = {
    top = {
      enable = true;
      size = 96;
      layout = {
        start = [ "workspaces" "mode" ];
        center = [ ];
        end = [ "kbd" "privacy" "dnd" "indicators" "theme" "clock" ];
      };
    };
    bottom = {
      enable = true;
      size = 96;
      layout = {
        # Stereo spectrum split to the far corners: left channel at the
        # left edge, right at the right, bass at the outer edges. The
        # media transport (no track text) follows the left channel.
        start = [ "spectrum-left" "media" ];
        center = [ "oscilloscope" ];
        # The stat/graph run lives on the RIGHT RAIL; the bottom keeps
        # the oscilloscope, status, and `spectrum-right` ending the
        # stereo pair's far-corner split.
        end = [
          "uptime"
          "weather"
          "update"
          "tray"
          "spectrum-right"
        ];
      };
    };
    left = {
      enable = true;
      size = 128;
      layout = {
        start = [ "mode" ];
        # The audio column, centered around the rail's middle: VU + OUT
        # above it, MIC + IN below, the spacers holding the two clusters
        # apart — each device picker under the meter it belongs to.
        center = [ "vu-rail" "audio-out-picker" "spacer" "spacer" "spacer" "mic-rail" "audio-in-picker" ];
        end = [ "menu" "power-glyph" ];
      };
    };
    right = {
      enable = true;
      size = 114;
      layout = {
        # The instrument column: ONE panel per metric, like the VU and
        # MIC boxes — CPU, GPU and MEM carry their history trace inside
        # the cell (gauge over number over trace); I/O and NET are the
        # standalone trace instruments. The fan cells sit under the
        # temperature they answer to, and are absent on hosts whose hwmon
        # reports no spinning fan.
        start = [
          "stat-cpu"
          "stat-gpu"
          "stat-temp"
          "stat-fans"
          "stat-mem"
          "stat-mounts"
          "graph-disk"
          "graph-net"
        ];
        center = [ ];
        # Status glyphs. tailscale-glyph is the tailnet link beside the
        # network one (absent on hosts without tailscale); its panel
        # carries the connection time and peers.
        end = [ "batteries" "battery" "audio" "network" "tailscale-glyph" "bluetooth" ];
      };
    };
  };

  # Meter tuning: the 40dB VU window and the stat thresholds that flip a
  # meter's segments to warning/danger colors (percent, °C for cpuTemp,
  # RPM for fan).
  meters = {
    spectrum = {
      enable = true;
      # Per channel — the corner spectrums span 48 bands each.
      bars = 48;
    };
    vu.floorDb = -40;
    history = 64;
    # cpu/net sample period — 10 Hz, so those readouts feel ALIVE.
    # Memory, disk I/O and GPU run at 1 Hz, temperature 3 s, df 30 s.
    sampleMs = 100;
    # The stat-mounts gauges, in the order they read along the bar. "/"
    # leads: on a host with one root filesystem it is the disk. /nix and
    # /persist are their own filesystems only on some hosts (the latter
    # only under impermanence), and a mount this host does not have is
    # DROPPED from the bar rather than drawn as an empty 0%. An in-memory
    # (tmpfs) root is dropped the same way: under impermanence the storage
    # is /nix and /persist.
    mounts = [ "/" "/nix" "/persist" "/boot" "swap" "/tmp" ];
    thresholds = {
      cpu = { warn = 50; danger = 90; };
      gpu = { warn = 60; danger = 90; };
      cpuTemp = { warn = 60; danger = 85; };
      # Above what an AIO pump or an idle laptop fan turns at; a laptop
      # fan crosses danger only near its top speed.
      fan = { warn = 3000; danger = 4500; };
      memory = { warn = 60; danger = 90; };
      swap = { warn = 20; danger = 80; };
    };
  };

  notifications = {
    enable = true;
    # mako-parity behaviour, now rules the shell loads from desktop.json:
    # normal notifications expire; CRITICAL never does (GPG/YubiKey prompts
    # must outlive a glance away); per-app rules can pin a timeout, recolor
    # the accent, and bypass do-not-disturb.
    defaultTimeout = 6000;
    maxVisible = 3;
    # 05-notifications.md: a feed line lives 4 s; a card from the same app
    # within 10 s merges into the first.
    feedLifetime = 4000;
    groupWindow = 10000;
    appRules = {
      "yubikey-touch-detector" = {
        timeout = 15000;
        accent = "danger";
        bypassDnd = true;
      };
    };
  };

  osd = {
    enable = true;
    timeout = 1500;
  };

  polkit = {
    enable = true;
  };

  lock = {
    enable = true;
    pamService = "vogix-lock";
  };

  background = {
    enable = true;
    # Live kinds (shader/video) never cost battery by default.
    animate = "on-ac";
    scanlines = false;
  };

  launcher = {
    enable = true;
    modes = {
      apps.enable = true;
      files.enable = true;
      calc.enable = true;
      emoji.enable = true;
      ssh.enable = true;
      clipboard.enable = true;
      theme.enable = true;
      background.enable = true;
    };
    # The root menu — vogix's own surfaces, so the menu is useful with zero
    # host configuration. Hosts append or replace via desktop.launcher.menu.
    menu = [
      { id = "keybindings"; icon = "󰌌"; label = "Keybindings"; action = "vogix input keys"; }
      { id = "remind"; icon = "󰀠"; label = "Remind me in 10m…"; action = "vogix desktop remind add 'Reminder' --in 10m"; }
      { id = "theme"; icon = "󰏘"; label = "Theme…"; action = "vogix desktop launcher --mode theme"; }
      { id = "background"; icon = "󰸉"; label = "Next background"; action = "vogix desktop background next"; }
      { id = "dnd"; icon = "󰂛"; label = "Do not disturb"; action = "vogix desktop notify dnd toggle"; }
      { id = "agents"; icon = "󱚝"; label = "Claude usage…"; action = "vogix desktop panel agents"; }
      { id = "lock"; icon = "󰌾"; label = "Lock"; action = "vogix desktop lock"; }
      { id = "power"; icon = "󰐥"; label = "Power…"; action = "vogix desktop power"; }
    ];
  };

  power = {
    enable = true;
  };

  weather = {
    enable = true;
    location = "";
  };

  nightlight = {
    temperature = 4000;
  };

  # Idle stages in seconds; null disables a stage. Suspend is off by
  # default — a desktop that vanishes mid-thought is a host decision — and
  # so is the screensaver (the dim stage is the default idle cue).
  idle = {
    screensaver = null;
    dim = 300;
    lock = 600;
    screenOff = 660;
    suspend = null;
  };

  surfaces = {
    # Every FrameCell/SegmentedMeter/Sparkline resolves through this one
    # surface: positional segment colors, the unlit trough, the peak cap,
    # the hairline frame, the label/value text.
    meter = {
      low = "success";
      mid = "warning";
      high = "danger";
      unlit = { slot = "foreground_border"; alpha = 0.22; };
      cap = "foreground_comment";
      frame = { slot = "foreground_border"; alpha = 0.35; };
      label = "foreground_comment";
      value = "foreground_text";
    };
    bar = {
      background = { slot = "background"; alpha = 0.92; };
      foreground = "foreground_text";
      muted = "foreground_comment";
      accent = "active";
      border = "foreground_border";
      urgent = "danger";
      # The focused workspace pill: the one selection colour (SEL1p).
      selection = "selection";
    };
    popup = {
      background = { slot = "background_surface"; alpha = 0.98; };
      foreground = "foreground_text";
      muted = "foreground_comment";
      accent = "active";
      border = "foreground_border";
    };
    notification = {
      background = { slot = "background_surface"; alpha = 0.98; };
      foreground = "foreground_text";
      muted = "foreground_comment";
      accent = "active";
      # Flight Deck hairline — the resting frame is faint; a critical card
      # swaps it for a solid `urgent` frame at full strength.
      border = { slot = "foreground_border"; alpha = 0.35; };
      urgent = "danger";
    };
    osd = {
      background = { slot = "background_surface"; alpha = 0.95; };
      foreground = "foreground_text";
      accent = "active";
      muted = "foreground_comment";
    };
    polkit = {
      background = { slot = "background_surface"; alpha = 1.0; };
      foreground = "foreground_text";
      muted = "foreground_comment";
      accent = "active";
      border = "foreground_border";
      danger = "danger";
    };
    lock = {
      background = { slot = "background"; alpha = 1.0; };
      surface = { slot = "background_surface"; alpha = 0.98; };
      foreground = "foreground_text";
      muted = "foreground_comment";
      accent = "active";
      danger = "danger";
    };
    launcher = {
      background = { slot = "background_surface"; alpha = 0.98; };
      foreground = "foreground_text";
      muted = "foreground_comment";
      accent = "active";
      border = "foreground_border";
      selection = { slot = "background_selection"; alpha = 1.0; };
    };
    power = {
      background = { slot = "background_surface"; alpha = 0.98; };
      foreground = "foreground_text";
      muted = "foreground_comment";
      accent = "active";
      border = "foreground_border";
      selection = { slot = "background_selection"; alpha = 1.0; };
      danger = "danger";
    };
  };
}
