{ lib, appLib, ... }:
# mpv (#46): the current theme as ~/.config/mpv/vogix.conf: the OSD and the
# window's background (DOCS/man/options.rst: --osd-color,
# --osd-outline-color, --osd-back-color, --background-color). Home Manager's
# mpv.conf includes it when programs.mpv is on (programs.mpv.includes, after
# the user's config; a user's own value for one of these four keys comes back in
# a second include after it); otherwise the user's own mpv.conf
# does (`include="~~/vogix.conf"`). Subtitles keep their own colours. mpv
# reads it at start: running players keep their colours.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  conf = s:
    let
      options = {
        osd-color = s.foreground_text;
        osd-outline-color = s.background;
        osd-back-color = s.background_surface;
        background-color = s.background;
      };
    in
    "# vogix: the current theme's colours, by role (generated)\n"
    + lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "${name}=\"${value}\"") options) + "\n";
in
{
  configFile = "vogix.conf";
  reloadMethod = { method = "none"; };
  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: conf (palette.semanticOf.${name} colors));
}
