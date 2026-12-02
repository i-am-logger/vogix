# vogix-desktop theme contract — theme.json
#
# One `theme.json` per (theme, variant), riding the ordinary app machinery:
# it lands in the theme package at `<pkg>/vogix-desktop/theme.json`, the
# symlink chain serves it at `~/.config/vogix-desktop/theme.json` through
# `current-theme`, and a theme switch reaches the running shell through the
# declared reload command. The desktop shell reads ONLY this file for
# colors.
#
# The 16 `semantic` keys are exactly praxis `Vogix16Semantic::key()`
# (snake_case); the per-scheme branches derive them so the shell never sees a
# scheme difference. `palette` is always the 16 base slots — for ansi16 the
# fill goes through the praxis slot mapping — so the preview widget reads one
# shape whatever the scheme. `polarity`
# comes from the theme data — no luminance math in the shell. `backgrounds`
# is always empty: the background set carries store paths only Nix knows,
# so it lives in backgrounds.json beside this file (generators.nix), and
# this one stays identical between the two render layers.
#
# The generators return a JSON STRING (the theme-file-only branch, the
# console/ripgrep precedent). A Tera template per scheme renders the same
# bytes into the on-demand cache: checks.templates renders a real theme of
# every scheme through both layers and requires identical files, and
# contract-tests.nix (checks.nix-unit) and the Rust template tests pin the
# vogix16 output to one golden line.
{ lib, ... }:

let
  vogix16Lib = import ../lib/vogix16.nix { inherit lib; };
  inherit (vogix16Lib)
    base16FromAnsi16
    baseSlots
    semanticFromAnsi16
    semanticFromBase16
    semanticFromSlot
    ;

  toSnake = lib.replaceStrings [ "-" ] [ "_" ];
  designSystemV1 = import ../lib/design-system-v1.nix { inherit lib; };
  # theme.json's `levels` for a v1 palette, by the design system's own
  # polarity rule, which both render layers share (decisions/0247 A).
  levelsOf = v1: designSystemV1.levelsDocument
    (designSystemV1.levelKeys v1 (designSystemV1.polarityOf v1.background v1.foreground));

  # The contract document. `builtins.toJSON` renders attrset keys sorted, so
  # the byte layout is deterministic — the Tera templates mirror it.
  # The pinentry Gate's three levels (PE2k) are the `levels` entries: each
  # equals its scale's level, foreground -5 and -3 and warning -4.
  # Shipped themes evaluate without `levels` (levels = null): the levelsStep
  # build completes them (decisions/0247, vogix theme levels). The Nix port
  # fills them only for the contract tests' fixtures (contractSchemes).
  themeJson = { meta, palette, semantic, levels }:
    builtins.toJSON ({
      schema = 1;
      inherit (meta) theme variant scheme polarity;
      inherit palette semantic;
      backgrounds = [ ];
    } // lib.optionalAttrs (levels != null) {
      inherit levels;
      semantic = semantic // {
        foreground_minus_5 = builtins.elemAt levels.foreground 5;
        foreground_minus_3 = builtins.elemAt levels.foreground 7;
        warning_minus_4 = builtins.elemAt levels.warning 6;
        # OUT2: only the contract test takes this levels-on path; the real build emits
        # no key and Rust's build step adds it. The twin golden pins the step.
        background_border = builtins.elemAt levels.background 13;
      };
    });

  # base16/base24: raw baseXX colors in, native 16-slot palette + the
  # hue-mapped semantic table out. base24's extended slots (base10..17) are
  # not part of the 16-slot contract palette.
  fromBase16 = withLevels: { colors, meta }:
    themeJson {
      inherit meta;
      palette = lib.genAttrs baseSlots (slot: colors.${slot});
      semantic = semanticFromBase16 colors;
      levels = if !withLevels then null else levelsOf (if meta.scheme == "base24" then designSystemV1.fromBase24 colors else (designSystemV1.importBase16 colors).palette);
    };

  mkSchemes = withLevels: {
    # vogix16: `colors` arrives as the SEMANTIC mapping (hyphenated keys, see
    # generators.nix). The snake form is a rename; the palette is the same
    # values re-keyed through the canonical slot table's inverse.
    vogix16 = { colors, meta }:
      let
        snake = lib.mapAttrs' (name: lib.nameValuePair (toSnake name)) colors;
        # a v1 theme carries its levels (vogix16-import); an old-format one
        # goes through base16 by its roles (0247 Changes)
        semantic = lib.filterAttrs (name: _: !lib.hasPrefix "level_" name) snake;
      in
      themeJson {
        inherit meta semantic;
        levels =
          if !withLevels then null
          else if snake ? level_active_0 then designSystemV1.levelsDocument snake
          else levelsOf (designSystemV1.fromVogix16Roles snake);
        palette = lib.mapAttrs (_slot: key: semantic.${key}) semanticFromSlot;
      };

    base16 = fromBase16 withLevels;
    base24 = fromBase16 withLevels;

    # ansi16: color00..15 + named extras in; the praxis slot mapping fills
    # ten slots, documented fallbacks fill the other six (lib/vogix16.nix).
    ansi16 = { colors, meta }:
      themeJson {
        inherit meta;
        palette = base16FromAnsi16 colors;
        semantic = semanticFromAnsi16 colors;
        levels = if withLevels then levelsOf (designSystemV1.fromAnsi16 colors) else null;
      };
  };

  # `vogix theme levels`, once per theme × variant (decisions/0247): only
  # the colours and the vogix binary are inputs, so the levels cache in the
  # store on their own and evaluation never computes them.
  levelsStep = { pkgs, package, colors, meta, variant, text }:
    let
      designSystem = variant.designSystem or null;
      input =
        if designSystem != null then designSystem
        else if meta.scheme == "vogix16" then lib.mapAttrs' (name: lib.nameValuePair (toSnake name)) colors
        else colors;
    in
    pkgs.runCommand "vogix-desktop-levels-${meta.theme}-${meta.variant}"
      {
        nativeBuildInputs = [ package ];
        theme = text;
        colors = builtins.toJSON input;
        passAsFile = [ "theme" "colors" ];
      } ''
      HOME=$TMPDIR vogix theme levels --colors "$colorsPath" \
        --palette ${if designSystem != null then "design-system" else "imported"} "$themePath" > $out
    '';

in
{
  configFile = "theme.json";

  # The shell re-reads the contract through its own verb, which relays to
  # the running shell; with no shell running (TTY, tests) it exits 0
  # quietly. `touch`/file-watching is deliberately NOT used — the store
  # symlink swap is invisible to Qt's watcher.
  reloadMethod = {
    method = "command";
    command = "vogix desktop reload";
  };

  schemes = mkSchemes false;
  # the Nix port's levels, for the contract tests' fixtures only
  contractSchemes = mkSchemes true;
  inherit levelsStep;
}
