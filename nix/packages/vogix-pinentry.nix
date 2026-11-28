# vogix-pinentry: the workspace's pinentry crate, built from the same source and
# vendored dependencies as vogix (nix/packages/vogix.nix), with -p vogix-pinentry.
# Its tests drive the TTY front end on a pty, and the gpg-agent round trip needs
# gpg, so gnupg is a check input.
{ vogix-unwrapped
, gnupg
,
}:

vogix-unwrapped.overrideAttrs (previous: {
  pname = "vogix-pinentry";
  name = "vogix-pinentry-${previous.version}";
  cargoBuildFlags = [ "-p" "vogix-pinentry" ];
  cargoTestFlags = [ "-p" "vogix-pinentry" ];
  nativeCheckInputs = (previous.nativeCheckInputs or [ ]) ++ [ gnupg ];
  meta = previous.meta // {
    description = "The vogix pinentry: gpg-agent's Assuan protocol with a TTY front end";
    mainProgram = "vogix-pinentry";
  };
})
