{ lib, appLib, ... }:

# lazygit (#9): the current theme as ~/.config/lazygit/vogix.yml, gui.theme
# only (JSON, which YAML reads). lazygit loads LG_CONFIG_FILE's comma list
# in order, later files winning (pkg/config/app_config.go); the vogix Home
# Manager module lists vogix.yml before the user's config.yml, so the user's
# own theme keys win. lazygit reads its config at start: a switch reaches
# the next run.
let
  palette = import ../lib/toolkit-palette.nix { inherit lib appLib; };
  inherit (appLib) readableOn;

  theme = s:
    let
      on = bg: readableOn bg [ s.background s.foreground_bright ];
    in
    builtins.toJSON
      {
        gui.theme = {
          activeBorderColor = [ s.active "bold" ];
          inactiveBorderColor = [ s.foreground_border ];
          searchingActiveBorderColor = [ s.warning "bold" ];
          optionsTextColor = [ s.link ];
          selectedLineBgColor = [ s.background_selection ];
          inactiveViewSelectedLineBgColor = [ s.background_surface ];
          cherryPickedCommitFgColor = [ (on s.highlight) ];
          cherryPickedCommitBgColor = [ s.highlight ];
          markedBaseCommitFgColor = [ (on s.notice) ];
          markedBaseCommitBgColor = [ s.notice ];
          unstagedChangesColor = [ s.danger ];
          defaultFgColor = [ s.foreground_text ];
        };
      } + "\n";
in
{
  configFile = "vogix.yml";
  reloadMethod = { method = "none"; };

  schemes = lib.genAttrs [ "vogix16" "base16" "base24" "ansi16" ]
    (name: colors: theme (palette.semanticOf.${name} colors));
}
