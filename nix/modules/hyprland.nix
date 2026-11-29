# Vogix Hyprland module
#
# Generates the full Hyprland appearance + behavior config.
# Uses mkDefault so mynixos or the user can override any setting.
#
# Branches on `wayland.windowManager.hyprland.configType`: the hyprlang
# projection emits legacy sections/bind strings; the Lua projection emits the
# HM Lua shapes (`settings.config` → `hl.config`, `settings.bind` elements →
# `hl.bind(keys, hl.dsp.*, opts)`, passthrough submaps → `submaps.<name>`).
# Same resolved configuration either way — only the rendering differs.
{ config
, options
, lib
, ...
}:

let
  inherit (lib) mkIf mkDefault mkAfter;

  cfg = config.programs.vogix;
  acfg = cfg.appearance;
  behaviorCfg = cfg.behavior;

  isLua = (config.wayland.windowManager.hyprland.configType or "hyprlang") == "lua";

  # The host's display baseline and the monitor rules it becomes (D1d).
  display = import ./desktop/display.nix { inherit lib; };

  # Import modules
  appearanceModule = import ./appearance { inherit lib; };
  behaviorModule = import ./behavior { inherit lib; };

  # Generate configs — hyprlang returns { settings, extraConfig }, Lua
  # returns { settings, submaps }
  appearance =
    if isLua
    then appearanceModule.mkHyprlandLuaConfig acfg
    else appearanceModule.mkHyprlandConfig acfg;
  behavior =
    if isLua
    then behaviorModule.mkHyprlandLuaConfig behaviorCfg
    else behaviorModule.mkHyprlandConfig behaviorCfg;

  # Apply mkDefault to all leaf values so mynixos/user can override. Lists
  # (bind, curve, animation, window_rule, …) are leaves — a whole list is
  # overridden or kept; the attrset trees (hl.config values) stay
  # per-key overridable.
  mkDefaultAttrs = attrs:
    lib.mapAttrsRecursive (_path: mkDefault) attrs;

  # Every name Hyprland's env sets also goes into the systemd user manager
  # (LD3u): an exec binding runs as a transient user unit, which gets the
  # manager's environment, not Hyprland's, so `exec, $TERMINAL` ran nothing.
  # The list comes from the env entries themselves, never a hand list. A Lua
  # entry is `{ _args = [ name value ]; }`, a hyprlang one "name,value".
  envName = entry:
    if lib.isAttrs entry
    then lib.head entry._args
    else lib.head (lib.splitString "," entry);
  envNames = map envName
    (lib.toList (config.wayland.windowManager.hyprland.settings.env or [ ]));

in
{
  config = lib.mkMerge [
    # Warn if vogix is enabled but Hyprland is not
    (mkIf (cfg.enable && !(config.wayland.windowManager.hyprland.enable or false)) {
      warnings = [
        "programs.vogix is enabled but wayland.windowManager.hyprland is not — appearance/behavior settings will not be applied"
      ];
    })

    (mkIf (cfg.enable && (config.wayland.windowManager.hyprland.enable or false)) {
      wayland.windowManager.hyprland = {
        settings = lib.mkMerge [
          (mkDefaultAttrs appearance.settings)
          (mkDefaultAttrs behavior.settings)
          # F4 P5 (decision 0239): a lock that dies while locked is never
          # replaced by another client; recovery is the text console.
          # Under the Lua provider config values live in `settings.config`
          # (hl.config); a top-level `misc` renders a stray hl.misc() call.
          (if isLua
          then { config.misc.allow_session_lock_restore = false; }
          else { misc.allow_session_lock_restore = false; })
        ];
        extraConfig = mkAfter (behavior.extraConfig or "");
        submaps = lib.mapAttrs (_: mkDefault) (behavior.submaps or { });
        # Home-manager's own names stay; a list option's definitions add up.
        systemd.variables =
          options.wayland.windowManager.hyprland.systemd.variables.default
          ++ envNames;
      };
    })

    # The host's display baseline becomes Hyprland's monitor rules, which the
    # display daemon snapshots after a reload as its Nix baseline (D1d).
    (mkIf
      (cfg.enable && (config.wayland.windowManager.hyprland.enable or false)
        && cfg.desktop.display.baseline.layout != { })
      {
        assertions = [{
          assertion = isLua;
          message = "programs.vogix.desktop.display.baseline needs wayland.windowManager.hyprland.configType = \"lua\"";
        }];
        wayland.windowManager.hyprland.settings.monitor = display.rules cfg.desktop.display.baseline;
      })
  ];
}
