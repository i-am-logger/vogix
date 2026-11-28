# The bar widget names a layout may place, and which bar orientation each
# renders on, read from the first-party plugins' manifests (plugins.nix). A
# plugin is placed by its short layout name, or by each of its variants'
# names when it declares variants (`barWidget.variants`; its bare name is not
# placeable then). The shell's PluginRegistry, these options and `vogix
# desktop check` read the same manifests, through desktop.json.
let
  inherit (builtins) all attrNames concatMap elem filter length listToAttrs map match;
  plugins = import ./plugins.nix;
  # Layout name → { plugin, orientation?, variant? }.
  entry = m: name: extra: {
    inherit name;
    value = { plugin = m.id; } // (if m.barWidget ? orientation then { inherit (m.barWidget) orientation; } else { }) // extra;
  };
  widgets = listToAttrs (concatMap
    (m:
      if m.barWidget ? variants
      then map (v: entry m v { variant = v; }) (attrNames m.barWidget.variants)
      else [ (entry m m.layout { }) ])
    (map (layout: plugins.bar.${layout}) (attrNames plugins.bar)));
  names = attrNames widgets;
  # Every placeable name, repeats kept: a variant name may not repeat another
  # plugin's layout or variant name (listToAttrs would keep only one).
  allNames = concatMap (m: if m.barWidget ? variants then attrNames m.barWidget.variants else [ m.layout ])
    (map (layout: plugins.bar.${layout}) (attrNames plugins.bar));
  repeated = filter (n: length (filter (x: x == n) allNames) > 1) names;
  orientations = [ "horizontal" "vertical" ];
  orientationOf = n: widgets.${n}.orientation or null;
  # A layout name never contains a dot, so it can never be taken for a plugin id.
  dotted = filter (n: match ".*\\..*" n != null) names;
in
assert all (n: orientationOf n == null || elem (orientationOf n) orientations) names
  || throw "desktop/plugins: a barWidget.orientation is neither \"horizontal\" nor \"vertical\"";
assert repeated == [ ] || throw "desktop/plugins: a layout or variant name is used twice: ${toString repeated}";
assert dotted == [ ] || throw "a bar layout name holds a '.', so it could be read as a plugin id: ${toString dotted}";
{
  inherit widgets names;
  # The names a bar of each orientation may place: every widget not confined
  # to the other one.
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
