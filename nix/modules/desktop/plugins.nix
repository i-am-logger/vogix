# The first-party plugins vogix ships (desktop/plugins/<name>/manifest.json,
# schemaVersion 1; V2 §2), read and checked at evaluation. The folder name
# is the plugin's bar layout name and its id is `vogix.<name>`: a QML
# module path cannot hold the id's dot, and a desktop.json layout keeps
# the short names it always had. Trust is not a manifest key: every plugin
# read here is first-party because it is in vogix's own tree.
let
  inherit (builtins) all any attrNames concatMap concatStringsSep elem filter fromJSON head isAttrs isBool isList isString
    lessThan match sort split
    listToAttrs pathExists readDir readFile;
  root = ../../../desktop/plugins;
  folders = attrNames (filter' (_: t: t == "directory") (readDir root));
  filter' = p: s: listToAttrs (map (n: { name = n; value = s.${n}; }) (filter (n: p n s.${n}) (attrNames s)));
  kinds = [ "bar-widget" ];
  # The entryPoints key of each kind (the block names stay camelCase).
  entryKey = { "bar-widget" = "barWidget"; };
  # The host capabilities a plugin may require (V2 §2's closed list).
  capabilities = [ "pipewire" "bluetooth" "upower" "networkmanager" "tailscale" "mpris" "hyprland" ];
  sections = [ "start" "center" "end" ];
  orientations = [ "horizontal" "vertical" ];

  read = name:
    let
      at = "desktop/plugins/${name}/manifest.json";
      file = root + "/${name}/manifest.json";
      m = if pathExists file then fromJSON (readFile file) else throw "${at}: missing";
      bar = m.barWidget or { };
      fail = why: throw "${at}: ${why}";
      known = [ "schemaVersion" "id" "name" "version" "description" "kinds" "entryPoints" "barWidget" "requires" "keepLoaded" "placement" "tokens" ];
      # Variants (P1b1): each names a layout and the property values its widget
      # takes. Every key is declared in barWidget.schema (an enum key takes only
      # its values), and a variant's keys are exactly the entry QML's
      # `required property` names, so each value reaches a property that needs it.
      schema = bar.schema or { };
      variants = bar.variants or { };
      entryText = readFile (root + "/${name}/${m.entryPoints.barWidget}");
      required = map head (filter isList (map (l: match "[[:space:]]*required property [A-Za-z<>]+ ([A-Za-z]+).*" l)
        (filter isString (split "\n" entryText))));
      variantProblems = concatMap
        (v:
          let props = variants.${v}; keys = attrNames props; in
          map (k: "variant ${v}: unknown key ${k} (barWidget.schema declares: ${toString (attrNames schema)})")
            (filter (k: !(schema ? ${k})) keys)
          ++ map (k: "variant ${v}: ${k} = \"${toString props.${k}}\" is not one of ${toString schema.${k}.enum}")
            (filter (k: schema ? ${k} && schema.${k} ? enum && !(elem props.${k} schema.${k}.enum)) keys)
          ++ (if sort lessThan keys != sort lessThan required
          then [ "variant ${v}: keys [${toString keys}] are not the widget's required properties [${toString required}]" ]
          else [ ]))
        (attrNames variants);
    in
    if (m.schemaVersion or null) != 1 then fail "schemaVersion is not 1"
    else if any (k: !(elem k known)) (attrNames m) then fail "unknown key(s): ${toString (filter (k: !(elem k known)) (attrNames m))}"
    else if m.id or null != "vogix.${name}" then fail "id must be \"vogix.${name}\" (the folder's name)"
    else if any (c: elem c [ "." "/" ]) (builtins.genList (i: builtins.substring i 1 name) (builtins.stringLength name)) then fail "the folder name holds a '.' or '/'"
    else if !(all isString [ (m.name or null) (m.version or null) (m.description or null) ]) then fail "name, version and description must be strings"
    else if !(isList (m.kinds or null)) || m.kinds == [ ] || any (k: !(elem k kinds)) m.kinds then fail "kinds must be a non-empty list of ${toString kinds}"
    else if any (k: !isString (m.entryPoints.${entryKey.${k}} or null) || !pathExists (root + "/${name}/${m.entryPoints.${entryKey.${k}}}")) m.kinds then fail "every kind needs an entry point file in entryPoints"
    else if elem "bar-widget" m.kinds && !(isAttrs bar && isString (bar.displayName or null) && isString (bar.category or null) && isBool (bar.allowMultiple or null) && elem (bar.defaultSection or null) sections) then fail "barWidget needs displayName, category, allowMultiple and defaultSection (${toString sections})"
    else if !(elem (bar.orientation or null) ([ null ] ++ orientations)) then fail "barWidget.orientation is neither \"horizontal\" nor \"vertical\""
    else if !(isList (m.requires or [ ])) || any (c: !(elem c capabilities)) (m.requires or [ ]) then fail "requires names a capability outside ${toString capabilities}"
    else if !isBool (m.keepLoaded or false) then fail "keepLoaded must be a boolean"
    else if !(isAttrs variants) || !(isAttrs schema) then fail "barWidget.variants and barWidget.schema must be objects"
    else if variantProblems != [ ] then fail (concatStringsSep "; " variantProblems)
    else m // { layout = name; trust = "first-party"; };

  manifests = listToAttrs (map (n: let m = read n; in { name = m.id; value = m; }) folders);
in
{
  inherit manifests;
  ids = attrNames manifests;
  # Layout name → manifest, for the plugins that render on a bar.
  bar = listToAttrs (map (m: { name = m.layout; value = m; })
    (filter (m: elem "bar-widget" m.kinds) (map (id: manifests.${id}) (attrNames manifests))));
}
