# Every Timer in the desktop QML says why it is a timer (QG4; AR1's
# qml-rules.md): the shell is event-driven, so a timer is the exception and
# carries its kind and reason on the line directly above it:
#
#   // Timer (poll|frame|debounce|timeout): <why>
#
# poll: state with no change event read here, sampled at a stated rate.
# frame: an animation or ballistics clock. debounce: coalesces a burst of
# events. timeout: a deadline (an expiry, a backoff, a fallback).
#
{ pkgs }:

pkgs.runCommand "vogix-desktop-timer-reasons"
{
  src = ../../desktop;
  nativeBuildInputs = [ pkgs.gawk pkgs.findutils ];
} ''
  find $src -name '*.qml' -print0 \
    | xargs -0 awk '
      FNR == 1 { previous = "" }
      /^[[:space:]]*Timer[[:space:]]*\{/ {
        if (previous !~ /^[[:space:]]*\/\/ Timer \((poll|frame|debounce|timeout)\): [^[:space:]]/)
          print FILENAME ":" FNR ": " $0
      }
      { previous = $0 }' | sed "s|^$src/||" > found
  if [ -s found ]; then
    echo "timers without a reason ($(wc -l < found)); put \"// Timer (poll|frame|debounce|timeout): <why>\" directly above each:"
    cat found
    exit 1
  fi
  touch $out
''
