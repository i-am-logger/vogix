# Typed QML properties (QG2; AR1's qml-rules.md): `property var` hides a
# property's type from qmllint and from readers. Its count in the desktop QML
# may only fall: this check fails above `ratchet`, and below it too, so a
# commit that types a property lowers `ratchet` in the same commit.
#
# What is left are JSON-shaped values: desktop.json and theme documents, the
# meter thresholds, mode and launcher tables, and lists of rows parsed from a
# command's output. They wait for a typed reader (QG2b, the architect's design
# call first), so the ratchet can reach 0.
#
# Exempt, each for its reason (as in desktop-units.nix):
# - Greeter/sddm/: runs inside SDDM's own QML engine.
# - DevGallery/: a developer's widget gallery, not a surface a user sees.
#
# The pattern counts every `property var`: readonly, required (a delegate's
# modelData) and default ones too (QG2q), for the count and the typed files.
{ pkgs }:

let
  ratchet = 54;
  # Files typed to their last property (QG2k, QG2g, QG2j2, QG2l1): each must hold none.
  typed = [
    "Notifications/Popups.qml"
    "Services/Notifs.qml"
    "Components/Sparkline.qml"
    "Services/Cava.qml"
    "Services/Peaks.qml"
    "Services/Waveform.qml"
    "plugins/spectrum/SpectrumWidget.qml"
    "Services/SysStat.qml"
    "Services/BarState.qml"
    "Bar/Section.qml"
    "Services/Power.qml"
    "Power/PowerMenu.qml"
    "plugins/batteries/BatteriesWidget.qml"
  ];
in
pkgs.runCommand "vogix-desktop-var-ratchet"
{
  src = ../../desktop;
  nativeBuildInputs = [ pkgs.gnugrep pkgs.findutils ];
} ''
  find $src -name '*.qml' \
    -not -path "$src/Greeter/sddm/*" -not -path "$src/DevGallery/*" -print0 \
    | xargs -0 grep -nHE '^\s*((readonly|required|default) )*property var ' | sed "s|^$src/||" > found || true
  for f in ${toString typed}; do
    if grep "^$f:" found; then
      echo "$f is typed and must hold no \`property var\`"
      exit 1
    fi
  done
  count=$(wc -l < found)
  if [ "$count" -gt ${toString ratchet} ]; then
    echo "$count \`property var\` in desktop QML, above the ratchet of ${toString ratchet}; give the new ones a type:"
    cat found
    exit 1
  fi
  if [ "$count" -lt ${toString ratchet} ]; then
    echo "$count \`property var\` in desktop QML, below the ratchet of ${toString ratchet}: lower ratchet to $count in nix/checks/desktop-var-ratchet.nix"
    exit 1
  fi
  touch $out
''
