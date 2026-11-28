{ lib, appLib, ... }:

# fzf (#38): the current theme as ~/.config/fzf/vogix-colors, one
# `--color=` line. The vogix Home Manager module points
# FZF_DEFAULT_OPTS_FILE at it; fzf reads that file before
# FZF_DEFAULT_OPTS (src/options.go), where Home Manager puts the user's own
# colours, so theirs win. Every fzf run reads the file: a switch reaches the
# next run.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };

  line = s:
    let
      colors = [
        [ "bg" s.background ]
        [ "fg" s.foreground_text ]
        [ "hl" s.active ]
        [ "bg+" s.background_selection ]
        [ "fg+" s.foreground_bright ]
        [ "hl+" s.active ]
        [ "info" s.notice ]
        [ "prompt" s.link ]
        [ "pointer" s.active ]
        [ "marker" s.success ]
        [ "spinner" s.highlight ]
        [ "header" s.foreground_heading ]
        [ "border" s.foreground_border ]
        [ "gutter" s.background ]
      ];
    in
    "--color=" + lib.concatMapStringsSep "," (c: "${builtins.elemAt c 0}:${builtins.elemAt c 1}") colors + "\n";
in
{
  configFile = "vogix-colors";
  reloadMethod = { method = "none"; };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: line (palette.semanticOf.${name} colors));
}
