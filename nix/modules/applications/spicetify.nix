{ lib, appLib, ... }:
# Spicetify (#60): ~/.config/spicetify/Themes/vogix/color.ini with one
# colour scheme, [vogix], in spicetify's own keys and bare hex (spicetify/cli
# src/utils/color.go). The user selects it once (`spicetify config
# current_theme vogix color_scheme vogix`, then `spicetify apply`);
# config-xpui.ini stays the spicetify CLI's file. After a switch,
# `spicetify refresh` brings the new colours to Spotify.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  bare = lib.removePrefix "#";
  scheme = s: {
    text = s.foreground_text;
    subtext = s.foreground_comment;
    main = s.background;
    main-elevated = s.background_surface;
    highlight = s.background_selection;
    highlight-elevated = s.background_selection;
    sidebar = s.background_surface;
    player = s.background_surface;
    card = s.background_surface;
    shadow = s.background;
    selected-row = s.foreground_bright;
    button = s.active;
    button-active = s.highlight;
    button-disabled = s.foreground_comment;
    tab-active = s.background_selection;
    notification = s.link;
    notification-error = s.danger;
    misc = s.foreground_border;
  };
  ini = s:
    "; vogix: the current theme's colours, by role (generated)\n[vogix]\n"
    + lib.concatStrings (lib.mapAttrsToList (key: value: "${key} = ${bare value}\n") (scheme s));
in
{
  configFile = "Themes/vogix/color.ini";
  reloadMethod = { method = "none"; };
  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: ini (palette.semanticOf.${name} colors));
}
