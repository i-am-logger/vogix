# The design system's conformance vectors for levels (TH3b): every scale in
# vogix-design-system's docs/conformance/vectors.json (8 scales of each
# palette, at ±7 and ±10 steps, each with its polarity), computed by vogix's
# Nix `level` (lib/design-system-v1.nix), must equal the reference's hex
# exactly. It throws while the check is instantiated, so
# `nix flake check --no-build` runs it.
{ pkgs
, vogix16Themes
  # A `level` to check instead of the lib's, for the planted red only.
, level ? null
}:

let
  inherit (pkgs) lib;

  levelOf = if level != null then level else (import ../modules/lib/design-system-v1.nix { inherit lib; }).level;
  vectors = lib.importJSON "${vogix16Themes}/docs/conformance/vectors.json";

  failures = lib.concatMap
    (vector:
      let
        got = map (j: levelOf vectors.palettes.${vector.palette} vector.scale j vector.steps vector.polarity)
          (lib.range (-vector.steps) vector.steps);
      in
      lib.optional (got != vector.levels)
        "${vector.palette} ${vector.scale} ±${toString vector.steps}: got ${toString got}, want ${toString vector.levels}")
    vectors.scales;
  total = builtins.length vectors.scales;
in
assert failures == [ ]
  || throw "design-system vectors: ${toString (builtins.length failures)} of ${toString total} scales differ:\n${lib.concatStringsSep "\n" failures}";
pkgs.runCommand "vogix-design-system-vectors" { } ''
  echo "${toString total} of ${toString total} design-system level vectors match" > $out
''
