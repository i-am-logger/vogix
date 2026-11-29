# The vogix module's default theme is aware (decision 0279, the owner's pick: "the
# website default that we never added as a theme"). Read from the option itself.
{ pkgs }:
let
  options = import ../modules/home-manager/options.nix { inherit pkgs; inherit (pkgs) lib; };
  theme = options.options.programs.vogix.appearance.theme.default;
in
pkgs.runCommand "vogix-default-theme" { } (
  if theme == "aware" then ''
    echo "the default theme is aware" > $out
  '' else ''
    echo "the default theme is ${theme}, not aware (decision 0279)"
    exit 1
  ''
)
