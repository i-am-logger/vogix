{ lib, appLib, ... }:

# Helix (#25): the current theme as ~/.config/helix/themes/vogix.toml, and
# `theme = "vogix"` merged into config.toml (programs.helix.settings).
# SIGUSR1 makes a running hx re-read its config and theme.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  inherit (appLib) readableOn;

  # One scope per line, `"scope" = { key = "value", … }`
  line = scope: attrs:
    "\"${scope}\" = { "
    + lib.concatStringsSep ", " (lib.mapAttrsToList
      (k: v: if builtins.isList v then "${k} = [ ${lib.concatMapStringsSep ", " (m: "\"${m}\"") v} ]" else "${k} = \"${v}\"")
      attrs)
    + " }";

  theme = s:
    let
      onActive = readableOn s.active [ s.background s.foreground_bright ];
      scopes = {
        "ui.background" = { bg = s.background; };
        "ui.text" = { fg = s.foreground_text; };
        "ui.text.focus" = { fg = s.foreground_bright; };
        "ui.selection" = { bg = s.background_selection; };
        "ui.cursor" = { fg = onActive; bg = s.active; };
        "ui.cursor.primary" = { fg = onActive; bg = s.active; };
        "ui.cursor.match" = { bg = s.background_selection; modifiers = [ "bold" ]; };
        "ui.cursorline.primary" = { bg = s.background_surface; };
        "ui.linenr" = { fg = s.foreground_comment; };
        "ui.linenr.selected" = { fg = s.foreground_bright; };
        "ui.statusline" = { fg = s.foreground_text; bg = s.background_surface; };
        "ui.statusline.inactive" = { fg = s.foreground_comment; bg = s.background; };
        "ui.popup" = { fg = s.foreground_text; bg = s.background_surface; };
        "ui.window" = { fg = s.foreground_border; };
        "ui.help" = { fg = s.foreground_text; bg = s.background_surface; };
        "ui.menu" = { fg = s.foreground_text; bg = s.background_surface; };
        "ui.menu.selected" = { bg = s.background_selection; };
        "ui.virtual" = { fg = s.foreground_border; };
        "ui.virtual.ruler" = { bg = s.background_surface; };
        comment = { fg = s.foreground_comment; modifiers = [ "italic" ]; };
        keyword = { fg = s.highlight; };
        function = { fg = s.foreground_heading; };
        type = { fg = s.foreground_heading; };
        string = { fg = s.special; };
        constant = { fg = s.notice; };
        operator = { fg = s.foreground_border; };
        "markup.heading" = { fg = s.foreground_heading; modifiers = [ "bold" ]; };
        "markup.link.url" = { fg = s.link; modifiers = [ "underlined" ]; };
        "diff.plus" = { fg = s.success; };
        "diff.minus" = { fg = s.danger; };
        "diff.delta" = { fg = s.warning; };
        error = { fg = s.danger; };
        warning = { fg = s.warning; };
        info = { fg = s.notice; };
        hint = { fg = s.link; };
      };
    in
    lib.concatStringsSep "\n"
      (lib.mapAttrsToList line scopes
      ++ [ "\"diagnostic.error\" = { underline = { color = \"${s.danger}\", style = \"curl\" } }" ]) + "\n";

  scheme = name: colors: { themeFile = theme (palette.semanticOf.${name} colors); };
in
{
  themeFile = "themes/vogix.toml";
  configFile = "config.toml";
  format = "toml";
  settingsPath = "programs.helix.settings";

  reloadMethod = {
    method = "signal";
    signal = "SIGUSR1";
    process_name = "hx";
  };

  settings = {
    theme = "vogix";
  };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ] scheme;
}
