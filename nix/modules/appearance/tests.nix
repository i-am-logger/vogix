# Appearance module tests
#
# Run with: nix eval --impure -f nix/modules/appearance/tests.nix --apply 'f: f {}'
# Returns: { passed = <count>; failed = []; } on success
# Throws on failure with details
{ pkgs ? import <nixpkgs> { }
, lib ? pkgs.lib
}:

let

  appModule = import ./. { inherit lib; };
  inherit (appModule) defaults mkHyprlandConfig;

  # Test helpers
  check = name: cond:
    if cond then { inherit name; passed = true; }
    else throw "FAILED: ${name}";

  assertEq = name: expected: actual:
    if expected == actual then { inherit name; passed = true; }
    else throw "FAILED: ${name} — expected ${toString expected}, got ${toString actual}";

  assertType = name: type: value:
    if builtins.typeOf value == type then { inherit name; passed = true; }
    else throw "FAILED: ${name} — expected type ${type}, got ${builtins.typeOf value}";

  # ── Test data ──
  hyprConfig = mkHyprlandConfig defaults;

  # Custom overrides for testing
  customConfig = defaults // {
    animations = defaults.animations // { enable = false; };
    decoration = defaults.decoration // { rounding = 16; activeOpacity = 0.8; };
    blur = defaults.blur // { enable = false; size = 12; };
    gaps = { inner = 20; outer = 15; };
    borderSize = 5;
    group = defaults.group // { fontSize = 32; };
  };
  customHyprConfig = mkHyprlandConfig customConfig;

  # ── Tests ──

  # CH1: the chrome tokens are the only source of the window radius, gaps and
  # focus border. A planted token set must reach Hyprland; an explicit
  # appearance option still wins, exactly.
  planted = import ./. {
    inherit lib;
    chrome = {
      window.radius = { px = 13; };
      gap.inner = { px = 4; };
      gap.outer = { px = 6; };
      border.focus = { px = 2; };
    };
  };
  fromTokens = (planted.mkHyprlandConfig { }).settings;
  overridden = (planted.mkHyprlandConfig { gaps.inner = 1; borderSize = 5; }).settings;

  # VDL5: the look is a closed set, classic or liquid, classic by default.
  lookOption = (import ./options.nix { inherit lib; }).look or { };

  # VDL5: each look's window chrome, from one resolver (an explicit option wins).
  resolve = appModule.resolveChrome or (_: { });
  classicChrome = resolve { look = "classic"; };
  liquidChrome = resolve { look = "liquid"; };
  liquidOwn = resolve { look = "liquid"; gaps.outer = 5; };

  # VDL14: Liquid's layer rules (blur behind the frame, zones and pop-ups) and its
  # fonts, under look liquid only; classic carries no rule at all.
  liquidHypr = (mkHyprlandConfig { look = "liquid"; }).settings;
  classicHypr = (mkHyprlandConfig { look = "classic"; }).settings;
  liquidLua = (appModule.mkHyprlandLuaConfig { look = "liquid"; }).settings;

  # LFX3: Hyprland insets each tile by gaps_in on every inner side and keeps the
  # border inside the tile (the Liquid gate, 0a38140), so border-to-border is
  # 2 x gaps_in: liquid's 16 px (concept.html:369) wants 8, and gaps_out 0 keeps the rim on the reserved edge; desktop.json's chrome and
  # classic stay as they are.
  liquidGeneral = (mkHyprlandConfig { look = "liquid"; }).settings.general;
  liquidLuaGeneral = (appModule.mkHyprlandLuaConfig { look = "liquid"; }).settings.config.general;
  classicGeneral = (mkHyprlandConfig { look = "classic"; }).settings.general;

  # LFX17: the Liquid frame's columns, the same in every look (the architect).
  tests = [
    (check "LFX17: the frame's columns are 60, 76, 132 and 16" (lib.all (look: let c = resolve { inherit look; }; in (c.frameTop or 0) == 60 && (c.frameBottom or 0) == 76 && (c.frameSide or 0) == 132 && (c.frameSidePadding or 0) == 16) [ "classic" "liquid" ]))
    (check "FV4: the side dock is 400 in both looks" (lib.all (look: (resolve { inherit look; }).frameDock or 0 == 400) [ "classic" "liquid" ]))
    (check "FV17, FV21: the bar form's figures in both looks" (lib.all (look: let c = resolve { inherit look; }; in (c.barDeckWidth or 0) == 400 && (c.barDeckEnd or 0) == 70 && (c.barRailHeight or 0) == 170 && (c.barRailFoot or 0) == 6 && (c.barDeckHeight or 0) == 62 && (c.barRailWidth or 0) == 92 && !(c ? barInset)) [ "classic" "liquid" ]))
    (assertEq "LFX3: liquid gaps_in leaves 16 px between borders" 8 liquidGeneral.gaps_in)
    (assertEq "LFX3: liquid gaps_out keeps the rim on the reserved edge" 0 liquidGeneral.gaps_out)
    (assertEq "LFX3: the Lua projection agrees (gaps_in)" 8 liquidLuaGeneral.gaps_in)
    (check "LFX3: classic Hyprland gaps unchanged (10, 10)" (classicGeneral.gaps_in == 10 && classicGeneral.gaps_out == 10))
    (check "LFX3: liquid's desktop.json chrome unchanged (16, 0)" (liquidChrome.gapInner == 16 && liquidChrome.gapOuter == 0))
    (check "VDL14: liquid blurs behind the frame (hyprlang)" (lib.elem "match:namespace ^(vogix-liquid-frame)$, blur true" (liquidHypr.layerrule or [ ])))
    (check "VDL14: liquid blurs behind the frame (Lua)" (builtins.any (r: (r.match.namespace or "") == "^(vogix-liquid-frame)$" && (r.blur or false)) (liquidLua.layer_rule or [ ])))
    # VDL12: the pop-ups are glass over the same blur.
    (check "VDL12: liquid blurs behind the panel pop-up (hyprlang)" (lib.elem "match:namespace ^(vogix-liquid-popup-panel)$, blur true" (liquidHypr.layerrule or [ ])))
    (check "VDL12: liquid blurs behind the notification cards (Lua)" (builtins.any (r: (r.match.namespace or "") == "^(vogix-liquid-popup-notifications)$" && (r.blur or false)) (liquidLua.layer_rule or [ ])))
    (check "VDL14: classic carries no layer rule" (!(classicHypr ? layerrule)))
    (check "VDL14: liquid's fonts include Inter" (builtins.any (p: (p.pname or "") == "inter") ((appModule.fontPackages or (_: [ ])) pkgs)))
    (check "LFX22: liquid's fonts include JetBrains Mono" (builtins.any (p: (p.pname or "") == "jetbrains-mono") ((appModule.fontPackages or (_: [ ])) pkgs)))
    (check "VDL5: classic is unchanged (8, 10, 10, 3)" (builtins.intersectAttrs { radius = 0; gapInner = 0; gapOuter = 0; focusBorder = 0; } classicChrome == { radius = 8; gapInner = 10; gapOuter = 10; focusBorder = 3; }))
    (check "VDL5: liquid meets the frame (16, 16, 0, 3)" (builtins.intersectAttrs { radius = 0; gapInner = 0; gapOuter = 0; focusBorder = 0; } liquidChrome == { radius = 16; gapInner = 16; gapOuter = 0; focusBorder = 3; }))
    (assertEq "VDL5: an explicit gaps.outer wins under liquid" 5 (liquidOwn.gapOuter or (-1)))
    (assertEq "VDL5: look defaults to classic" "classic" (lookOption.default or ""))
    (check "VDL5: look accepts liquid" ((lookOption.type or lib.types.str).check "liquid" && lookOption ? type))
    (check "VDL5: look refuses anything else" (lookOption ? type && !(lookOption.type.check "glass")))
    (assertEq "CH1: rounding is the window.radius token" 13 fromTokens.decoration.rounding)
    (assertEq "CH1: gaps_in is the gap.inner token" 4 fromTokens.general.gaps_in)
    (assertEq "CH1: gaps_out is the gap.outer token" 6 fromTokens.general.gaps_out)
    (assertEq "CH1: border_size is the border.focus token" 2 fromTokens.general.border_size)
    (assertEq "CH1: an explicit gaps.inner wins exactly" 1 overridden.general.gaps_in)
    (assertEq "CH1: an explicit borderSize wins exactly" 5 overridden.general.border_size)
    # === Defaults structure ===
    (check "defaults has animations" (defaults ? animations))
    (check "defaults has decoration" (defaults ? decoration))
    (check "defaults has blur" (defaults ? blur))
    (check "chrome has gap" (appModule.chrome ? gap))
    (check "chrome has border.focus" (appModule.chrome.border.focus ? px))
    (check "defaults has group" (defaults ? group))

    (check "defaults.animations has enable" (defaults.animations ? enable))
    (check "defaults.animations has bezier" (defaults.animations ? bezier))
    (check "defaults.animations has rules" (defaults.animations ? rules))

    (check "defaults.decoration has activeOpacity" (defaults.decoration ? activeOpacity))
    (check "defaults.decoration has inactiveOpacity" (defaults.decoration ? inactiveOpacity))
    (check "chrome has window.radius" (appModule.chrome.window.radius ? px))
    (check "defaults.decoration has dimInactive" (defaults.decoration ? dimInactive))
    (check "defaults.decoration has dimStrength" (defaults.decoration ? dimStrength))

    (check "defaults.blur has enable" (defaults.blur ? enable))
    (check "defaults.blur has size" (defaults.blur ? size))
    (check "defaults.blur has brightness" (defaults.blur ? brightness))

    (check "chrome has gap.inner" (appModule.chrome.gap.inner ? px))
    (check "chrome has gap.outer" (appModule.chrome.gap.outer ? px))

    (check "defaults.group has fontFamily" (defaults.group ? fontFamily))
    (check "defaults.group has fontSize" (defaults.group ? fontSize))
    (check "defaults.group has height" (defaults.group ? height))
    (check "defaults.group has indicatorHeight" (defaults.group ? indicatorHeight))

    # === Default values ===
    (check "animations enabled by default" defaults.animations.enable)
    (check "blur enabled by default" defaults.blur.enable)
    (check "dim inactive by default" defaults.decoration.dimInactive)
    (assertEq "border size is 3" 3 appModule.chrome.border.focus.px)
    (assertEq "gaps inner is 10" 10 appModule.chrome.gap.inner.px)
    (assertEq "gaps outer is 10" 10 appModule.chrome.gap.outer.px)
    (assertEq "blur size is 3" 3 defaults.blur.size)
    (assertEq "rounding is 8" 8 appModule.chrome.window.radius.px)

    # === Hyprland generator output shape ===
    (check "hyprConfig has settings" (hyprConfig ? settings))
    (check "hyprConfig has extraConfig" (hyprConfig ? extraConfig))
    (assertType "extraConfig is string" "string" hyprConfig.extraConfig)

    (check "settings has animations" (hyprConfig.settings ? animations))
    (check "settings has general" (hyprConfig.settings ? general))
    (check "settings has decoration" (hyprConfig.settings ? decoration))
    (check "settings has group" (hyprConfig.settings ? group))

    # === Hyprland settings values (from defaults) ===
    (check "animations.enabled is true" hyprConfig.settings.animations.enabled)
    (assertEq "general.gaps_in" 10 hyprConfig.settings.general.gaps_in)
    (assertEq "general.gaps_out" 10 hyprConfig.settings.general.gaps_out)
    (assertEq "general.border_size" 3 hyprConfig.settings.general.border_size)
    (assertEq "decoration.rounding" 8 hyprConfig.settings.decoration.rounding)
    (check "decoration.dim_inactive" hyprConfig.settings.decoration.dim_inactive)
    (check "blur.enabled" hyprConfig.settings.decoration.blur.enabled)
    (assertEq "blur.size" 3 hyprConfig.settings.decoration.blur.size)

    # === Animation rules ===
    (check "has animation rules"
      (builtins.length hyprConfig.settings.animations.animation > 0))
    (check "has specialWorkspace animation"
      (builtins.any (r: lib.hasInfix "specialWorkspace" r) hyprConfig.settings.animations.animation))
    (check "has windows animation"
      (builtins.any (r: lib.hasPrefix "windows," r) hyprConfig.settings.animations.animation))
    (check "has fade animation"
      (builtins.any (r: lib.hasPrefix "fade," r) hyprConfig.settings.animations.animation))

    # === Custom overrides propagate ===
    (check "custom: animations disabled" (!customHyprConfig.settings.animations.enabled))
    (assertEq "custom: rounding is 16" 16 customHyprConfig.settings.decoration.rounding)
    (assertEq "custom: gaps_in is 20" 20 customHyprConfig.settings.general.gaps_in)
    (assertEq "custom: gaps_out is 15" 15 customHyprConfig.settings.general.gaps_out)
    (assertEq "custom: border_size is 5" 5 customHyprConfig.settings.general.border_size)
    (check "custom: blur disabled" (!customHyprConfig.settings.decoration.blur.enabled))
    (assertEq "custom: blur size is 12" 12 customHyprConfig.settings.decoration.blur.size)
    (assertEq "custom: group font_size is 32" 32 customHyprConfig.settings.group.groupbar.font_size)

    # === Group bar ===
    (check "groupbar has font_family" (hyprConfig.settings.group.groupbar ? font_family))
    (check "groupbar has font_size" (hyprConfig.settings.group.groupbar ? font_size))
    (check "groupbar has height" (hyprConfig.settings.group.groupbar ? height))
    (check "groupbar has indicator_height" (hyprConfig.settings.group.groupbar ? indicator_height))
  ];

  # ══════════════════════════════════════════════
  # Property-based tests
  # ══════════════════════════════════════════════

  propertyTests =
    # ── P1: All opacity values in [0.0..1.0] ──
    (
      let
        opacityValues = [
          { name = "activeOpacity"; value = defaults.decoration.activeOpacity; }
          { name = "inactiveOpacity"; value = defaults.decoration.inactiveOpacity; }
          { name = "fullscreenOpacity"; value = defaults.decoration.fullscreenOpacity; }
          { name = "dimStrength"; value = defaults.decoration.dimStrength; }
        ];
      in
      map
        (o:
          check "P1: ${o.name} in [0.0..1.0] (${toString o.value})"
            (o.value >= 0.0 && o.value <= 1.0)
        )
        opacityValues
    )

    # ── P2: All integer values are positive ──
    ++ (
      let
        intValues = [
          { name = "gaps.inner"; value = appModule.chrome.gap.inner.px; }
          { name = "gaps.outer"; value = appModule.chrome.gap.outer.px; }
          { name = "borderSize"; value = appModule.chrome.border.focus.px; }
          { name = "blur.size"; value = defaults.blur.size; }
          { name = "decoration.rounding"; value = appModule.chrome.window.radius.px; }
          { name = "group.fontSize"; value = defaults.group.fontSize; }
          { name = "group.height"; value = defaults.group.height; }
          { name = "group.indicatorHeight"; value = defaults.group.indicatorHeight; }
        ];
      in
      map
        (i:
          check "P2: ${i.name} >= 0 (${toString i.value})"
            (i.value >= 0)
        )
        intValues
    )

    # ── P3: Animation rules are well-formed (name, onoff, speed, curve [,style]) ──
    ++ (map
      (rule:
        let
          parts = lib.splitString ", " rule;
          numParts = builtins.length parts;
        in
        check "P3: animation rule '${builtins.head parts}' has 4-5 parts (has ${toString numParts})"
          (numParts >= 4 && numParts <= 5)
      )
      defaults.animations.rules)

    # ── P4: Bezier curve has 4 control points ──
    ++ [
      (
        let
          parts = lib.splitString ", " defaults.animations.bezier;
        in
        check "P4: bezier has name + 4 control points (${toString (builtins.length parts)} parts)"
          (builtins.length parts == 5)
      )
    ]

    # ── P5: Blur brightness in valid range ──
    ++ [
      (check "P5: blur.brightness in [0.0..2.0]"
        (defaults.blur.brightness >= 0.0 && defaults.blur.brightness <= 2.0))
    ]

    # ── P6: Generator output is complete — every defaults key maps to a settings key ──
    ++ [
      (check "P6: settings.general has gaps_in" (hyprConfig.settings.general ? gaps_in))
      (check "P6: settings.general has gaps_out" (hyprConfig.settings.general ? gaps_out))
      (check "P6: settings.general has border_size" (hyprConfig.settings.general ? border_size))
      (check "P6: settings.decoration has active_opacity" (hyprConfig.settings.decoration ? active_opacity))
      (check "P6: settings.decoration has inactive_opacity" (hyprConfig.settings.decoration ? inactive_opacity))
      (check "P6: settings.decoration has fullscreen_opacity" (hyprConfig.settings.decoration ? fullscreen_opacity))
      (check "P6: settings.decoration has rounding" (hyprConfig.settings.decoration ? rounding))
      (check "P6: settings.decoration has dim_inactive" (hyprConfig.settings.decoration ? dim_inactive))
      (check "P6: settings.decoration has dim_strength" (hyprConfig.settings.decoration ? dim_strength))
      (check "P6: settings.decoration.blur has enabled" (hyprConfig.settings.decoration.blur ? enabled))
      (check "P6: settings.decoration.blur has size" (hyprConfig.settings.decoration.blur ? size))
      (check "P6: settings.decoration.blur has brightness" (hyprConfig.settings.decoration.blur ? brightness))
      (check "P6: settings.animations has enabled" (hyprConfig.settings.animations ? enabled))
      (check "P6: settings.animations has bezier" (hyprConfig.settings.animations ? bezier))
      (check "P6: settings.animations has animation" (hyprConfig.settings.animations ? animation))
      (check "P6: settings.group.groupbar has font_family" (hyprConfig.settings.group.groupbar ? font_family))
      (check "P6: settings.group.groupbar has font_size" (hyprConfig.settings.group.groupbar ? font_size))
      (check "P6: settings.group.groupbar has height" (hyprConfig.settings.group.groupbar ? height))
      (check "P6: settings.group.groupbar has indicator_height" (hyprConfig.settings.group.groupbar ? indicator_height))
    ]

    # ── P7: API consistency — mkHyprlandConfig returns same shape as behavior module ──
    ++ [
      (check "P7: return shape has settings" (hyprConfig ? settings))
      (check "P7: return shape has extraConfig" (hyprConfig ? extraConfig))
      (assertType "P7: settings is attrset" "set" hyprConfig.settings)
      (assertType "P7: extraConfig is string" "string" hyprConfig.extraConfig)
    ];

  allTests = tests ++ propertyTests;
  # FORCE every assertion: a failing check/assertEq THROWS, so deepSeq makes the
  # eval fail loudly. (The old `map (t: t)` + `length` only counted unforced
  # thunks — it never actually evaluated an assertion, so it always "passed".)
  passed = builtins.deepSeq allTests (builtins.length allTests);

in
{
  inherit passed;
  failed = [ ];
  summary = "${toString passed} tests passed";
}
