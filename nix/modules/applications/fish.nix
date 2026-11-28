{ lib, appLib, ... }:

# fish (#33): the current theme as ~/.config/fish/themes/vogix.theme.
# Home Manager's config.fish runs `fish_config theme choose vogix` in every
# interactive shell (globals, so the user's own later `set -g fish_color_*`
# lines win); a switch reaches new shells.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  inherit (appLib) readableOn;
  bare = lib.removePrefix "#";

  theme = s:
    let
      onActive = readableOn s.active [ s.background s.foreground_bright ];
      colors = {
        fish_color_normal = bare s.foreground_text;
        fish_color_command = bare s.active;
        fish_color_keyword = bare s.highlight;
        fish_color_quote = bare s.special;
        fish_color_redirection = bare s.notice;
        fish_color_escape = bare s.notice;
        fish_color_end = bare s.foreground_border;
        fish_color_operator = bare s.foreground_border;
        fish_color_error = bare s.danger;
        fish_color_param = bare s.foreground_text;
        fish_color_option = bare s.foreground_text;
        fish_color_comment = bare s.foreground_comment;
        fish_color_autosuggestion = bare s.foreground_comment;
        fish_color_cwd = bare s.link;
        fish_color_cwd_root = bare s.danger;
        fish_color_user = bare s.success;
        fish_color_host = bare s.foreground_text;
        fish_color_host_remote = bare s.warning;
        fish_color_status = bare s.danger;
        fish_color_valid_path = "--underline";
        fish_color_search_match = "--background=${bare s.background_selection}";
        fish_color_selection = "--background=${bare s.background_selection}";
        fish_color_history_current = "--bold";
        fish_color_cancel = "-r";
        fish_pager_color_completion = bare s.foreground_text;
        fish_pager_color_description = bare s.foreground_comment;
        fish_pager_color_prefix = "${bare s.active} --bold";
        fish_pager_color_progress = "${bare onActive} --background=${bare s.active}";
        fish_pager_color_selected_background = "--background=${bare s.background_selection}";
      };
    in
    "# name: vogix (generated from the current theme's roles)\n"
    + lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "${name} ${value}") colors) + "\n";
in
{
  configFile = "themes/vogix.theme";
  reloadMethod = { method = "none"; };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: theme (palette.semanticOf.${name} colors));
}
