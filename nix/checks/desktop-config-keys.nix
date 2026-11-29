# desktop.json's keys and Config's typed records stay equal (QG2b): Config
# reads the document through a JsonAdapter, which leaves a key it has no
# property for unread and keeps a property's default when the key is
# missing. Both are silent, so this check fails either way, comparing the
# pinned default document with the record types under desktop/Vogix/.
# A `var` property is the adapter edge (QG2c types those): its key must
# exist, and nothing below it is compared.
{ pkgs }:

pkgs.runCommand "vogix-desktop-config-keys"
{
  pin = ../modules/desktop/desktop-json.pin.json;
  vogix = ../../desktop/Vogix;
  nativeBuildInputs = [ pkgs.jq pkgs.gawk ];
} ''
  props() { grep -oE '^\s*property [A-Za-z<>]+ [a-zA-Z][a-zA-Z0-9]*' | awk '$2 != "Component" {print $2, $3}'; }
  walk() { # type file, path prefix
    props < "$1" | while read -r type name; do
      echo "$2$name" >> qml
      if [ -f "$vogix/$type.qml" ]; then echo "$2$name" >> records; walk "$vogix/$type.qml" "$2$name."; fi
    done
  }
  : > qml; echo "" > records
  awk '/^    JsonAdapter \{/{on=1; next} on && /^    \}/{exit} on' "$vogix/Config.qml" > root.qml
  walk root.qml ""
  : > found
  while read -r p; do
    jq -e --arg p "$p" '($p | split(".")) as $k | getpath($k[:-1]) | has($k[-1])' "$pin" > /dev/null \
      || echo "no key in the pin for Config's $p" >> found
  done < qml
  while read -r r; do
    jq -r --arg r "$r" 'if $r == "" then . else getpath($r | split(".")) end | objects | keys[]' "$pin" | while read -r k; do
      grep -qx "''${r:+$r.}$k" qml || echo "no Config property for the pin's ''${r:+$r.}$k" >> found
    done
  done < records
  if [ -s found ]; then
    echo "desktop.json and Config's records differ ($(wc -l < found)):"
    cat found
    exit 1
  fi
  echo "$(wc -l < qml) keys equal"
  touch $out
''
