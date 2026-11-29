# The vogix module's default theme is aware (decision 0279, the owner's pick), and
# aware loads from the pinned design system: its day and night variants come
# through vogix16-import with every slot base00..base0F. `theme` overrides the
# option's default, for the planted red only.
{ pkgs, vogix16Themes, theme ? null }:
let
  inherit (pkgs) lib;
  options = import ../modules/home-manager/options.nix { inherit pkgs lib; };
  default = options.options.programs.vogix.appearance.theme.default;
  name = if theme == null then default else theme;
  inherit (import ../modules/lib/vogix16.nix { inherit lib; }) baseSlots;
  inherit ((import ../modules/vogix16-import.nix { inherit lib vogix16Themes; })) themes;
  variant = v: themes.${name}.variants.${v} or { };
  colors = v: (variant v).colors or (variant v);
  missing = lib.concatMap (v: map (s: "${v}.${s}") (builtins.filter (s: !((colors v) ? ${s})) baseSlots)) [ "day" "night" ];
  problems =
    lib.optional (theme == null && default != "aware") "the default theme is ${default}, not aware (decision 0279)"
    ++ lib.optional (!(themes ? ${name})) "theme ${name} is not in the pinned design system"
    ++ lib.optional (themes ? ${name} && missing != [ ]) "theme ${name} lacks ${lib.concatStringsSep " " missing}";
in
pkgs.runCommand "vogix-default-theme" { } (
  if problems == [ ] then ''
    echo "the default theme ${name} loads: day and night, base00..base0F each" > $out
  '' else ''
    echo "${lib.concatStringsSep "; " problems}"
    exit 1
  ''
)
