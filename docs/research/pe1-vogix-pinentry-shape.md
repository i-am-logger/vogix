# PE1 shape: vogix-pinentry (pinentry-myoslabs, 2026-11-28)

For one read each by architect-myoslabs (shape and seams) and security-myoslabs (auth-surfaces.md §8 C14, §9).
Research: `docs/research/pe1-vogix-pinentry.md` (cited as N§). Owner's words (brief): "a new rust application that
does that and looks good"; "support both gui and cli"; "great design options for my review".

## 1. What it is
- A crate in vogix, `crates/vogix-pinentry`. It is a workspace member with `version.workspace = true` and
  `lints.workspace = true` (V2 §11 (a)-(b); core-myoslabs 13f39cc).
- **One package, two targets.**
  - The library is `#![no_std]` with no alloc: the domain types, the Assuan machine and the secret page.
  - The binary is the std edge: stdin/stdout, the tty, startup hardening, and later Wayland.
- One crate, per D0181. Architect: yes.
- **How it runs.** gpg-agent starts it as `pinentry-program`, one short-lived process per request, speaking
  Assuan on stdin/stdout.
- It never talks to the running shell and opens no IPC socket (auth-surfaces.md §9, C14).

## 2. Assuan commands (N§1.2, byte formats N§1.1, error values N§1.3)
| Command | Reply |
|---|---|
| OPTION ttyname, ttytype, lc-ctype, lc-messages, display, grab, no-grab, default-ok, default-cancel, default-prompt, owner, touch-file, allow-external-password-cache, invisible-char | OK. The machine stores the tty and label options and ignores the rest. |
| OPTION, any other name | UNKNOWN_OPTION 83886254 (the agent tolerates it, N§1.2) |
| SETDESC, SETPROMPT, SETTITLE, SETOK, SETCANCEL, SETNOTOK, SETERROR, SETREPEAT, SETREPEATOK, SETREPEATERROR, SETKEYINFO, SETTIMEOUT | OK. The text is %-decoded into fixed storage. SETERROR is cleared after each GETPIN or CONFIRM. |
| GETPIN | `D <escaped>` then OK; a bare OK for an empty PIN; CANCELED 83886179; TIMEOUT 83886142. `S PIN_REPEATED` comes before the D line after a matched repeat, and `S BUTTON_INFO close` before CANCELED when the window was closed. |
| CONFIRM [--one-button], MESSAGE | OK, CANCELED or NOT_CONFIRMED 83886194 |
| GETINFO version, pid, flavor, ttyinfo | `D` then OK; any other topic gives ASS_PARAMETER |
| RESET | OK. The per-start options survive, as upstream's do (N§1.2). |
| CLEARPASSPHRASE | OK. Nothing is cached. |
| BYE, and stdin EOF | `OK closing connection`, then exit |
| NOP | OK |
| SETQUALITYBAR[_TT], SETGENPIN[_TT], any other command | ASS_UNKNOWN_CMD 536871187, which the agent tolerates. It is never NOT_IMPLEMENTED (wayprompt's bug, N§1.5). |

Lines are at most 1002 bytes, LF or CRLF, and a partial line is carried across reads. `#` and empty lines are
skipped.

## 3. One core, two front ends
- **The machine.**
  - `Machine::handle(Event)` takes three events:
    - `Line(Line<'_>)`: borrowed bytes from the host's read
    - `Answer(Answer)`: `Entered`, `Empty`, `Cancelled`, `Closed`, `TimedOut`, `Confirmed` or `NotConfirmed`
    - `End`
  - Effects are polled:
    - `Reply(Reply)`: typed OK, ERR or S lines, encoded by the host into a fixed line buffer
    - `AskPin` or `AskConfirm(Buttons)`: the host reads `machine.dialog()`, a `&Dialog` of fixed-capacity texts
    - `SendPin`
    - `Close`
- **The PIN never enters the machine.**
  - The front end writes keystrokes into the `SecretPage` (§6). `Answer::Entered` carries no data.
  - On `SendPin` the host asks the page to escape itself in place into its own reply area, then writes it with
    one `rustix::io::write`.
- **The CLI front end (this row).**
  - It opens `OPTION ttyname` with rustix, turns echo off with termios and writes the description, SETERROR
    and prompt.
  - It reads bytes straight into `page.pin`, and restores termios on every path.
- **The GUI front end** comes in a later row, after the owner picks a look.
- **Mode choice (N§6).**
  - With a Wayland display: the GUI.
  - With no display and an `OPTION ttyname`: the TTY.
  - With neither: an error.
  - `--mode tty` forces the TTY.
  - Security: please confirm this against C14.

## 4. How the GUI is drawn (N§4; built after the owner's pick)
- **Stack:** smithay-client-toolkit + tiny-skia + a text stack, drawn into wl_shm, with no GPU. One Overlay
  layer-shell surface with Exclusive keyboard (C6).
- **Fractional scale:** wp_fractional_scale_v1 + wp_viewporter.
- **Motion:** pulse and blink by frame callback.
- **Rejected:**
  - iced: deprecated layer-shell crate, wgpu.
  - Slint: no layer-shell.
  - GTK4: a heavy C stack.
  - Quickshell: the PIN would sit in a QString, and its crash handler dumps core (N§4).
- **Looks like vogix.**
  - It reads theme.json's design-system roles at start (V2 §4): background, foreground, active (the field and
    focus), danger (SETERROR), warning (tries left), plus their levels.
  - No colour is a literal. The designers' options pick the layout and motion.
