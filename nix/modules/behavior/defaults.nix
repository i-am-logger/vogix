# Vogix behavior defaults
#
# Two sub-domains:
#   keybindings: modKey, paradigm (selection), mouse, layers, terminalClasses
#   modes: app — the user's OVERLAY (launch/system/media); the paradigm WM-nav is
#          resolved by the engine, NOT encoded here.
#
# Philosophy:
#   - Keybindings are a flat catalog of interaction PARADIGMS (vim/emacs/mac/
#     windows/… + the house `vogix`), resolved by the input engine from the
#     `paradigm` selection. The paradigm provides the WM-navigation (focus / move
#     / resize / workspaces / window-state); the engine merges the user's own
#     OVERLAY (launch / system / media) on top. A paradigm is loaded ONCE and
#     every view (engine dispatch, `vogix input keys` help, the Hyprland fallback)
#     is materialized from it — nothing re-encodes the nav.
#   - `vogix` (the default) is the user's own layout: flat Super-combos, the
#     minimal Super+C/V copy/paste remap (`copy-paste`), no CapsLock. Its nav
#     lives in the engine (`src/input/catalog.rs::vogix_nav_preset`); only the
#     overlay below is authored in Nix (it uses keys praxis can't represent —
#     return/slash/print/XF86 — so it's the user's data, not the paradigm).
#
# The overlay binds also serve as the engine-off fallback (via the Hyprland
# generator): Super+Return (terminal) + the launcher are enough to recover and
# restart `vogix-input` if it ever fails to start.
_:

let
  # F12 system console: toggle the `console` Hyprland special workspace and lazily
  # launch a wezterm + tmux session in it. This is a plain exec (NOT an engine mode
  # switch) — the engine stays in `app`, which re-emits unbound keys, so typing
  # reaches tmux. Toggling again hides it; the `grep -q vogix-console ||` guard
  # avoids relaunching an already-running session.
  # `vogix hypr dispatch` speaks whichever IPC dialect the compositor runs
  # (legacy hyprlang or the Lua engine); a raw `hyprctl dispatch <legacy>`
  # here would break the moment the host flips to the Lua config. The
  # `hyprctl clients -j` query is dialect-agnostic and stays.
  consoleToggleAction = "exec, vogix hypr dispatch 'togglespecialworkspace, console'; hyprctl clients -j | grep -q vogix-console || wezterm start --class vogix-console -- tmux new-session -A -s console";
