# vogix-auth: the session lock's own quickshell config (decision 0239,
# research/F4.md): desktop/Auth (its root, the Lock service and surfaces) with
# the shared Vogix module and data, and nothing that loads from config. The
# plugin registry is left out of the module (P2).
{ lib, runCommand }:

runCommand "vogix-auth-qml"
{
  auth = builtins.path { path = ../../desktop/Auth; name = "vogix-auth-src"; };
  vogix = builtins.path { path = ../../desktop/Vogix; name = "vogix-auth-module-src"; };
  data = builtins.path { path = ../../desktop/data; name = "vogix-auth-data-src"; };
  meta = {
    description = "vogix-auth, the session lock's own quickshell config";
    license = lib.licenses.cc-by-nc-sa-40;
  };
} ''
  cp -r $auth $out
  chmod -R u+w $out
  cp -r $vogix $out/Vogix
  cp -r $data $out/data
  chmod -R u+w $out
  rm $out/Vogix/PluginRegistry.qml
  sed -i '/^singleton PluginRegistry /d' $out/Vogix/qmldir
''
