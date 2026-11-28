{ lib, ... }:

# terminal-palette (OSC1): the current theme's ANSI colours, foreground,
# background and cursor as ~/.config/terminal-palette/palette, one
# `<slot> #rrggbb` line each (parsed by src/terminal_palette), from the one
# console mapping (lib/console-palette.nix). A theme switch pushes them to
# this user's open terminals (reload method terminal-palette);
# programs.vogix.terminal-palette.enable = false turns that off.
let
  consolePalette = import ../lib/console-palette.nix { inherit lib; };
  templateNames = lib.mapAttrs' (name: lib.nameValuePair (builtins.replaceStrings [ "-" ] [ "_" ] name));
  backgroundSlot = 0;
  foregroundSlot = 7;
  cursorSlot = 15;
  file = ansi:
    lib.concatStrings (lib.imap0 (index: colour: "color${toString index} ${colour}\n") ansi)
    + "foreground ${builtins.elemAt ansi foregroundSlot}\n"
    + "background ${builtins.elemAt ansi backgroundSlot}\n"
    + "cursor ${builtins.elemAt ansi cursorSlot}\n";
in
{
  configFile = "palette";
  includeHeader = false;
  reloadMethod = { method = "terminal-palette"; };

  schemes = lib.genAttrs (builtins.attrNames consolePalette.slots) (
    scheme: colors: file (consolePalette.fromTemplateColors scheme (templateNames colors))
  );
}
