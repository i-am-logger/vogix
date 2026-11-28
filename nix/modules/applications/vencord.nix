{ lib, appLib, ... }:

# Discord through Vencord (#48): a Vencord theme from the current theme's roles
#
# Written to ~/.config/Vencord/themes/vogix.theme.css: configDir names
# Vencord's capitalised directory (the app itself is vencord). Vencord turns a theme
# on from enabledThemes in its own settings.json, so the user picks "vogix"
# once in Settings → Themes. The file is a symlink into current-theme, whose
# path never changes, so a theme switch reaches Discord on its next start.
# vesktop.nix renders the same theme for Vesktop.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  css = scheme: colors:
    let
      s = palette.semanticOf.${scheme} colors;
      # Discord's custom properties, each in its role's meaning
      variables = {
        background-primary = s.background;
        background-secondary = s.background_surface;
        background-secondary-alt = s.background_surface;
        background-tertiary = s.background_surface;
        background-floating = s.background_surface;
        channeltextarea-background = s.background_surface;
        background-modifier-selected = s.background_selection;
        background-modifier-hover = s.background_selection;
        text-normal = s.foreground_text;
        text-muted = s.foreground_comment;
        text-link = s.link;
        header-primary = s.foreground_heading;
        header-secondary = s.foreground_comment;
        interactive-normal = s.foreground_text;
        interactive-hover = s.foreground_bright;
        interactive-active = s.foreground_bright;
        interactive-muted = s.foreground_comment;
        brand-500 = s.active;
        text-positive = s.success;
        text-warning = s.warning;
        text-negative = s.danger;
        status-danger = s.danger;
        scrollbar-thin-thumb = s.foreground_border;
        scrollbar-auto-thumb = s.foreground_border;
      };
    in
    ''
      /**
       * @name vogix
       * @author vogix
       * @version 1.0.0
       * @description The current vogix theme's colours.
       **/
      .theme-light,
      .theme-dark,
      .theme-darker,
      .theme-midnight,
      .visual-refresh {
    ''
    + lib.concatStrings (lib.mapAttrsToList (name: value: "  --${name}: ${value} !important;\n") variables)
    + "}\n";
in
{
  configDir = "Vencord";
  configFile = "themes/vogix.theme.css";
  reloadMethod = { method = "none"; };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ] css;
}
