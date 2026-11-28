# The resolved key catalog has no duplicate chord (decisions/0229, build time).
# For each of the 8 paradigms, vogix's shipped defaults render as input.json the
# way home-manager writes it, and `vogix input check` fails on a chord bound
# twice in one mode. (At run time the engine drops the later one and keeps the
# keyboard.) A planted duplicate must make the check fail, so it is seen to bite.
{ pkgs
, vogix
}:
let
  inherit (pkgs) lib;
  behavior = import ../modules/behavior { inherit lib pkgs; };
  paradigms = [ "vogix" "i3" "cua" "emacs" "vim" "windows" "macos" "linux" ];
  shipped = paradigm: pkgs.writeText "input-${paradigm}.json"
    (behavior.mkSchemaJSON { keybindings.paradigm = paradigm; });
  planted = pkgs.writeText "input-planted.json" (builtins.toJSON {
    keybindings.paradigm = "vogix";
    modes.app.bindings = {
      first = { key = "super + n"; action = "exec, true"; };
      second = { key = "super + n"; action = "exec, true"; };
    };
  });
in
pkgs.runCommand "vogix-input-catalog" { } ''
  ${lib.concatMapStrings (paradigm: ''
    echo "== ${paradigm}"
    ${vogix}/bin/vogix input check --config ${shipped paradigm}
  '') paradigms}
  if ${vogix}/bin/vogix input check --config ${planted}; then
    echo "input-catalog: the planted duplicate passed; the check does not bite"
    exit 1
  fi
  echo "INPUT-CATALOG-PLANT: the planted duplicate fails, as it must"
  touch $out
''
