{ lib, appLib, ... }:

# Yazi (#23): the current theme as a flavor,
# ~/.config/yazi/flavors/vogix.yazi/flavor.toml, named for both polarities
# in theme.toml (programs.yazi.theme), so the user's own theme.toml keys
# still win. Yazi reads its theme at start: a switch reaches new instances.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  inherit (appLib) readableOn;

  value = v: if builtins.isBool v then lib.boolToString v else "\"${v}\"";
  style = attrs: "{ " + lib.concatStringsSep ", " (lib.mapAttrsToList (k: v: "${k} = ${value v}") attrs) + " }";
  section = name: keys:
    "[${name}]\n" + lib.concatStringsSep "\n" (lib.mapAttrsToList (k: v: "${k} = ${style v}") keys) + "\n";

  flavor = s:
    let
      on = bg: readableOn bg [ s.background s.foreground_bright ];
      filled = bg: { fg = on bg; inherit bg; bold = true; };
      outlined = fg: { inherit fg; bg = s.background_surface; };
      marker = c: { fg = c; bg = c; };
      sections = {
        app = { overall = { bg = s.background; }; };
        mgr = {
          cwd = { fg = s.link; };
          find_keyword = { fg = s.warning; bold = true; underline = true; };
          find_position = { fg = s.highlight; bold = true; };
          marker_copied = marker s.success;
          marker_cut = marker s.danger;
          marker_marked = marker s.notice;
          marker_selected = marker s.warning;
          count_copied = filled s.success;
          count_cut = filled s.danger;
          count_selected = filled s.warning;
          border_style = { fg = s.foreground_border; };
        };
        tabs = { active = filled s.active; inactive = outlined s.active; };
        mode = {
          normal_main = filled s.active;
          normal_alt = outlined s.active;
          select_main = filled s.highlight;
          select_alt = outlined s.highlight;
          unset_main = filled s.danger;
          unset_alt = outlined s.danger;
        };
        indicator = { current = { bg = s.background_selection; }; parent = { bg = s.background_surface; }; };
        status = {
          perm_sep = { fg = s.foreground_border; };
          perm_type = { fg = s.link; };
          perm_read = { fg = s.warning; };
          perm_write = { fg = s.danger; };
          perm_exec = { fg = s.success; };
          progress_normal = outlined s.active;
          progress_error = filled s.danger;
        };
      };
    in
    lib.concatStringsSep "\n" (lib.mapAttrsToList section sections);

  scheme = name: colors: { themeFile = flavor (palette.semanticOf.${name} colors); };
in
{
  themeFile = "flavors/vogix.yazi/flavor.toml";
  configFile = "theme.toml";
  format = "toml";
  settingsPath = "programs.yazi.theme";
  reloadMethod = { method = "none"; };

  settings = {
    flavor = { dark = "vogix"; light = "vogix"; };
  };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ] scheme;
}
