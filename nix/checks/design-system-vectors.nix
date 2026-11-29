# The design system's conformance vectors (TH3b, MT1b2): every scale in
# vogix-design-system's docs/conformance/vectors.json (8 scales of each
# palette, at ±7 and ±10 steps, each with its polarity), computed by vogix's
# Nix `level` (lib/design-system-v1.nix), and every §8 import vector (each
# derive_bright, and each import_base16 palette with its placed levels),
# computed by the lib's deriveBright and importBase16, must equal the
# reference's hex exactly. It throws while the check is instantiated, so
# `nix flake check --no-build` runs it.
{ pkgs
, vogix16Themes
  # A `level`, `deriveBright` or `importBase16` to check instead of the
  # lib's, for the planted red only.
, level ? null
, deriveBright ? null
, importBase16 ? null
}:

let
  inherit (pkgs) lib;

  designSystem = import ../modules/lib/design-system-v1.nix { inherit lib; };
  levelOf = if level != null then level else designSystem.level;
  deriveBrightOf = if deriveBright != null then deriveBright else designSystem.deriveBright;
  importBase16Of = if importBase16 != null then importBase16 else designSystem.importBase16;
  vectors = lib.importJSON "${vogix16Themes}/docs/conformance/vectors.json";

  failures = lib.concatMap
    (vector:
      let
        got = map (j: levelOf vectors.palettes.${vector.palette} vector.scale j vector.steps vector.polarity)
          (lib.range (-vector.steps) vector.steps);
      in
      lib.optional (got != vector.levels)
        "${vector.palette} ${vector.scale} ±${toString vector.steps}: got ${toString got}, want ${toString vector.levels}")
    vectors.scales
  ++ lib.concatMap
    (vector:
      let got = deriveBrightOf vector.normal vector.polarity; in
      lib.optional (got != vector.bright)
        "derive_bright ${vector.normal} ${vector.polarity}: got ${got}, want ${vector.bright}")
    vectors.derive_bright
  ++ lib.concatMap
    (vector:
      let
        got = importBase16Of vector.input;
        wrong = builtins.filter (slot: got.palette.${slot} or null != vector.output.${slot}) (builtins.attrNames vector.output);
      in
      lib.optional (wrong != [ ] || got.levels != vector.levels)
        "import_base16 ${vector.input.base00}: slots ${toString wrong} differ, levels ${builtins.toJSON got.levels}, want ${builtins.toJSON vector.levels}")
    vectors.import_base16;
  total = builtins.length vectors.scales + builtins.length vectors.derive_bright + builtins.length vectors.import_base16;
in
assert failures == [ ]
  || throw "design-system vectors: ${toString (builtins.length failures)} of ${toString total} differ:\n${lib.concatStringsSep "\n" failures}";
pkgs.runCommand "vogix-design-system-vectors" { } ''
  echo "${toString total} of ${toString total} design-system vectors match (levels, derive_bright, import_base16)" > $out
''
