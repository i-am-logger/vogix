# design-system v1 theme files load as the vogix16 slots, checked at
# evaluation (V2A): it throws while the check is instantiated, so
# `nix flake check --no-build` runs it.
#
# - tests/fixtures/design-system-v1/{yoga,cyber}/{night,day}.toml are
#   vogix-design-system 1.0.0-unstable.6 files (16 role keys). Read through
#   the real importer, each must give the base00..base0F that the design
#   system's reference computes (expected.toml), levels included. The Rust
#   loader's test reads the same fixtures and the same expected table.
# - An old vogix16 file (base00..base0F) still loads unchanged: every slot of
#   the theme input's yoga night is read as it is written.
{ pkgs
, vogix16Themes
}:

let
  inherit (pkgs) lib;

  fixtures = ../../tests/fixtures/design-system-v1;
  importThemes = themes: (import ../modules/vogix16-import.nix { inherit lib; vogix16Themes = themes; }).themes;
  expected = builtins.fromTOML (builtins.readFile (fixtures + "/expected.toml"));

  v1Failures = lib.concatLists (lib.mapAttrsToList
    (name: slots:
      let
        theme = builtins.head (lib.splitString "-" name);
        variant = lib.last (lib.splitString "-" name);
        got = (importThemes fixtures).${theme}.variants.${variant}.colors or { };
      in
      lib.filter (failure: failure != null) (lib.mapAttrsToList
        (slot: hex:
          if (got.${slot} or "missing") == hex then null
          else "${name}: ${slot} is ${got.${slot} or "missing"}, want ${hex}")
        slots))
    expected);

  oldFile = (builtins.fromTOML (builtins.readFile "${vogix16Themes}/yoga/night.toml")).colors;
  oldLoaded = (importThemes vogix16Themes).yoga.variants.night.colors;
  oldFailures = lib.optional (oldLoaded != oldFile) "an old vogix16 file no longer loads as written (yoga night)";

  failures = v1Failures ++ oldFailures;
in
assert failures == [ ]
  || throw "design-system v1: ${toString (builtins.length failures)} failed:\n${lib.concatStringsSep "\n" failures}";
pkgs.runCommand "vogix-design-system-v1" { } ''
  echo "design-system v1 files load as vogix16 slots; old vogix16 files load unchanged"
  touch $out
''
