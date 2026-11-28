{ lib, appLib, ... }:

# tmux (#14): the current theme as ~/.config/tmux/vogix.conf, `set -g`
# style options only. Home Manager's tmux.conf sources it when
# programs.tmux is on (after plugins, before the user's extraConfig, so the
# user's lines win; vogix's colours do override a theme plugin); otherwise
# the user's own tmux.conf does. A switch re-sources it on a running server,
# which then wins over the user's style lines until tmux restarts.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  inherit (appLib) readableOn;

  conf = s:
    let
      onActive = readableOn s.active [ s.background s.foreground_bright ];
      options = {
        status-style = "fg=${s.foreground_text},bg=${s.background_surface}";
        window-status-style = "fg=${s.foreground_comment},bg=${s.background_surface}";
        window-status-current-style = "fg=${onActive},bg=${s.active},bold";
        window-status-activity-style = "fg=${s.warning},bg=${s.background_surface}";
        window-status-bell-style = "fg=${s.danger},bg=${s.background_surface},bold";
        pane-border-style = "fg=${s.foreground_border}";
        pane-active-border-style = "fg=${s.active}";
        message-style = "fg=${s.foreground_text},bg=${s.background_surface}";
        message-command-style = "fg=${s.foreground_text},bg=${s.background_surface}";
        mode-style = "fg=${s.foreground_bright},bg=${s.background_selection}";
        menu-style = "fg=${s.foreground_text},bg=${s.background_surface}";
        menu-selected-style = "fg=${s.foreground_bright},bg=${s.background_selection}";
        menu-border-style = "fg=${s.foreground_border}";
        copy-mode-match-style = "fg=${s.foreground_bright},bg=${s.background_selection}";
        copy-mode-current-match-style = "fg=${onActive},bg=${s.active}";
        clock-mode-colour = s.active;
        display-panes-colour = s.foreground_border;
        display-panes-active-colour = s.active;
      };
    in
    "# vogix: the current theme's colours, by role (generated)\n"
    + lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "set -g ${name} \"${value}\"") options) + "\n";
in
{
  configFile = "vogix.conf";

  reloadMethod = {
    method = "command";
    command = "tmux source-file -q \"$HOME/.config/tmux/vogix.conf\" 2>/dev/null || true";
  };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: conf (palette.semanticOf.${name} colors));
}
