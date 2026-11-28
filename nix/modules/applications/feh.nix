{ lib, appLib, ... }:
# feh (#73): the current theme as ~/.config/feh/themes, with one theme named
# feh. feh loads the theme named after its own executable when no --theme is
# given (src/options.c feh_check_theme_options), so every plain `feh` gets the
# theme's background behind the image (--image-bg, src/winwidget.c). vogix
# owns this file: Home Manager's feh module writes only keys and buttons.
# feh reads it at start.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  conf = s: "# vogix: the current theme's colours, by role (generated)\nfeh --image-bg ${s.background}\n";
in
{
  configFile = "themes";
  reloadMethod = { method = "none"; };
  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: conf (palette.semanticOf.${name} colors));
}
