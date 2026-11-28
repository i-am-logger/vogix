{ lib, appLib, ... }:

# Starship (#15): ~/.config/starship/starship.toml is the user's
# programs.starship.settings merged with `palette = "vogix"`. Starship looks
# colour names up in the palette before its own (src/config.rs:457-461), so
# every module's red/green/cyan/... follows the theme, and user styles can
# also name roles (danger, success, active, ...). With programs.starship on,
# Home Manager's STARSHIP_CONFIG points at this file (home-manager module).
# Starship reads it on every prompt, and a switch renames current-theme in
# one step (src/symlink.rs), so a prompt never sees a half-written file.
# Shells already open keep their old STARSHIP_CONFIG until the next login.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };

  colours = s: {
    black = s.background;
    red = s.danger;
    green = s.success;
    yellow = s.warning;
    blue = s.link;
    purple = s.highlight;
    cyan = s.active;
    white = s.foreground_text;
    bright-black = s.foreground_comment;
    bright-white = s.foreground_bright;
  } // lib.genAttrs [
    "background"
    "background_surface"
    "background_selection"
    "foreground_text"
    "foreground_comment"
    "foreground_border"
    "foreground_heading"
    "foreground_bright"
    "danger"
    "warning"
    "success"
    "notice"
    "link"
    "active"
    "highlight"
    "special"
  ]
    (role: s.${role});
in
{
  configFile = "starship.toml";
  format = "toml";
  settingsPath = "programs.starship.settings";
  reloadMethod = { method = "none"; };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: {
      palette = "vogix";
      palettes.vogix = colours (palette.semanticOf.${name} colors);
    });
}
