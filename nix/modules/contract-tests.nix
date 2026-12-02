# theme.json contract tests
#
# Pins the vogix-desktop generator (nix/modules/applications/vogix-desktop.nix)
# — the desktop shell's color contract — at the byte level:
#
# - the vogix16 branch's output equals the GOLDEN line that
#   src/template/tests.rs::theme_json_template_matches_nix_generator_bytes
#   also pins the Tera template to, and that
#   praxis_semantics_render_the_nix_golden_line renders from praxis's
#   semantic mapping, so the Nix tables and praxis agree on every key and
#   slot (checks.templates compares the two render layers on real themes
#   of every scheme);
# - every scheme branch yields valid JSON carrying all 16 praxis semantic
#   keys and all 16 palette slots;
# - the per-scheme semantic tables map the slots lib/vogix16.nix documents;
# - the GTK and Qt generators (gtk-3.0, gtk-4.0, qt6ct, qt5ct) put each role
#   where the toolkit reads it, gtk-4.0 carrying both polarities (#148).
#
# Run with: nix eval --impure -f nix/modules/contract-tests.nix --apply 'f: f {}'
{ pkgs ? import <nixpkgs> { }
, lib ? pkgs.lib
}:

let
  gen = import ./applications/vogix-desktop.nix { inherit lib; };
  v16 = import ./lib/vogix16.nix { inherit lib; };

  check = name: cond:
    if cond then { inherit name; passed = true; }
    else throw "FAILED: ${name}";

  assertEq = name: expected: actual:
    if expected == actual then { inherit name; passed = true; }
    else throw "FAILED: ${name} — expected ${toString expected}, got ${toString actual}";

  # ── Fixtures ──
  # base00..base0F = #101010..#1f1f1f — every slot value distinct and
  # slot-traceable. Identical to the Rust golden test's fixture.
  hexAt = i:
    let b = lib.toLower (lib.toHexString (16 + i));
    in "#${b}${b}${b}";
  rawBase = lib.listToAttrs (lib.imap0 (i: s: lib.nameValuePair s (hexAt i)) v16.baseSlots);

  mkMeta = scheme: {
    theme = "goldtest";
    variant = "night";
    inherit scheme;
    polarity = "dark";
  };

  vogix16Json = gen.contractSchemes.vogix16 {
    # As the real feeds pass it (generators.nix): praxis's 16 and the derived keys.
    colors = v16.semanticColors rawBase // v16.derivedSemanticColors rawBase;
    meta = mkMeta "vogix16";
  };
  base16Json = gen.contractSchemes.base16 { colors = rawBase; meta = mkMeta "base16"; };

  ansiColors = lib.listToAttrs
    (builtins.genList
      (i: lib.nameValuePair "color${lib.fixedWidthNumber 2 i}" (hexAt i))
      16) // {
    background = "#010101";
    foreground = "#020202";
    cursor_bg = "#030303";
    cursor_fg = "#040404";
    selection_bg = "#050505";
    selection_fg = "#060606";
  };
  ansi16Json = gen.contractSchemes.ansi16 { colors = ansiColors; meta = mkMeta "ansi16"; };

  parsed = builtins.mapAttrs (_: builtins.fromJSON) {
    vogix16 = vogix16Json;
    base16 = base16Json;
    ansi16 = ansi16Json;
  };

  # The golden line — the SAME string the Rust template test pins (without
  # the trailing newline the file layer adds on both sides).
  golden = ''{"backgrounds":[],"levels":{"active":["#101010","#111111","#121212","#141414","#151515","#161616","#171717","#181818","#1a1a1a","#1b1b1b","#1c1c1c","#222222","#282828","#2f2f2f","#353535","#3c3c3c","#434343","#4a4a4a","#515151","#585858","#5f5f5f"],"background":["#020202","#030303","#040404","#050505","#060606","#070707","#090909","#0a0a0a","#0c0c0c","#0e0e0e","#101010","#101010","#111111","#111111","#111111","#111111","#121212","#121212","#121212","#131313","#131313"],"danger":["#101010","#111111","#121212","#131313","#141414","#151515","#171717","#181818","#191919","#1a1a1a","#1b1b1b","#212121","#272727","#2e2e2e","#343434","#3b3b3b","#424242","#494949","#505050","#575757","#5e5e5e"],"foreground":["#101010","#101010","#111111","#111111","#121212","#121212","#131313","#131313","#141414","#141414","#151515","#151515","#151515","#161616","#161616","#161616","#161616","#161616","#171717","#171717","#171717"],"highlight":["#101010","#111111","#131313","#141414","#151515","#171717","#181818","#1a1a1a","#1b1b1b","#1d1d1d","#1e1e1e","#242424","#2a2a2a","#313131","#373737","#3e3e3e","#444444","#4b4b4b","#525252","#595959","#606060"],"link":["#101010","#111111","#131313","#141414","#151515","#161616","#181818","#191919","#1a1a1a","#1c1c1c","#1d1d1d","#232323","#292929","#2f2f2f","#363636","#3d3d3d","#434343","#4a4a4a","#515151","#585858","#5f5f5f"],"steps":10,"success":["#101010","#111111","#121212","#121212","#131313","#141414","#151515","#161616","#161616","#171717","#181818","#1e1e1e","#242424","#2b2b2b","#313131","#383838","#3f3f3f","#464646","#4d4d4d","#545454","#5b5b5b"],"warning":["#101010","#111111","#121212","#131313","#141414","#141414","#151515","#161616","#171717","#181818","#191919","#1f1f1f","#252525","#2c2c2c","#323232","#393939","#404040","#474747","#4e4e4e","#555555","#5c5c5c"]},"palette":{"base00":"#101010","base01":"#111111","base02":"#121212","base03":"#131313","base04":"#141414","base05":"#151515","base06":"#161616","base07":"#171717","base08":"#181818","base09":"#191919","base0A":"#1a1a1a","base0B":"#1b1b1b","base0C":"#1c1c1c","base0D":"#1d1d1d","base0E":"#1e1e1e","base0F":"#1f1f1f"},"polarity":"dark","schema":1,"scheme":"vogix16","semantic":{"active":"#1c1c1c","background":"#101010","background_border":"#111111","background_selection":"#121212","background_surface":"#111111","danger":"#1b1b1b","foreground_border":"#141414","foreground_bright":"#171717","foreground_comment":"#131313","foreground_heading":"#161616","foreground_minus_3":"#131313","foreground_minus_5":"#121212","foreground_text":"#151515","highlight":"#1e1e1e","link":"#1d1d1d","notice":"#1a1a1a","selection":"#1c1c1c","special":"#1f1f1f","success":"#181818","warning":"#191919","warning_minus_4":"#151515"},"theme":"goldtest","variant":"night"}'';

  perScheme = name: doc: [
    (check "${name}: valid JSON with schema 1" (doc.schema == 1))
    (check "${name}: praxis's 16 semantic keys and vogix's derived ones, exactly"
      (builtins.attrNames doc.semantic == v16.semanticKeys))
    (check "${name}: all 16 palette slots, exactly"
      (builtins.attrNames doc.palette == v16.baseSlots))
    (check "${name}: backgrounds present and empty (the set is backgrounds.json)"
      (doc.backgrounds == [ ]))
    (assertEq "${name}: identity carried" "goldtest" doc.theme)
    (assertEq "${name}: polarity carried" "dark" doc.polarity)
    # every scale's levels, and the Gate's three keys are their entries (0247 A)
    (check "${name}: levels for the 8 scales at ±10, 21 each"
      (doc.levels.steps == 10 && builtins.all (scale: builtins.length doc.levels.${scale} == 21)
        [ "active" "background" "danger" "foreground" "highlight" "link" "success" "warning" ]))
    (check "${name}: the PE2k keys equal their levels entries"
      (doc.semantic.foreground_minus_5 == builtins.elemAt doc.levels.foreground 5
        && doc.semantic.foreground_minus_3 == builtins.elemAt doc.levels.foreground 7
        && doc.semantic.warning_minus_4 == builtins.elemAt doc.levels.warning 6
        && doc.semantic.background_border == builtins.elemAt doc.levels.background 13))
    # OUT2: the colour lives once, in Rust's design-system table; Nix computes no
    # background_border for any scheme (the catppuccin-latte drift).
    (check "${name}: Nix computes no background_border"
      (
        let flat = lib.genAttrs v16.baseSlots (_: "#808080"); in
        !(v16.semanticFromBase16 flat ? background_border) && !(v16.derivedSemanticColors flat ? background_border)
      ))
  ];


  # ── Application generators: GTK and Qt (#148) ──
  # Each check reads the generator's OUTPUT, so a missing module yields ""
  # and the check fails on its own assertion, not on an import error.
  apps = (import ./lib/applications.nix { inherit lib; }).appGenerators;
  color = import ./lib/color.nix { inherit lib; };
  # A second, distinct ramp for the light polarity: #a0a0a0..#afafaf.
  lightAt = i:
    let b = lib.toLower (lib.toHexString (160 + i));
    in "#${b}${b}${b}";
  lightBase = lib.listToAttrs (lib.imap0 (i: s: lib.nameValuePair s (lightAt i)) v16.baseSlots);
  darkColors = v16.semanticColors rawBase;
  lightColors = v16.semanticColors lightBase;
  render = app: args:
    if apps ? ${app} then apps.${app}.schemes.vogix16 args else "";
  gtk4Css = render "gtk-4.0" {
    colors = darkColors;
    meta = mkMeta "vogix16";
    palettes = { dark = darkColors; light = lightColors; };
  };
  gtk4Blocks = lib.splitString "@media (prefers-color-scheme: light)" gtk4Css;
  gtk4Dark = builtins.head gtk4Blocks;
  gtk4Light = lib.last gtk4Blocks;
  gtk3Css = render "gtk-3.0" darkColors;
  qtColors = render "qt6ct" darkColors;
  qtRole = line: i:
    let
      row = lib.findFirst (l: lib.hasPrefix "${line}=" l) "" (lib.splitString "\n" qtColors);
      values = lib.splitString ", " (lib.removePrefix "${line}=" row);
    in
    if builtins.length values > i then builtins.elemAt values i else "";
  # The colour a `@define-color <name> <value>;` line gives in `css`.
  definedIn = css: name:
    let
      row = lib.findFirst (l: lib.hasPrefix "@define-color ${name} " (lib.trim l)) "" (lib.splitString "\n" css);
    in
    lib.removeSuffix ";" (lib.removePrefix "@define-color ${name} " (lib.trim row));
  accentFg = definedIn gtk3Css "accent_fg_color";

  # ── Helix (#25): theme file parsed as TOML, so a role in the wrong key fails ──
  helixTheme = colors:
    let r = render "helix" colors;
    in if builtins.isString r then builtins.fromTOML r else { };
  helixDark = helixTheme darkColors;
  helixLight = helixTheme lightColors;
  helixKey = theme: scope: attr: (theme.${scope} or { }).${attr} or "";
  appLib = import ./applications/lib.nix { inherit lib; };
  helixTests = [
    (assertEq "helix: ui.background is background (night)" (hexAt 0) (helixKey helixDark "ui.background" "bg"))
    (assertEq "helix: ui.background is background (day)" (lightAt 0) (helixKey helixLight "ui.background" "bg"))
    (assertEq "helix: ui.text is foreground_text (night)" (hexAt 5) (helixKey helixDark "ui.text" "fg"))
    (assertEq "helix: ui.text is foreground_text (day)" (lightAt 5) (helixKey helixLight "ui.text" "fg"))
    (assertEq "helix: ui.selection is background_selection" (hexAt 2) (helixKey helixDark "ui.selection" "bg"))
    (assertEq "helix: ui.cursor is active" (hexAt 12) (helixKey helixDark "ui.cursor" "bg"))
    (assertEq "helix: text on the cursor is the readable candidate"
      (appLib.readableOn (hexAt 12) [ (hexAt 0) (hexAt 7) ])
      (helixKey helixDark "ui.cursor" "fg"))
    (assertEq "helix: vogix links only the theme; Home Manager owns config.toml (HX2)" "themes/vogix.toml" ((apps.helix or { }).configFile or ""))
    (assertEq "helix: the theme is themes/vogix.toml" "themes/vogix.toml" ((apps.helix or { }).configFile or ""))
  ];

  # ── Yazi (#23): the flavor parsed as TOML ──
  yaziFlavor = colors:
    let r = render "yazi" colors;
    in if builtins.isAttrs r then builtins.fromTOML (r.themeFile or "") else { };
  yaziDark = yaziFlavor darkColors;
  yaziLight = yaziFlavor lightColors;
  yaziTests = [
    (assertEq "yazi: app.overall is background" (hexAt 0) (helixKey (yaziDark.app or { }) "overall" "bg"))
    (assertEq "yazi: mode.normal_main is active (night)" (hexAt 12) (helixKey (yaziDark.mode or { }) "normal_main" "bg"))
    (assertEq "yazi: mode.normal_main is active (day)" (lightAt 12) (helixKey (yaziLight.mode or { }) "normal_main" "bg"))
    (assertEq "yazi: text on the mode is the readable candidate"
      (appLib.readableOn (hexAt 12) [ (hexAt 0) (hexAt 7) ])
      (helixKey (yaziDark.mode or { }) "normal_main" "fg"))
    (assertEq "yazi: mgr.border_style is foreground_border" (hexAt 4) (helixKey (yaziDark.mgr or { }) "border_style" "fg"))
    (check "yazi: theme.toml selects the vogix flavor for both polarities"
      (((apps.yazi or { }).settings.flavor or { }) == { dark = "vogix"; light = "vogix"; }))
    (assertEq "yazi: the flavor is flavors/vogix.yazi/flavor.toml" "flavors/vogix.yazi/flavor.toml" ((apps.yazi or { }).themeFile or ""))
  ];

  # ── Discord / Vencord (#48): `--<name>: <colour> !important;` lines in the theme css ──
  vencordCss = colors: let r = render "vencord" colors; in if builtins.isString r then r else "";
  cssVariable = css: name:
    let row = lib.findFirst (l: lib.hasPrefix "--${name}:" (lib.trim l)) "" (lib.splitString "\n" css);
    in lib.trim (lib.removeSuffix "!important;" (lib.removePrefix "--${name}:" (lib.trim row)));
  vencordDark = vencordCss darkColors;
  vencordTests = [
    (assertEq "vencord: background-primary is background (night)" (hexAt 0) (cssVariable vencordDark "background-primary"))
    (assertEq "vencord: background-primary is background (day)" (lightAt 0) (cssVariable (vencordCss lightColors) "background-primary"))
    (assertEq "vencord: background-secondary is background_surface" (hexAt 1) (cssVariable vencordDark "background-secondary"))
    (assertEq "vencord: text-normal is foreground_text" (hexAt 5) (cssVariable vencordDark "text-normal"))
    (assertEq "vencord: text-link is link" (hexAt 13) (cssVariable vencordDark "text-link"))
    (assertEq "vencord: brand-500 is active" (hexAt 12) (cssVariable vencordDark "brand-500"))
    (check "vencord: the theme carries Vencord's @name header" (lib.hasInfix "@name vogix" vencordDark))
    (assertEq "vencord: the theme is themes/vogix.theme.css" "themes/vogix.theme.css" ((apps.vencord or { }).configFile or ""))
    (assertEq "vesktop: the same theme as Vencord" vencordDark (render "vesktop" darkColors))
    (assertEq "vesktop: the theme is themes/vogix.theme.css" "themes/vogix.theme.css" ((apps.vesktop or { }).configFile or ""))
    (assertEq "vencord: configDir names Vencord's capitalised directory" "Vencord" ((apps.vencord or { }).configDir or ""))
    (check "vesktop: its own directory, not vencord's configDir" (!((apps.vesktop or { }) ? configDir)))
  ];

  # ── tmux (#14): `set -g <option> "<style>"` lines in vogix.conf ──
  tmuxConf = colors: let r = render "tmux" colors; in if builtins.isString r then r else "";
  tmuxOption = conf: name:
    let row = lib.findFirst (l: lib.hasPrefix "set -g ${name} " l) "" (lib.splitString "\n" conf);
    in lib.removeSuffix "\"" (lib.removePrefix "set -g ${name} \"" row);
  tmuxTests = [
    (assertEq "tmux: status-style is text on the surface" "fg=${hexAt 5},bg=${hexAt 1}" (tmuxOption (tmuxConf darkColors) "status-style"))
    (assertEq "tmux: pane-active-border-style is active (night)" "fg=${hexAt 12}" (tmuxOption (tmuxConf darkColors) "pane-active-border-style"))
    (assertEq "tmux: pane-active-border-style is active (day)" "fg=${lightAt 12}" (tmuxOption (tmuxConf lightColors) "pane-active-border-style"))
    (assertEq "tmux: the current window's text is the readable candidate on active"
      "fg=${appLib.readableOn (hexAt 12) [ (hexAt 0) (hexAt 7) ]},bg=${hexAt 12},bold"
      (tmuxOption (tmuxConf darkColors) "window-status-current-style"))
  ];

  # ── fish (#33): `fish_color_<role> <hex without #>` lines ──
  fishTheme = colors: let r = render "fish" colors; in if builtins.isString r then r else "";
  fishColor = theme: name:
    let row = lib.findFirst (l: lib.hasPrefix "${name} " l) "" (lib.splitString "\n" theme);
    in lib.removePrefix "${name} " row;
  bare = lib.removePrefix "#";
  fishTests = [
    (assertEq "fish: fish_color_normal is foreground_text (night)" (bare (hexAt 5)) (fishColor (fishTheme darkColors) "fish_color_normal"))
    (assertEq "fish: fish_color_normal is foreground_text (day)" (bare (lightAt 5)) (fishColor (fishTheme lightColors) "fish_color_normal"))
    (assertEq "fish: fish_color_error is danger" (bare (hexAt 11)) (fishColor (fishTheme darkColors) "fish_color_error"))
    (assertEq "fish: fish_color_selection is on background_selection" "--background=${bare (hexAt 2)}" (fishColor (fishTheme darkColors) "fish_color_selection"))
  ];

  # ── Starship (#15): palette = "vogix" re-colours every module's colour names ──
  starshipSettings = colors: let r = render "starship" colors; in if builtins.isAttrs r then r else { };
  starshipColor = colors: name: ((starshipSettings colors).palettes.vogix or { }).${name} or "";
  starshipTests = [
    (assertEq "starship: palette is vogix" "vogix" ((starshipSettings darkColors).palette or ""))
    (assertEq "starship: red is danger" (hexAt 11) (starshipColor darkColors "red"))
    (assertEq "starship: green is success" (hexAt 8) (starshipColor darkColors "green"))
    (assertEq "starship: cyan is active (night)" (hexAt 12) (starshipColor darkColors "cyan"))
    (assertEq "starship: cyan is active (day)" (lightAt 12) (starshipColor lightColors "cyan"))
  ];

  # ── fzf (#38): one `--color=name:#hex,…` line ──
  fzfLine = colors: let r = render "fzf" colors; in if builtins.isString r then r else "";
  fzfColor = colors: name:
    let
      spec = lib.removePrefix "--color=" (lib.trim (fzfLine colors));
      pair = lib.findFirst (p: lib.hasPrefix "${name}:" p) "" (lib.splitString "," spec);
    in
    lib.removePrefix "${name}:" pair;
  fzfTests = [
    (assertEq "fzf: bg is background (night)" (hexAt 0) (fzfColor darkColors "bg"))
    (assertEq "fzf: bg is background (day)" (lightAt 0) (fzfColor lightColors "bg"))
    (assertEq "fzf: fg is foreground_text" (hexAt 5) (fzfColor darkColors "fg"))
    (assertEq "fzf: bg+ is background_selection" (hexAt 2) (fzfColor darkColors "bg+"))
  ];

  # ── lazygit (#9): gui.theme in vogix.yml (JSON) ──
  lazygitTheme = colors:
    let r = render "lazygit" colors;
    in if builtins.isString r && r != "" then (builtins.fromJSON r).gui.theme else { };
  lazygitColor = colors: key: builtins.head ((lazygitTheme colors).${key} or [ "" ]);
  lazygitTests = [
    (assertEq "lazygit: activeBorderColor is active (night)" (hexAt 12) (lazygitColor darkColors "activeBorderColor"))
    (assertEq "lazygit: activeBorderColor is active (day)" (lightAt 12) (lazygitColor lightColors "activeBorderColor"))
    (assertEq "lazygit: selectedLineBgColor is background_selection" (hexAt 2) (lazygitColor darkColors "selectedLineBgColor"))
    (assertEq "lazygit: text on the cherry-pick fill is the readable candidate"
      (appLib.readableOn (hexAt 14) [ (hexAt 0) (hexAt 7) ])
      (lazygitColor darkColors "cherryPickedCommitFgColor"))
  ];

  # ── bash LS_COLORS (#34): each dircolors code's ANSI index is its role ──
  dircolors = if builtins.pathExists ./lib/dircolors.nix then import ./lib/dircolors.nix { inherit lib; } else { };
  consoleSlots = (import ./lib/console-palette.nix { inherit lib; }).slots.vogix16;
  sgrForegroundBase = 30;
  sgrBrightForegroundBase = 90;
  normalAnsiCount = 8;
  roleOfCode = code:
    if code == "" then ""
    else
      let
        sgr = lib.toInt (lib.last (lib.splitString ";" code));
        ansi = if sgr >= sgrBrightForegroundBase then sgr - sgrBrightForegroundBase + normalAnsiCount else sgr - sgrForegroundBase;
      in
      builtins.elemAt consoleSlots ansi;
  dircolorsTests = [
    (assertEq "dircolors: directories are link" "link" (roleOfCode (dircolors.DIR or "")))
    (assertEq "dircolors: executables are success" "success" (roleOfCode (dircolors.EXEC or "")))
    (assertEq "dircolors: symlinks are active" "active" (roleOfCode (dircolors.LINK or "")))
    (assertEq "dircolors: archives are warning" "warning" (roleOfCode (dircolors.".tar" or "")))
    (assertEq "dircolors: backups are foreground_comment" "foreground_comment" (roleOfCode (dircolors.".bak" or "")))
  ];

  # ── Reload methods (OSC1a): the four ReloadMethod knows, checked at evaluation ──
  reloadMethods = if builtins.pathExists ./lib/reload-methods.nix then import ./lib/reload-methods.nix { inherit lib; } else null;
  reloadMethodTests = [
    (check "reload methods: an unknown method fails at evaluation"
      (reloadMethods != null && !(builtins.tryEval (reloadMethods.check "fixture" "reload-by-magic")).success))
    (check "reload methods: every app module names a known method"
      (reloadMethods != null && lib.all
        (app: builtins.elem (apps.${app}.reloadMethod or { method = "none"; }).method reloadMethods.methods)
        (builtins.attrNames apps)))
  ];

  # ── terminal-palette (OSC1d): `<slot> #rrggbb` lines from the console mapping ──
  terminalPaletteFile = colors: let r = render "terminal-palette" colors; in if builtins.isString r then r else "";
  terminalPaletteSlot = colors: slot:
    let row = lib.findFirst (l: lib.hasPrefix "${slot} " l) "" (lib.splitString "\n" (terminalPaletteFile colors));
    in lib.removePrefix "${slot} " row;
  terminalPaletteTests = [
    (assertEq "terminal-palette: color0 is background (night)" (hexAt 0) (terminalPaletteSlot darkColors "color0"))
    (assertEq "terminal-palette: color0 is background (day)" (lightAt 0) (terminalPaletteSlot lightColors "color0"))
    (assertEq "terminal-palette: foreground is foreground_text" (hexAt 5) (terminalPaletteSlot darkColors "foreground"))
    (assertEq "terminal-palette: cursor is foreground_bright" (hexAt 7) (terminalPaletteSlot darkColors "cursor"))
    (check "terminal-palette: 19 slot lines, no comment line"
      (builtins.length (builtins.filter (l: l != "") (lib.splitString "\n" (terminalPaletteFile darkColors))) == 19
        && !(lib.hasInfix "#!" (terminalPaletteFile darkColors)) && !(lib.hasPrefix "#" (terminalPaletteFile darkColors))))
  ];

  toolkitTests = [
    (check "gtk-4.0: a dark and a light block" (builtins.length gtk4Blocks == 2
      && lib.hasInfix "@media (prefers-color-scheme: dark)" gtk4Dark))
    (assertEq "gtk-4.0: night background is window_bg_color in the dark block"
      (hexAt 0)
      (definedIn gtk4Dark "window_bg_color"))
    (assertEq "gtk-4.0: day background is window_bg_color in the light block"
      (lightAt 0)
      (definedIn gtk4Light "window_bg_color"))
    (check "gtk-4.0: libadwaita's CSS variable carries the same background"
      (lib.hasInfix "--window-bg-color: ${lightAt 0};" gtk4Light))
    (assertEq "gtk-3.0: window_bg_color is background" (hexAt 0) (definedIn gtk3Css "window_bg_color"))
    (assertEq "gtk-3.0: accent_bg_color is active" (hexAt 12) (definedIn gtk3Css "accent_bg_color"))
    (check "gtk-3.0: text on the accent is the readable candidate"
      (accentFg != "" && color.contrast accentFg (hexAt 12)
        >= color.contrast (hexAt 0) (hexAt 12)
        && color.contrast accentFg (hexAt 12) >= color.contrast (hexAt 7) (hexAt 12)))
    (check "gtk-3.0: only @define-color, no :root block (GTK3's parser rejects it: Invalid name of pseudo-class)"
      (gtk3Css != "" && !(lib.hasInfix ":root" gtk3Css) && !(lib.hasInfix "--window-bg-color" gtk3Css)))
    (assertEq "qt6ct: Window role (10) is background" "#ff101010" (qtRole "active_colors" 10))
    (assertEq "qt6ct: Highlight role (12) is active" "#ff1c1c1c" (qtRole "active_colors" 12))
    (check "qt6ct: 21 roles per line" (qtRole "disabled_colors" 20 != "" && qtRole "inactive_colors" 21 == ""))
    (check "qt5ct: the same colour scheme as qt6ct" (render "qt5ct" darkColors == qtColors))
    (check "gtk-3.0, gtk-4.0: vogix never owns gtk.css (Home Manager does; it imports vogix.css)"
      ((apps."gtk-3.0".configFile or "") == "vogix.css" && (apps."gtk-4.0".configFile or "") == "vogix.css"))
  ];

  tests =
    [
      # The cross-layer byte pin.
      (check "vogix16 output is byte-identical to the golden line (Rust template test's twin)"
        (vogix16Json == golden))
    ]
    ++ perScheme "vogix16" parsed.vogix16
    ++ perScheme "base16" parsed.base16
    ++ perScheme "ansi16" parsed.ansi16
    ++ [
      # vogix16 semantics: slots carry vogix16 MEANING (base08 = success).
      (assertEq "vogix16: success is base08" (hexAt 8) parsed.vogix16.semantic.success)
      (assertEq "vogix16: danger is base0B" (hexAt 11) parsed.vogix16.semantic.danger)

      # base16 semantics: hue mapping (base08 = red = danger).
      (assertEq "base16: danger is base08" (hexAt 8) parsed.base16.semantic.danger)
      (assertEq "base16: success is base0B" (hexAt 11) parsed.base16.semantic.success)
      (assertEq "base16: notice is base09" (hexAt 9) parsed.base16.semantic.notice)
      (assertEq "base16: warning is base0A" (hexAt 10) parsed.base16.semantic.warning)

      # ansi16: the praxis slot fill + the documented fallbacks.
      (assertEq "ansi16: danger is ansi red (color01)" (hexAt 1) parsed.ansi16.semantic.danger)
      (assertEq "ansi16: success is ansi green (color02)" (hexAt 2) parsed.ansi16.semantic.success)
      (assertEq "ansi16: surface falls back to selection_bg" "#050505"
        parsed.ansi16.semantic.background_surface)
      (assertEq "ansi16: heading falls back to foreground" "#020202"
        parsed.ansi16.semantic.foreground_heading)
      (assertEq "ansi16: palette base04 falls back to bright black" (hexAt 8)
        parsed.ansi16.palette.base04)
    ]
    ++ toolkitTests
    ++ helixTests
    ++ yaziTests
    ++ tmuxTests
    ++ vencordTests
    ++ fishTests
    ++ starshipTests
    ++ fzfTests
    ++ lazygitTests
    ++ dircolorsTests
    ++ reloadMethodTests
    ++ terminalPaletteTests
    ++ mediaTests
    ++ viewerTests;

  # ── Blender (#90) and Spicetify (#60) (AP10): the roles in each app's own format ──
  mediaRole = colors: name: colors.${name} or colors.${builtins.replaceStrings [ "_" ] [ "-" ] name};
  blenderPreset = colors:
    let r = render "blender" colors;
    in if builtins.isAttrs r then r.files."4.5/scripts/presets/interface_theme/vogix.xml" or "" else "";
  spicetifyIni = colors: let r = render "spicetify" colors; in if builtins.isString r then r else "";
  mediaTests = lib.concatMap
    (colors: [
      (check "blender: the 3D view background is background"
        (lib.hasInfix "gradient=\"${mediaRole colors "background"}\"" (blenderPreset colors)))
      (check "blender: widget text is foreground_text"
        (lib.hasInfix "text=\"${mediaRole colors "foreground_text"}\"" (blenderPreset colors)))
      (check "spicetify: [vogix] main is background"
        (lib.hasInfix "[vogix]" (spicetifyIni colors)
          && lib.hasInfix "main = ${bare (mediaRole colors "background")}\n" (spicetifyIni colors)))
      (check "spicetify: text is foreground_text"
        (lib.hasInfix "text = ${bare (mediaRole colors "foreground_text")}\n" (spicetifyIni colors)))
    ])
    [ darkColors lightColors ];

  # ── Viewers (AP8): zathura (#18), mpv (#46), feh (#73) carry the roles' colours ──
  textOf = app: colors: let r = render app colors; in if builtins.isString r then r else "";
  carries = app: colors: line: lib.hasInfix line (textOf app colors);
  viewerTests = lib.concatMap
    (colors: [
      (check "zathura: default-bg is background"
        (carries "zathura" colors "set default-bg \"${mediaRole colors "background"}\""))
      (check "zathura: default-fg is foreground_text"
        (carries "zathura" colors "set default-fg \"${mediaRole colors "foreground_text"}\""))
      (check "mpv: osd-color is foreground_text"
        (carries "mpv" colors "osd-color=\"${mediaRole colors "foreground_text"}\""))
      (check "mpv: background-color is background"
        (carries "mpv" colors "background-color=\"${mediaRole colors "background"}\""))
      (check "feh: the feh theme's image-bg is background"
        (carries "feh" colors "feh --image-bg ${mediaRole colors "background"}"))
    ])
    [ darkColors lightColors ];

  # FORCE every assertion (a failing check THROWS; see behavior/tests.nix).
  passed = builtins.deepSeq tests (builtins.length tests);

in
{
  inherit passed;
  failed = [ ];
  summary = "${toString passed} tests passed";
}
