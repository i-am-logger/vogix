# The shell sizes everything in units, never in literal pixels (#153).
#
# A size written as a pixel literal stays that many logical pixels on every
# output and type root, which is what made surfaces too big at 1080p and
# uneven at 4K. Sizes derive from Metrics (Metrics.u = body / 4, and the type
# tokens), which follow desktop.json's font root, and Qt maps logical pixels
# through each output's scale. This check fails on a size property assigned a
# literal of two or more digits; one-digit literals (hairlines, 1-2 px
# nudges) pass, and hairlines snap through Metrics.hairline.
#
# Exempt, each for its reason:
# - Greeter/sddm/: runs inside SDDM's own QML engine, where the shell's
#   Metrics singleton does not exist (the vogix greeter replaces it in v1).
# - DevGallery/: a developer's widget gallery, not a surface a user sees.
#
# Sizes tuned in pixels are written Metrics.px(n): n at the type root they
# were tuned at (desktop.json's font.reference, whose one home is
# defaults.nix's tunedFontSize, 0241), following the actual root. No reference
# size is written in the QML.
{ pkgs }:

pkgs.runCommand "vogix-desktop-units"
{
  src = ../../desktop;
  # The shipped desktop.json: its bars follow the type root (sizing "tuned"), no fixed px.
  pin = ../modules/desktop/desktop-json.pin.json;
  nativeBuildInputs = [ pkgs.gnugrep pkgs.findutils pkgs.jq ];
} ''
  if grep -rn "REF_BODY" $src; then
    echo "a reference type root is written in the QML: it lives in defaults.nix (tunedFontSize, 0241)"
    exit 1
  fi
  literal=$(jq -r '[.bars | to_entries[] | select(.value.sizing != "tuned") | .key] | join(" ")' $pin)
  [ -z "$literal" ] || {
    echo "the shipped desktop.json sets a literal bar thickness ($literal): leave size unset so it stays tuned"
    exit 1
  }
  props='(width|height|implicitWidth|implicitHeight|Layout\.(preferred|minimum|maximum)(Width|Height)|radius|spacing|rowSpacing|columnSpacing|margins|[a-zA-Z]*Margin|padding|[a-zA-Z]*Padding|pixelSize|size)'
  find $src -name '*.qml' \
    -not -path "$src/Greeter/sddm/*" -not -path "$src/DevGallery/*" -print0 \
    | xargs -0 grep -nHE "^[^/]*\b$props\s*:\s*[0-9]{2,}(\.[0-9]+)?\s*(;|$|//)" \
    | sed "s|^$src/||" > found || true
  if [ -s found ]; then
    echo "desktop sizes in literal pixels ($(wc -l < found)); use Metrics units:"
    cat found
    exit 1
  fi
  touch $out
''
