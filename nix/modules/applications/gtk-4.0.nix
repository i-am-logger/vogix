{ lib, appLib, ... }:

# GTK4 and libadwaita: the current theme's colours, both polarities (#148)
#
# Written to ~/.config/gtk-4.0/vogix.css, never gtk.css: Home Manager owns
# gtk.css and imports this file from it (gtk.gtk4.extraCss). Both of the
# theme's polarities sit under `@media (prefers-color-scheme: …)`: GTK 4.20+
# binds that to the desktop's color-scheme and re-reads the css when it
# changes, so a day/night switch reaches open windows through vogix's dconf
# color-scheme hook. Another theme reaches new windows.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  css = scheme: { palettes, ... }:
    let semantic = palette.semanticOf.${scheme};
    in palette.gtkCssBoth (semantic palettes.dark) (semantic palettes.light);
in
{
  configFile = "vogix.css";
  reloadMethod = { method = "none"; };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ] css;
}
