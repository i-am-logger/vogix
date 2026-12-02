# vogix-accounts: the accounts app's service (vogix-accountsd), built from the
# same source and vendored dependencies as vogix (nix/packages/vogix.nix).
{ vogix-unwrapped }:

vogix-unwrapped.overrideAttrs (previous: {
  pname = "vogix-accounts";
  name = "vogix-accounts-${previous.version}";
  cargoBuildFlags = [ "-p" "vogix-accounts" ];
  cargoTestFlags = [ "-p" "vogix-accounts" ];
  meta = previous.meta // {
    description = "The vogix accounts app's service: each account folder's reading as one typed document";
    mainProgram = "vogix-accountsd";
  };
})
