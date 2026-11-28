{ lib, appLib, ... }:

# Qt 6 through qt6ct: the current theme as a QPalette colour scheme (#148)
#
# Written to ~/.config/qt6ct/vogix-colors.conf. qt6ct.conf stays Home
# Manager's (qt.qt6ctSettings, set by the vogix Home Manager module:
# custom_palette, this file as color_scheme_path, the Fusion style), with
# qt.platformTheme.name = "qtct". Qt reads the palette at start, so a theme
# switch reaches new windows.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  scheme = name: colors: palette.qtColorScheme (palette.semanticOf.${name} colors);
in
{
  configFile = "vogix-colors.conf";
  reloadMethod = { method = "none"; };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ] scheme;
}