- **Acceptance:** from 1920×1080 at scale 1 up (D0193). Start-to-first-frame is measured against today's
  pinentry-qt, end to end, before the look lands. Unmeasured now (N§8).

## 5. Tested without a YubiKey (N§7)
1. **The scripted Assuan client is the test** (`tests/assuan.rs`). It plays gpg-agent's real order: the
   OPTIONs, SETDESC/SETPROMPT, GETPIN, SETERROR + GETPIN, CONFIRM --one-button, BYE. Every reply is checked
   byte for byte. The cases cover:
   - an empty PIN
   - a PIN with `%` and LF
   - a 1003-byte line
   - one input split at every byte (chunk invariance)
   - an unknown OPTION or command
   - EOF without BYE
   - The front end is a test double, so no display or terminal is needed.
2. **The binary over pipes**, with the CLI on a pty the test opens.
3. **The real caller:** gpg-agent in a scratch GNUPGHOME, on a passphrase key, with our binary as
   `pinentry-program`. No card. PE1 if the budget holds, else PE1b.

## 6. PIN memory hygiene (N§5)
- **The page.** `#[repr(C, align(4096))] SecretPage { pin: [u8; 256], length: PinLength, reply: [u8; 1024] }`.
  - It lives on main's stack, never moved, and is only lent `&mut`. It is ZeroizeOnDrop.
  - It is locked by `region::lock`, which is safe and vetted (N§5.3). The guard drops after the wipe.
  - The unsafe it reaches (R4, N§5.3): `libc::mlock` (region src/os/unix.rs:56) and, on the guard's drop,
    `libc::munlock` (:63). The SIGINT path reaches signal-hook's pipe write and `libc::sigaction` (N§5.5).
  - No Vec and no String, so no stale copies.
- **Startup, first in main:**
  1. `set_dumpable_behavior(NotDumpable)`
  2. `setrlimit(Core, 0/0)`
  3. lock the page. If any step fails, exit with a typed error, never a warning (beats upstream, N§5.1).
- **No PIN in argv or env.**
- **The crate logs nothing.** stderr gets typed, redacted errors only.
- **Tests:**
  - the page is all zero after drop (C14)
  - a marker PIN is absent from stderr (C8)
  - /proc/self/status shows `Dumpable: 0`

## 7. The five principles (D0189)
- **Realtime.**
  - Each event does bounded work: one pass over a line of at most 1002 bytes, no allocation, no wait inside the
    library.
  - The host blocks only on stdin and on the front end. The reply is one write.
  - Gated by an instruction-count bench per command (rust-template's `instructions`), not a claim.
- **Event-driven.**
  - `handle(Event)` in, effects polled out (rust-template pillar 2). No callbacks and no clock.
  - SETTIMEOUT goes out as `Seconds` in the dialog. Expiry comes back as `Answer::TimedOut`.
- **Zero-copy.**
  - Lines are borrowed from the host's read buffer and decoded once into the machine's fixed storage.
  - The PIN is written once, from the tty or key events into the locked page, and escaped in place.
  - The library has no Vec or String.
- **Domain types.**
  - Closed enums for everything on the wire: `Command`, `OptionName`, `Topic`, `Answer`, `Buttons`
    (`One`/`Two`, never bool), `Mode`, `Echo`.
  - `WireError` is built from `(Source, Code)`, so no wire number is a literal.
  - Also `Text<const N>`, `PinLength`, `Seconds`.
- **No primitives.**
  - The public API carries no bare integer, bool or byte slice outside named seams, counted in budgets:
    `Line::of(&[u8])` in, `WireError::get()` for the decimal out, `SecretPage::reply()` for the bytes to write.
  - Tests use the same types.

## 8. Changes outside the crate (one commit, core-myoslabs reads the root diff)
- **Root Cargo.toml:**
  - `members = [".", "crates/vogix-pinentry"]`
  - rust-template's lint set merged into the existing `[workspace.lints.*]` (root `vogix` stays off it until
    VU1)
- **Cargo.lock** in the same commit.
- **nix:**
  - `nix/packages/vogix.nix` fileset gains `crates/`, with `-p vogix` build and test flags.
  - New `nix/packages/vogix-pinentry.nix` (`-p vogix-pinentry`, same src and lock), checked with
    `nix flake check` on the rev.
- **Gate for this crate until cops:**
  - `cargo clippy -p vogix-pinentry --all-targets -- -D warnings`
  - `cargo test -p vogix-pinentry`, plus `--doc`
  - `treefmt --fail-on-change`
  - rust-template's `accountable` checks (budgets, arch, layers) aren't in vogix's devenv; that's an open item
    for release-myoslabs.

## 9. Order, red first
1. Red: `tests/assuan.rs`, against a stub that answers nothing.
2. Domain types and the machine; green.
3. The SecretPage tests, red, then green.
4. The CLI front end and the pty test.
5. The real gpg-agent test (PE1 or PE1b).
6. Path + sha to vogix-myoslabs at landing.

## Questions for the one read
- **architect-myoslabs:**
  - a no_std library plus a std binary in one package
  - the seams in §7
  - the lint block's home in the root
- **security-myoslabs:**
  - the mode rule in §3
  - fail-closed on lock failure
  - whether `region` needs a cargo-vet entry beyond the RustSec gate
