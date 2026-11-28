# A panel shows state; it never loads it (the owner's screen-reflects-state
# rule; QG3). Panels are created when they open, so a load in a panel's
# Component.onCompleted or onVisibleChanged runs because the user looked,
# not because the thing changed. The data's own service loads it on its
# lifecycle (startup, a poll, an event), and the panel binds to the result.
# This check fails on a panel handler, on one line or in a block, that starts
# a process (`.running = true`) or calls a load (`.refresh()`, `.reload()`,
# `.load()`). Starting a device scan the user asked for by opening the panel
# (Bluetooth discovery, a Wi-Fi scan) is not a load of state and passes.
{ pkgs }:

pkgs.runCommand "vogix-desktop-no-load-on-show"
{
  src = ../../desktop/Panels;
  nativeBuildInputs = [ pkgs.gawk pkgs.findutils ];
} ''
  find $src -name '*.qml' -print0 | xargs -0 awk '
    FNR == 1 { inside = 0; depth = 0 }
    {
      line = $0
      if (!inside && line ~ /(Component\.onCompleted|onVisibleChanged)[[:space:]]*:/) {
        inside = 1; depth = 0; single = (line !~ /:[[:space:]]*\{[[:space:]]*$/)
      }
      if (inside) {
        if (line ~ /\.running[[:space:]]*=[[:space:]]*true|\.(refresh|reload|load)\(\)/)
          print FILENAME ":" FNR ": " line
        n = gsub(/\{/, "{", line); m = gsub(/\}/, "}", line); depth += n - m
        if (single || depth <= 0) inside = 0
      }
    }' | sed "s|^$src/|Panels/|" > found
  if [ -s found ]; then
    echo "panels that load on show ($(wc -l < found)); load in the service, bind in the panel:"
    cat found
    exit 1
  fi
  touch $out
''
