# GTK and Qt palettes from one semantic colour set (#148)
#
# Every scheme is first brought to the snake_case semantic set
# (lib/vogix16.nix): vogix16's own names, base16/base24 by hue, ansi16
# through its base16 fill. One renderer per toolkit file then reads roles
# only, so four schemes never mean four tables.
#
# GTK: libadwaita's named colours as `@define-color` (GTK3 through adw-gtk3,
# and GTK4), plus, for GTK4 only, libadwaita's CSS variables
# (`--window-bg-color`), which libadwaita 1.6 and later style through. Text
# on a filled colour is the candidate that reads at 4.5:1 (appLib.readableOn).
#
# Qt: a qt5ct/qt6ct colour scheme: 21 `#AARRGGBB` values per line in
# QPalette::ColorRole order (WindowText, Button, Light, Midlight, Dark, Mid,
# Text, BrightText, ButtonText, Base, Window, Shadow, Highlight,
# HighlightedText, Link, LinkVisited, AlternateBase, NoRole, ToolTipBase,
# ToolTipText, PlaceholderText), the format qt6ct ships in
# share/qt6ct/colors/*.conf.
{ lib, appLib }:

let
  v16 = import ./vogix16.nix { inherit lib; };
  inherit (appLib) readableOn;

  toSnake = lib.mapAttrs' (n: lib.nameValuePair (builtins.replaceStrings [ "-" ] [ "_" ] n));

  semanticOf = {
    vogix16 = toSnake;
    base16 = v16.semanticFromBase16;
    base24 = v16.semanticFromBase16;
    ansi16 = v16.semanticFromAnsi16;
  };

  # GTK's named colours, by role
  gtkColors = s:
    let
      on = bg: readableOn bg [ s.background s.foreground_bright ];
      filled = name: bg: {
        "${name}_color" = bg;
        "${name}_bg_color" = bg;
        "${name}_fg_color" = on bg;
      };
    in
    filled "accent" s.active
    // filled "destructive" s.danger
    // filled "error" s.danger
    // filled "success" s.success
    // filled "warning" s.warning
    // {
      window_bg_color = s.background;
      window_fg_color = s.foreground_text;
      view_bg_color = s.background;
      view_fg_color = s.foreground_text;
      headerbar_bg_color = s.background_surface;
      headerbar_fg_color = s.foreground_text;
      headerbar_border_color = s.foreground_border;
      headerbar_backdrop_color = s.background;
      sidebar_bg_color = s.background_surface;
      sidebar_fg_color = s.foreground_text;
      sidebar_backdrop_color = s.background;
      secondary_sidebar_bg_color = s.background_surface;
      secondary_sidebar_fg_color = s.foreground_text;
      secondary_sidebar_backdrop_color = s.background;
      card_bg_color = s.background_surface;
      card_fg_color = s.foreground_text;
      dialog_bg_color = s.background_surface;
      dialog_fg_color = s.foreground_text;
      popover_bg_color = s.background_surface;
      popover_fg_color = s.foreground_text;
      thumbnail_bg_color = s.background_surface;
      thumbnail_fg_color = s.foreground_text;
      scrollbar_outline_color = s.background_selection;
    };

  defineColors = s:
    lib.concatStringsSep "\n" (lib.mapAttrsToList (n: v: "@define-color ${n} ${v};") (gtkColors s));

  cssVariables = s:
    ":root {\n"
    + lib.concatStringsSep "\n"
      (lib.mapAttrsToList (n: v: "  --${builtins.replaceStrings [ "_" ] [ "-" ] n}: ${v};") (gtkColors s))
    + "\n}";

  argb = hex: "#ff${lib.toLower (lib.removePrefix "#" hex)}";

  # One QPalette line, in role order
  qtRow = s: { text, muted }:
    let
      onHighlight = readableOn s.active [ s.background s.foreground_bright ];
      roles = [
        text # WindowText
        s.background_surface # Button
        s.background_selection # Light
        s.background_surface # Midlight
        s.background # Dark
        s.foreground_border # Mid
        text # Text
        s.foreground_bright # BrightText
        text # ButtonText
        s.background # Base
        s.background # Window
        s.background # Shadow
        s.active # Highlight
        onHighlight # HighlightedText
        s.link # Link
        s.highlight # LinkVisited
        s.background_surface # AlternateBase
        s.background # NoRole
        s.background_surface # ToolTipBase
        s.foreground_text # ToolTipText
        muted # PlaceholderText
      ];
    in
    lib.concatStringsSep ", " (map argb roles);
in
{
  inherit semanticOf;

  # GTK3 css for one polarity: `@define-color` only. GTK3's parser has no
  # `:root` and no custom properties ("Invalid name of pseudo-class"), and
  # adw-gtk3 styles through the named colours alone.
  gtkCss = s: ''
    /* vogix: the current theme's colours, by role (generated) */
    ${defineColors s}
  '';

  # GTK4 css carrying both polarities. GTK 4.20+ re-reads its user css when
  # the desktop's color-scheme changes, so a day/night switch reaches open
  # windows; another theme reaches new windows.
  gtkCssBoth = dark: light: ''
    /* vogix: both polarities of the current theme, by role (generated) */
    @media (prefers-color-scheme: dark) {
    ${defineColors dark}

    ${cssVariables dark}
    }

    @media (prefers-color-scheme: light) {
    ${defineColors light}

    ${cssVariables light}
    }
  '';

  qtColorScheme = s: ''
    [ColorScheme]
    active_colors=${qtRow s { text = s.foreground_text; muted = s.foreground_comment; }}
    inactive_colors=${qtRow s { text = s.foreground_text; muted = s.foreground_comment; }}
    disabled_colors=${qtRow s { text = s.foreground_comment; muted = s.foreground_comment; }}
  '';
}
