# The bar widget registry the shell renders from, read as data: the names a
# layout may place and which bar orientation each renders on. Two sources
# while widgets move into plugins (V2 §2): the first-party plugins'
# manifests (plugins.nix; each placed by its short layout name) and the
# legacy table desktop/Bar/widgets/registry.json for the widgets not moved
# yet. The shell's Section, these options and `vogix desktop check` read
# the same facts.
let
  inherit (builtins) all attrNames elem fromJSON readFile filter listToAttrs mapAttrs;
  legacy = (fromJSON (readFile ../../../desktop/Bar/widgets/registry.json)).widgets;
  plugins = import ./plugins.nix;
  fromPlugins = mapAttrs (_: m: { plugin = m.id; } // (if m.barWidget ? orientation then { inherit (m.barWidget) orientation; } else { })) plugins.bar;
  widgets = legacy // fromPlugins;
  names = attrNames widgets;
  orientations = [ "horizontal" "vertical" ];
  # The one bar orientation a widget renders on; null, it renders on both.
  orientationOf = n: widgets.${n}.orientation or null;
  # A short name never contains a dot, so it can never be taken for a
  # plugin id (`vogix.<name>`, or a third-party id).
  dotted = filter (n: builtins.match ".*\\..*" n != null) names;
  clashes = filter (n: legacy ? ${n}) (attrNames fromPlugins);
in
assert all (n: orientationOf n == null || elem (orientationOf n) orientations) names
  || throw "desktop/Bar/widgets/registry.json: an orientation is neither \"horizontal\" nor \"vertical\"";
assert clashes == [ ] || throw "a plugin's layout name is also in desktop/Bar/widgets/registry.json: ${toString clashes}";
assert dotted == [ ] || throw "a bar layout name holds a '.', so it could be read as a plugin id: ${toString dotted}";
{
  inherit widgets names;
  # The names a bar of each orientation may place: every widget the
  # registry does not confine to the other one.
  placeable = listToAttrs (map
    (o: {
      name = o;
      value = filter (n: elem (orientationOf n) [ null o ]) names;
    })
    orientations);
  # The orientation of the bar on a screen edge.
  edgeOrientation = edge: if edge == "left" || edge == "right" then "vertical" else "horizontal";
  # A bar places the custom cell `<name>` as `custom/<name>`.
  customPattern = "custom/[A-Za-z0-9_-]+";
}
