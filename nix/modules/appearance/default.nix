# Vogix appearance module
#
# Generates Hyprland appearance settings from programs.vogix.appearance.*
# Consumed by the home-manager module.
{ lib, chrome ? import ./chrome.nix }:

let
  defaults = import ./defaults.nix { };
  # A chrome token in Hyprland's logical px (chrome.nix types each by its unit).
  px = token: token.px or (throw "appearance: chrome token ${builtins.toJSON token} has no px");
  # The window chrome a look draws (VDL5): its tokens, and an explicit option wins
  # exactly. Hyprland and desktop.json's chrome both read this, so the shell's frame
  # (FrameGeometry) and the windows share one source.
  chromeFor = look: if look == "liquid" then lib.recursiveUpdate (removeAttrs chrome [ "liquid" ]) chrome.liquid else chrome;
  resolveChrome = acfg:
    let
      tokens = chromeFor (acfg.look or "classic");
      pick = value: token: if value == null then px token else value;
    in
    {
      radius = pick (acfg.decoration.rounding or null) tokens.window.radius;
      gapInner = pick (acfg.gaps.inner or null) tokens.gap.inner;
      gapOuter = pick (acfg.gaps.outer or null) tokens.gap.outer;
      focusBorder = pick (acfg.borderSize or null) tokens.border.focus;
    };
  optionsModule = import ./options.nix { inherit lib; };
  luaLib = import ../lib/hypr-lua.nix { inherit lib; };
  inherit (luaLib) parseBezier parseAnimationRule;

  # Generate Hyprland config from appearance settings
  # Returns { settings, extraConfig } — same shape as behavior module
  mkHyprlandConfig = acfg:
    let resolved = resolveChrome acfg; in {
      settings = {
        animations = {
          enabled = acfg.animations.enable or defaults.animations.enable;
          bezier = acfg.animations.bezier or defaults.animations.bezier;
          animation = acfg.animations.rules or defaults.animations.rules;
        };

        general = {
          gaps_in = resolved.gapInner;
          gaps_out = resolved.gapOuter;
          border_size = resolved.focusBorder;
        };

        decoration = {
          active_opacity = acfg.decoration.activeOpacity or defaults.decoration.activeOpacity;
          inactive_opacity = acfg.decoration.inactiveOpacity or defaults.decoration.inactiveOpacity;
          fullscreen_opacity = acfg.decoration.fullscreenOpacity or defaults.decoration.fullscreenOpacity;
          rounding = resolved.radius;
          dim_inactive = acfg.decoration.dimInactive or defaults.decoration.dimInactive;
          dim_strength = acfg.decoration.dimStrength or defaults.decoration.dimStrength;

          blur = {
            enabled = acfg.blur.enable or defaults.blur.enable;
            size = acfg.blur.size or defaults.blur.size;
            brightness = acfg.blur.brightness or defaults.blur.brightness;
          };
        };

        group = {
          groupbar = {
            font_family = acfg.group.fontFamily or defaults.group.fontFamily;
            font_size = acfg.group.fontSize or defaults.group.fontSize;
            height = acfg.group.height or defaults.group.height;
            indicator_height = acfg.group.indicatorHeight or defaults.group.indicatorHeight;
          };
        };
      };

      extraConfig = "";
    };

  # The same appearance config projected onto the HM Lua shapes. The legacy
  # bezier/animation strings become `hl.curve` / `hl.animation` calls
  # (neither is an `hl.config` key); everything else stays a config value.
  # `curve` is in HM's default importantPrefixes, so every hl.curve renders
  # before any hl.animation — hl.animation hard-fails on an unknown bezier.
  mkHyprlandLuaConfig = acfg:
    let resolved = resolveChrome acfg; in {
      settings = {
        curve = [ (parseBezier (acfg.animations.bezier or defaults.animations.bezier)) ];
        animation = map parseAnimationRule (acfg.animations.rules or defaults.animations.rules);

        config = {
          animations.enabled = acfg.animations.enable or defaults.animations.enable;

          general = {
            gaps_in = resolved.gapInner;
            gaps_out = resolved.gapOuter;
            border_size = resolved.focusBorder;
          };

          decoration = {
            active_opacity = acfg.decoration.activeOpacity or defaults.decoration.activeOpacity;
            inactive_opacity = acfg.decoration.inactiveOpacity or defaults.decoration.inactiveOpacity;
            fullscreen_opacity = acfg.decoration.fullscreenOpacity or defaults.decoration.fullscreenOpacity;
            rounding = resolved.radius;
            dim_inactive = acfg.decoration.dimInactive or defaults.decoration.dimInactive;
            dim_strength = acfg.decoration.dimStrength or defaults.decoration.dimStrength;

            blur = {
              enabled = acfg.blur.enable or defaults.blur.enable;
              size = acfg.blur.size or defaults.blur.size;
              brightness = acfg.blur.brightness or defaults.blur.brightness;
            };
          };

          group.groupbar = {
            font_family = acfg.group.fontFamily or defaults.group.fontFamily;
            font_size = acfg.group.fontSize or defaults.group.fontSize;
            height = acfg.group.height or defaults.group.height;
            indicator_height = acfg.group.indicatorHeight or defaults.group.indicatorHeight;
          };
        };
      };
    };

in
{
  inherit optionsModule defaults chrome resolveChrome mkHyprlandConfig mkHyprlandLuaConfig;
}
