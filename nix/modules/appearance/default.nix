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
      frameTop = px tokens.frame.top;
      frameBottom = px tokens.frame.bottom;
      frameSide = px tokens.frame.side;
      frameSidePadding = px tokens.frame.sidePadding;
      frameDock = px tokens.frame.dock;
      barDeckWidth = px tokens.frame.bar.deckWidth;
      barDeckEnd = px tokens.frame.bar.deckEnd;
      barRailHeight = px tokens.frame.bar.railHeight;
      barRailFoot = px tokens.frame.bar.railFoot;
      barDeckHeight = px tokens.frame.bar.deckHeight;
      barRailWidth = px tokens.frame.bar.railWidth;
      popupWidth = px tokens.frame.popup.width;
      popupHeight = px tokens.frame.popup.height;
      popupGap = px tokens.frame.popup.gap;
    };
  optionsModule = import ./options.nix { inherit lib; };
  luaLib = import ../lib/hypr-lua.nix { inherit lib; };
  inherit (luaLib) parseBezier parseAnimationRule;

  # Generate Hyprland config from appearance settings
  # Returns { settings, extraConfig } — same shape as behavior module
  # Liquid's layer rules (VDL14, under look liquid only): blur behind the frame,
  # its zones and the pop-ups, as Hyprland 0.57's layer rule effects (src/desktop/
  # rule/layerRule; hl.layer_rule in Lua). ignore_alpha keeps the blur to the drawn
  # glass, since the frame's layer covers the screen. Classic carries no rule.
  liquidLayers = import ./liquid-layers.nix;
  liquidNamespaces = liquidLayers.frame ++ liquidLayers.popups;
  namespaceMatch = ns: "^(${ns})$";
  isLiquid = acfg: (acfg.look or "classic") == "liquid";
  liquidLayerRules = {
    hyprlang = acfg: lib.optionalAttrs (isLiquid acfg) {
      layerrule = lib.concatMap
        (ns: [ "match:namespace ${namespaceMatch ns}, blur true" "match:namespace ${namespaceMatch ns}, ignore_alpha 0.01" ])
        liquidNamespaces;
    };
    lua = acfg: lib.optionalAttrs (isLiquid acfg) {
      layer_rule = map (ns: { name = ns; match.namespace = namespaceMatch ns; blur = true; ignore_alpha = 0.01; }) liquidNamespaces;
    };
  };
  # Liquid's type scale (VDL14; apps-desktop's desktop/Vogix/lib/type.js family "Inter").
  fontPackages = pkgs: [ pkgs.inter pkgs.jetbrains-mono ];
  # Hyprland's gaps for a look (LFX3). Hyprland insets every tile by gaps_in on each
  # inner side (src/layout/target/WindowTarget.cpp:200-203) and keeps the border
  # inside the tile (the Liquid gate), so border-to-border is 2 x gaps_in: under
  # liquid gaps_in is half the chrome's visible gap, and gaps_out the margin as is.
  # desktop.json's chrome (the frame) and
  # classic keep the chrome as it is.
  hyprGaps = acfg: resolved:
    if isLiquid acfg then {
      inner = resolved.gapInner / 2;
      outer = resolved.gapOuter;
    } else {
      inner = resolved.gapInner;
      outer = resolved.gapOuter;
    };
  mkHyprlandConfig = acfg:
    let resolved = resolveChrome acfg; in {
      settings = liquidLayerRules.hyprlang acfg // {
        animations = {
          enabled = acfg.animations.enable or defaults.animations.enable;
          bezier = acfg.animations.bezier or defaults.animations.bezier;
          animation = acfg.animations.rules or defaults.animations.rules;
        };

        general = {
          gaps_in = (hyprGaps acfg resolved).inner;
          gaps_out = (hyprGaps acfg resolved).outer;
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
      settings = liquidLayerRules.lua acfg // {
        curve = [ (parseBezier (acfg.animations.bezier or defaults.animations.bezier)) ];
        animation = map parseAnimationRule (acfg.animations.rules or defaults.animations.rules);

        config = {
          animations.enabled = acfg.animations.enable or defaults.animations.enable;

          general = {
            gaps_in = (hyprGaps acfg resolved).inner;
            gaps_out = (hyprGaps acfg resolved).outer;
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
  inherit optionsModule defaults chrome resolveChrome fontPackages mkHyprlandConfig mkHyprlandLuaConfig;
}
