{ lib, appLib, ... }:
# zathura (#18): the current theme as ~/.config/zathura/vogix, `set` lines
# only. Home Manager's zathurarc includes it when programs.zathura is on
# (before the user's extraConfig, so the user's lines win); otherwise the
# user's own zathurarc does (`include vogix`). zathura reads it when a
# window opens: open windows keep their colours.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  inherit (appLib) readableOn;
  conf = s:
    let
      on = fill: readableOn fill [ s.background s.foreground_bright ];
      options = {
        default-bg = s.background;
        default-fg = s.foreground_text;
        statusbar-bg = s.background_surface;
        statusbar-fg = s.foreground_text;
        inputbar-bg = s.background;
        inputbar-fg = s.foreground_text;
        notification-bg = s.background_surface;
        notification-fg = s.foreground_text;
        notification-error-bg = s.danger;
        notification-error-fg = on s.danger;
        notification-warning-bg = s.warning;
        notification-warning-fg = on s.warning;
        highlight-color = s.background_selection;
        highlight-active-color = s.active;
        completion-bg = s.background_surface;
        completion-fg = s.foreground_text;
        completion-highlight-bg = s.active;
        completion-highlight-fg = on s.active;
        index-bg = s.background;
        index-fg = s.foreground_text;
        index-active-bg = s.active;
        index-active-fg = on s.active;
        recolor-lightcolor = s.background;
        recolor-darkcolor = s.foreground_text;
      };
    in
    "# vogix: the current theme's colours, by role (generated)\n"
    + lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "set ${name} \"${value}\"") options) + "\n";
in
{
  configFile = "vogix";
  reloadMethod = { method = "none"; };
  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: conf (palette.semanticOf.${name} colors));
}
