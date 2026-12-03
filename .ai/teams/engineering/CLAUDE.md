# The engineering team, vogix

This team owns building rows: failing test, fix, checks, a commit by path.
- Members, each answering for its own area: `apps/`, `browsers/`, `core/`, `desktop/`, `general/`, `pinentry/`, `plugins/`, `security/`, `shell/`, `terminal/`, `wayland/`.

## How this repo is built
- What drives the shell: quickshell QML renders data vogix produces; layout and colours come from the contract files (desktop.json, theme.json, backgrounds.json, current-mode, input-locks.json), never from the QML.
- A theme switch runs `vogix desktop reload`, which tells the shell to re-read the contract; Qt's file watcher can't see the store-link swap, so nothing waits on it.
- Input: evdev grab, then the pure Router `(keycode, value, now) -> [Effect]`, then uinput and Hyprland IPC; the engine follows Hyprland's active-window event stream.
- Domain types: colours are praxis's semantic keys; a surface colour enters as a `{ slot, alpha }` token resolved against the live theme.
- Checks: `nix flake check` (its VM tests need KVM), qmllint against the pinned quickshell, Qt Quick tests in tests/desktop/.