in
rec {
  # ── Input settings ──
  # Handedness and pointer acceleration are properties of the PERSON, not of a
  # theme system, so they default neutral here; a consumer (mynixos) wires them
  # from its per-user input options.
  input = {
    # Milliseconds a key must be held before auto-repeat starts. An ordinary
    # keypress runs 70-150ms, so a delay anywhere near that turns a
    # slower-than-usual press into a repeat and the character lands twice.
    # 600 is Hyprland's own default and clears the typing range.
    repeatDelay = 600;
    sensitivity = 0.0;
    naturalScroll = true;
    leftHanded = false;
    floatSwitchOverrideFocus = 2;
    numlockByDefault = false;
    # Two layouts, so the Alt+CapsLock group toggle (kbOptions below) and the
    # LANG cell's click have somewhere to go: with a single entry the cycle
    # is a no-op and the switch looks broken rather than unconfigured.
    kbLayout = "us,il";
    # Layout switching belongs to xkb, not to a compositor bind. A bind on a
    # CapsLock chord does not stop xkb ALSO toggling capitals, so
    # `super + capslock` cycled the layout AND latched caps -- the next
    # keystrokes arrived shifted. `caps:none` cures that only by removing
    # CapsLock altogether, which defeats the point: if the bare key did nothing
    # there would be no reason to prefix it. grp:alt_caps_toggle keeps both --
    # CapsLock alone still toggles capitals, Alt+CapsLock cycles the layout --
    # and needs no binding, so there is nothing left to double.
    kbOptions = "grp:alt_caps_toggle";
  };

  # ── Touchpad ──
  touchpad = {
    naturalScroll = true;
    disableWhileTyping = true;
    scrollFactor = 0.3;
  };

  # ── Layout ──
  layout = "dwindle";

  layouts = {
    dwindle = {
      # NOTE: no `pseudotile` here — Hyprland removed the `dwindle:pseudotile`
      # config option (gone as of 0.55). Pseudotiling is now only the `pseudo`
      # dispatcher (a keybind), so the toggle would error
      # ("config option <dwindle:pseudotile> does not exist").
      preserve_split = true;
      force_split = 2;
      smart_resizing = true;
      use_active_for_splits = true;
    };
    master = {
      orientation = "center";
      special_scale_factor = 0.5;
    };
  };

  # ── Misc ──
  misc = {
    fontFamily = "Fira Code Nerd Font";
    disableLogo = true;
    disableAutoreload = false;
    alwaysFollowOnDnd = true;
    layersHogKeyboardFocus = true;
    animateManualResizes = true;
    enableSwallow = false;
    focusOnActivate = true;
  };

  # ── Gestures ──
  gestures = { };

  # ── Keybindings ──
  keybindings = {
    modKey = "super";

    # Interaction-paradigm SELECTION. `vogix` = the house default (the user's own
    # WM-nav layout). The engine resolves this name into the paradigm's nav modes
    # + mode graph and merges the overlay below; the catalog lives in the engine
    # (`src/input/catalog.rs`), not here. `vogix`'s remap is `copy-paste`
    # (Super+C/V → Ctrl+C/V, terminal-aware), supplied by the engine.
    paradigm = "vogix";

    # Window classes treated as terminals for the context-aware copy/paste remap:
    # there Super+C/V → Ctrl+Shift+C/V (so native Ctrl+C still SIGINTs), vs plain
    # Ctrl+C/V in GUI apps. POSIX termios: bare Ctrl+C in a terminal = SIGINT.
    terminalClasses = [
      "kitty"
      "org.baud.terminal"
      "org.wezfurlong.wezterm"
      "wezterm"
      "vogix-console"
      "Alacritty"
      "foot"
      "org.gnome.Console"
      "xterm-256color"
    ];

    # Mouse: Super+drag move, Super+right-drag resize (Hyprland `bindm`).
    mouse = {
      moveWindow = {
        button = "mouse:272";
        action = "movewindow";
        description = "Move window with mouse";
      };
      resizeWindow = {
        button = "mouse:273";
        action = "resizewindow";
        description = "Resize window with mouse";
      };
    };

    # No interaction layers — CapsLock is just CapsLock (no dual-role mode trigger).
    layers = { };
  };

  # ── Mode graph ── a single flat `app` mode for the overlay. The paradigm's mode
  # graph (and any sub-modes) is resolved by the engine; this is just the root the
  # overlay binds attach to (and what the Hyprland generator reads for its root +
  # console rules).
  modeGraph = {
    root = "app";
    modes = {
      app = { parent = null; type = "normal"; };
    };
  };

  # The mode-visibility surface as DATA: each mode's border slot (one of
  # the 16 semantic keys — the engine resolves the hex from the CURRENT
  # theme at runtime) and the bar widget's label. Modes are NOT statuses:
  # navigation modes use neutral/accent slots, never warning/danger/notice
  # (those are reserved for real conditions). Covers every mode any
  # shipped paradigm can enter. Deliberately NOT inside `modes` — that
  # attrset carries binding overlays only (its shape is pinned by a test).
  # The root mode `app` is the focused window's border in the one selection
  # colour `selection`, active[-2], like the current workspace (spec 17, 40 C1a;
  # SEL1); `desktop` is told apart in `foreground_heading`
  # (designer-myoslabs, 2026-11-28).
  modeColors = {
    app = { slot = "selection"; label = "app"; };
    desktop = { slot = "foreground_heading"; label = "desktop"; };
    move = { slot = "link"; label = "move"; };
    resize = { slot = "highlight"; label = "resize"; };
    console = { slot = "foreground_comment"; label = "console"; };
    notification = { slot = "foreground_bright"; label = "notification"; };
  };

  # ── Modes ──
  modes = {

    # `app` holds ONLY the user's OVERLAY — launch / system / media bindings that
    # aren't the WM-navigation paradigm (and that use keys praxis can't express:
    # return/slash/print/XF86). The paradigm NAV (focus / move / resize /
    # workspaces / window-state) is resolved by the engine from
    # `keybindings.paradigm` and merged on top; it is NOT encoded here.
    app = {
      enter = null;
      exit = "escape";
      bindings = {
        # ── Launch ──
        terminal = { key = "super + return"; action = "exec, $TERMINAL"; description = "Terminal"; };
        browser = { key = "super + e"; action = "exec, $BROWSER"; description = "Browser"; };
        # Launcher + locker are environment choices, not vogix's — consume the
        # command from the environment (like $TERMINAL/$BROWSER above) instead of
        # hardcoding a tool. The host exports $LAUNCHER/$LOCKER; the `:-` fallback
        # keeps vogix usable standalone.
        launcher = { key = "super + space"; action = "exec, \${LAUNCHER:-vogix-launcher}"; description = "Launcher"; };
        colorPicker = { key = "super + shift + p"; action = "exec, hyprpicker -a"; description = "Colour picker"; };
        # No switchLayout binding: layout cycling is xkb's job, via
        # `input.kbOptions = "grp:alt_caps_toggle"`. A compositor bind on a
        # CapsLock chord cannot stop xkb toggling capitals as well, so it would
        # always latch caps alongside the switch.
        lockScreen = { key = "super + shift + x"; action = "exec, \${LOCKER:-vogix-lock}"; description = "Lock screen"; };
        powerMenu = { key = "super + escape"; action = "exec, vogix desktop power"; description = "Power menu"; };

        # ── Screenshots ──
        # --cursor is invalid with the `area` target in current grimblast.
        screenshotClip = { key = "print"; action = "exec, grimblast --notify copy area"; description = "Screenshot → clipboard"; };
        screenshotEdit = { key = "shift + print"; action = "exec, grimblast save area - | swappy -f -"; description = "Screenshot → editor"; };

        # ── Gaps ──
        # `vogix hypr keyword` writes both values in one dialect-correct IPC
        # round trip (keyword batch on hyprlang, one eval on the Lua engine).
        gapsOn = { key = "super + shift + g"; action = "exec, vogix hypr keyword general:gaps_out 5 general:gaps_in 6"; description = "Gaps on"; };
        gapsOff = { key = "super + g"; action = "exec, vogix hypr keyword general:gaps_out 0 general:gaps_in 0"; description = "Gaps off"; };

        # ── System (console, notifications, undo, help) ──
        console = { key = "F12"; action = consoleToggleAction; description = "Toggle system console"; };
        # The shell's own notification server (mako is gone from the fleet).
        dismissNotification = { key = "super + d"; action = "exec, vogix desktop notify dismiss"; description = "Dismiss notification"; };
        dismissAll = { key = "super + shift + d"; action = "exec, vogix desktop notify dismiss --all"; description = "Dismiss all notifications"; };
        dndToggle = { key = "super + ctrl + d"; action = "exec, vogix desktop notify dnd toggle"; description = "Toggle do-not-disturb"; };
        undoSession = { key = "super + z"; action = "exec, vogix session undo"; description = "Undo last window change"; };
        controlCentre = { key = "super + comma"; action = "exec, vogix desktop panel control"; description = "Control centre"; };
        # Help is now an ENGINE view: it reads the resolved schema (paradigm nav +
        # this overlay) and renders it — replacing the build-time Nix help scripts.
        help = { key = "super + slash"; action = "exec, vogix input keys"; description = "Show keybindings"; };
        notificationMode = { key = "super + n"; action = "submap, notification"; description = "Notification actions"; };

        # ── Audio / brightness / media (XF86) ──
        volumeUp = { key = "XF86AudioRaiseVolume"; action = "exec, pamixer -i 5"; description = "Volume up"; };
        volumeDown = { key = "XF86AudioLowerVolume"; action = "exec, pamixer -d 5"; description = "Volume down"; };
        volumeMute = { key = "XF86AudioMute"; action = "exec, pamixer -t"; description = "Toggle mute"; };
        micMute = { key = "XF86AudioMicMute"; action = "exec, pamixer --default-source -t"; description = "Toggle mic"; };
        # `light` is not installed on this host; `brightnessctl` is.
        brightnessUp = { key = "XF86MonBrightnessUp"; action = "exec, brightnessctl set 5%+"; description = "Brighter"; };
        brightnessDown = { key = "XF86MonBrightnessDown"; action = "exec, brightnessctl set 5%-"; description = "Dimmer"; };
        mediaPlay = { key = "XF86AudioPlay"; action = "exec, playerctl play-pause"; description = "Play/pause"; };
        mediaNext = { key = "XF86AudioNext"; action = "exec, playerctl next"; description = "Next track"; };
        mediaPrev = { key = "XF86AudioPrev"; action = "exec, playerctl previous"; description = "Previous track"; };
      };
    };

    # The notification mode (decisions/0229): super + n enters it; 1, 2 and 3 run
    # the newest card's first, second and third action, d dismisses it, escape
    # leaves. Each action returns to app. The engine joins it to every paradigm.
    notification = {
      enter = null;
      exit = "escape";
      bindings = {
        first = { key = "1"; action = "exec, vogix desktop notify action first"; exitAfter = true; description = "First action"; };
        second = { key = "2"; action = "exec, vogix desktop notify action second"; exitAfter = true; description = "Second action"; };
        third = { key = "3"; action = "exec, vogix desktop notify action third"; exitAfter = true; description = "Third action"; };
        dismiss = { key = "d"; action = "exec, vogix desktop notify dismiss"; exitAfter = true; description = "Dismiss"; };
      };
    };
  };
}
