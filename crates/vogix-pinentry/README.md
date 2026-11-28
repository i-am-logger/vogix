# vogix-pinentry

The pinentry gpg-agent starts to ask for a smartcard PIN or a key passphrase. It speaks the Assuan protocol on
stdin and stdout through one sans-IO machine (`src/machine.rs`). The PIN lives only in one locked, zeroed page
(`src/secret.rs`), never in the machine.

Design: `docs/research/pe1-vogix-pinentry-shape.md`; research: `docs/research/pe1-vogix-pinentry.md`.
