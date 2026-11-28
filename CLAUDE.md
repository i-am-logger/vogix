@docs/rust-rules.md

# vogix: this repo's deltas

Nix rules: https://github.com/i-am-logger/mynixos/blob/master/docs/nix-rules.md (must-follow; this repo
adds only what is below). Rust rules: docs/rust-rules.md, vendored from rust-template byte for byte (above).

- vogix is a theme runtime: a Rust daemon and CLI, Nix modules (home-manager, NixOS) and a QML desktop on
  quickshell. Hyprland is spoken through its Lua provider (0.57+); the IPC asks which provider it runs.
- Checks run in cops' watch (releasable.toml); `nix flake check` builds every check. The VM tests
  (desktop-hyprland, theme-switching) need KVM. Display, lock and session changes are tested in the VM
  only, never on a live desktop.
- Commit inside `devenv shell` (the hooks need its toolchain), as a conventional commit, by path:
  `git commit -F msg -- <paths>`. The checkout is shared; never stage, stash or reset others' paths.
  A new file needs `git add -N` before a Nix build sees it.
- Desktop QML: every size is a Metrics unit (checks.desktop-units); pure logic lives in
  desktop/**/lib/*.js with Qt Quick tests in tests/desktop/; qmllint is clean against the pinned
  quickshell. Headless desktop checks set LC_ALL=C.UTF-8.
- Interfaces stay additive: the `colors` names app generators receive are stable, and vogix v1 accepts
  every option mynixos sets today.
- No `unsafe` outside silicon (decision 0109): checks.unsafe-count only falls, to forbid(unsafe_code).
- Red first, and show the red bites: a planted failure's log names a marker proving the plant ran.
- No AI attribution anywhere; commit as git's configured identity.
