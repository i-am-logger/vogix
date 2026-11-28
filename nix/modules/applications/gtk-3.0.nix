{ lib, appLib, ... }:

# GTK3: libadwaita's named colours from the current theme (#148)
#
# Written to ~/.config/gtk-3.0/vogix.css, never gtk.css: Home Manager owns
# gtk.css and imports this file from it (gtk.gtk3.extraCss, set by the
# vogix Home Manager module with gtk.theme = adw-gtk3, whose stylesheet
# reads these names). GTK3 reads its user css at start, so a theme switch
# reaches new windows.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  css = scheme: colors: palette.gtkCss (palette.semanticOf.${scheme} colors);
in
{
  configFile = "vogix.css";
  reloadMethod = { method = "none"; };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ] css;
}
