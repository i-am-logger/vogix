# The reload methods config.toml accepts (OSC1a): the same four as vogix's
# ReloadMethod enum (src/config/types.rs). An app module naming another one
# fails at evaluation, not at the first theme switch.
{ lib }:

rec {
  methods = [ "signal" "command" "touch" "none" ];

  check = app: method:
    if builtins.elem method methods then method
    else throw "vogix: app ${app}: unknown reloadMethod.method ${builtins.toJSON method}; expected one of ${lib.concatStringsSep ", " methods}";
}
