# Every colour the shell paints is a theme role (C0; SH1). A literal colour
# in the desktop QML (a hex string, Qt.rgba, or a named colour) is a colour
# outside the theme: it doesn't follow a theme switch, and as a silent
# fallback it hides a missing role. Colours come from Theme.semantic and
# Tokens.color. `transparent` passes: it is the absence of a colour.
#
# Exempt, each for its reason (as in desktop-units.nix):
# - Greeter/sddm/: runs inside SDDM's own QML engine, without the shell's
#   Theme singleton (the vogix greeter replaces it in v1).
# - DevGallery/: a developer's widget gallery, not a surface a user sees.
{ pkgs }:

pkgs.runCommand "vogix-desktop-colours"
{
  src = ../../desktop;
  nativeBuildInputs = [ pkgs.gnugrep pkgs.findutils ];
} ''
  find $src -name '*.qml' \
    -not -path "$src/Greeter/sddm/*" -not -path "$src/DevGallery/*" -print0 \
    | xargs -0 grep -nHE '"#[0-9a-fA-F]{3,8}"|Qt\.rgba\(|"(black|white|red|green|blue|magenta|yellow|cyan|gray|grey|orange|purple)"' \
    | sed "s|^$src/||" > found || true
  if [ -s found ]; then
    echo "desktop colours outside the theme's roles ($(wc -l < found)); use Theme.semantic or Tokens.color:"
    cat found
    exit 1
  fi
  touch $out
''
