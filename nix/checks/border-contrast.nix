# Spec 17, acceptance 3: under every built-in theme, night and day, the focused
# window's border (`active`, painted by HB1's theme::border) is at least 3:1
# against `background`, design system §6's floor for interface marks. WCAG
# contrast from color.nix; the roles from vogix16.nix, as the runtime maps them.
# The files are read through vogix's own importer, so design-system v1's role
# files give the vogix16 slots the runtime loads (V2A, TH3c).
{ pkgs
, lib
, themesSrc
  # Palettes to check instead of themesSrc's ({ theme.variant = semantic; }),
  # for the planted red only.
, palettes ? null
}:

let
  color = import ../modules/lib/color.nix { inherit lib; };
  v16 = import ../modules/lib/vogix16.nix { inherit lib; };
  floor = 3;

  names = builtins.attrNames (lib.filterAttrs
    (name: kind: kind == "directory" && builtins.pathExists "${themesSrc}/${name}/day.toml")
    (builtins.readDir themesSrc));
  imported = (import ../modules/vogix16-import.nix { inherit lib; vogix16Themes = themesSrc; }).themes;
  load = name: variant: v16.semanticFromBase16 imported.${name}.variants.${variant}.colors;
  checked =
    if palettes != null then palettes
    else lib.genAttrs names (name: lib.genAttrs [ "day" "night" ] (load name));

  rows = lib.concatLists (lib.mapAttrsToList
    (name: variants: lib.mapAttrsToList
      (variant: semantic: { name = "${name}/${variant}"; ratio = color.contrast semantic.active semantic.background; })
      variants)
    checked);
  under = builtins.filter (row: row.ratio < floor) rows;
  shown = row: "${row.name} ${builtins.substring 0 4 (toString row.ratio)}:1";
in
pkgs.runCommand "vogix-border-contrast" { } (
  if under == [ ] then ''
    echo "${toString (builtins.length rows)} theme variants: the focused-window border is >= ${toString floor}:1 in all" > $out
  '' else ''
    echo "the focused-window border (active) is under ${toString floor}:1 against background: ${lib.concatMapStringsSep ", " shown under}"
    exit 1
  ''
)
