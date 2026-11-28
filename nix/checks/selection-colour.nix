# One selection colour (SEL1): every design-system v1 variant's semantic map
# carries `selection`, and it is that palette's active[-2], as the design
# system's own `resolve` computes it (vogix-design-system scripts/vogix.py:262).
# The root mode's focused border and the workspace pill both read `selection`.
#
# Nix evaluates vogix's value for each variant through the real import path;
# the design system's Python runs headless inside the build and compares, so
# there is no import from a derivation.
{ pkgs
, vogix16Themes
}:
let
  inherit (pkgs) lib;
  inherit ((import ../modules/vogix16-import.nix { inherit lib vogix16Themes; })) themes;
  inherit (import ../modules/lib/vogix16.nix { inherit lib; }) semanticFromBase16;
  ours = lib.concatMapAttrs
    (theme: entry: lib.mapAttrs'
      (variant: loaded: lib.nameValuePair "${theme}/${variant}"
        ((semanticFromBase16 loaded.colors).selection or "missing"))
      entry.variants)
    themes;
  # The workspace pill joins (SEL1p): its focused fill reads the bar surface token
  # `selection`, and the shipped default points that token at the semantic
  # `selection` slot, so the pill and the border are one colour in every variant.
  pin = builtins.fromJSON (builtins.readFile ../modules/desktop/desktop-json.pin.json);
  pillSlot = pin.surfaces.bar.selection.slot or "missing";
  pillReadsToken = lib.hasInfix "focused ? Tokens.color(\"bar\", \"selection\")"
    (builtins.readFile ../../desktop/plugins/workspaces/Workspaces.qml);
in
pkgs.runCommand "vogix-selection-colour"
{
  nativeBuildInputs = [ pkgs.python3 ];
  ours = builtins.toJSON ours;
  passAsFile = [ "ours" ];
} ''
  ${lib.optionalString (pillSlot != "selection") ''
    echo "the workspace pill: surfaces.bar.selection reads slot ${pillSlot}, want selection"; exit 1
  ''}
  ${lib.optionalString (!pillReadsToken) ''
    echo "the workspace pill: its focused fill does not read Tokens.color(\"bar\", \"selection\")"; exit 1
  ''}
  python3 - "$oursPath" ${vogix16Themes} <<'PY'
  import json, pathlib, sys, tomllib
  sys.path.insert(0, sys.argv[2] + "/scripts")
  import vogix
  ours = json.loads(pathlib.Path(sys.argv[1]).read_text())
  failures = []
  for key, got in sorted(ours.items()):
      theme, variant = key.split("/")
      data = tomllib.loads((pathlib.Path(sys.argv[2]) / theme / f"{variant}.toml").read_text())
      want = vogix.resolve(data["colors"], "active[-2]", polarity=data.get("polarity"))
      if got.lower() != want.lower():
          failures.append(f"{key}: selection is {got}, want active[-2] {want}")
  print(f"selection-colour: {len(ours)} variants, {len(failures)} differ")
  if failures:
      print("\n".join(failures))
      sys.exit(1)
  PY
  touch $out
''
