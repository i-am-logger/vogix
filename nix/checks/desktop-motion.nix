# Every animation's duration comes from Motion.qml (decisions/0247 B).
#
# The motion rules (game-designer's 30-motion.md) give each kind of motion its
# duration and curve as a named token, and no plugin writes its own: a
# duration typed into a surface drifts from the rules and from every other
# surface. This check fails on a `duration:` assigned a number literal
# anywhere but Motion.qml. A Timer's `interval:` is not motion and passes, as
# does a duration computed from state (a notification's own timeout).
#
# Exempt, each for its reason:
# - Greeter/sddm/: runs inside SDDM's own QML engine, where the shell's
#   Motion singleton does not exist (the vogix greeter replaces it in v1).
# - DevGallery/: a developer's widget gallery, not a surface a user sees.
{ pkgs }:

pkgs.runCommand "vogix-desktop-motion"
{
  src = ../../desktop;
  nativeBuildInputs = [ pkgs.gnugrep pkgs.findutils ];
} ''
  find $src -name '*.qml' -not -path "$src/Vogix/Motion.qml" \
    -not -path "$src/Greeter/sddm/*" -not -path "$src/DevGallery/*" -print0 \
    | xargs -0 grep -nHE '\bduration\s*:\s*[0-9]' \
    | sed "s|^$src/||" > found || true
  if [ -s found ]; then
    echo "desktop animation durations as literals ($(wc -l < found)); use a Motion token:"
    cat found
    exit 1
  fi
  touch $out
''
