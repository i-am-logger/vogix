# PE1 research: vogix-pinentry (pinentry-myoslabs, 2026-11-28)

The research note for row PE1, required by decision 0187 before any build. The shape page
(`docs/research/pe1-vogix-pinentry-shape.md`) cites it. Every fact names the file:line, URL or log it
came from. Anything not opened starts with "UNVERIFIED:".

Sources (clones under `~/Code/github`):
- P = gpg/pinentry @3158644f
- A = gpg/libassuan @92587b7b
- E = gpg/libgpg-error @6226580c
- G = gpg/gnupg @cbc457d1 (agent, common, doc)
- W = leon_plickat/wayprompt @66fe8740
- R = dsociative/pinentry-egui @66871697
- REG = the local cargo registry, `~/.cargo/registry/src/index.crates.io-1949cf8c6b5b557f`
- Measurement logs are under `~/Code/logger/.build/pinentry-myoslabs/measure/`.

## 1. The protocol: Assuan as pinentry speaks it

### 1.1 Lines
- **Line length.** ASSUAN_LINELENGTH is 1002, that is 1000 octets plus CR and LF (A src/assuan.h.in:80).
  - Anything longer is a protocol error (A doc/assuan.texi:220,314).
  - The reader returns ASS_LINE_TOO_LONG, or ASS_INCOMPLETE_LINE at EOF (A src/assuan-buffer.c:226-229).
- **Line endings.** Input ends in LF or CRLF, and one trailing CR is stripped (A assuan-buffer.c:201-202).
  The server writes LF only (A :313).
- **Ignored lines.** Empty lines and lines starting with `#` are ignored (A src/assuan-handler.c:886-887).
- **Command names.** An exact match is tried first, then a case-insensitive one. A leading space is
  ASS_SYNTAX. Leading spaces and tabs are stripped from the argument (A assuan-handler.c:659-687).
- **Greeting.** `OK Pleased to meet you, process <pid>` (A src/assuan-listen.c:79,136-140). The client
  checks only the `OK`.
- **Data lines from the server.**
  - Only `%`, CR and LF are escaped, as `%25`, `%0D` and `%0A` in uppercase hex
    (A doc/assuan.texi:266-271; A assuan-buffer.c:378-386).
  - Data is split across several `D` lines near 1000 bytes (A :401-408).
  - The server never sends END (A :504-505). The client decodes any `%XX` (A src/client.c:98-110) and
    tolerates an END (A client.c:340-345).
- **Command arguments.**
  - Pinentry decodes `%XX` only; `+` is not a space (P pinentry/pinentry.c:1257-1272).
  - OPTION values are not decoded, except formatted-passphrase-hint and constraints-hint-short, -long and
    -error-title (P :1219-1250).
- **Text.** All strings are UTF-8 (P doc/pinentry.texi:279-283).

### 1.2 Commands (table P pinentry.c:1949-1969; built-ins A assuan-handler.c:407-417)
- **Strings to store.** SETDESC, SETPROMPT, SETTITLE, SETOK, SETCANCEL, SETNOTOK, SETERROR, SETREPEAT,
  SETREPEATOK and SETREPEATERROR store the decoded string (P :1296-1480).
  - `_` marks an accelerator, and `__` is a literal underscore (P pinentry.texi:309-313).
  - SETERROR is cleared after each GETPIN or CONFIRM (P :1679-1683, 1789-1793).
- **GETPIN.**
  - **PIN entered.** The reply is `D <escaped pin>` then `OK`, sent inside Assuan confidential mode
    (P :1706-1712).
  - **Empty PIN.** A bare `OK` with no D line (P :1702).
  - **Cancelled.** `ERR` CANCELED.
  - **Window closed.** `S BUTTON_INFO close` comes first (P :1694-1695).
  - **SETREPEAT was set.** The front end checks that both entries match, then `S PIN_REPEATED` comes
    before the D line (P :1703-1704).
  - **No prompt set.** The prompt is the default-prompt option, else "PIN:" (P :1665-1669).
- **CONFIRM** `[--one-button] [--focus=ok|cancel]`. OK when confirmed, CANCELED for NOTOK, otherwise
  NOT_CONFIRMED. With one button, any result that isn't an error is OK (P :1758-1810).
- **MESSAGE** is CONFIRM --one-button (P :1814-1818).
  - gpg-agent uses it for popups such as the touch prompt (G agent/call-pinentry.c:2038-2043).
  - It closes them with SIGINT (G :2135-2136; A src/assuan-pipe-connect.c:473-484), so SIGINT is a clean
    dismiss.
- **GETINFO** with `version`, `pid`, `flavor` (may emit `S FEATURES`; the agent reads `tabbing`) and
  `ttyinfo` (P :1859-1912; G call-pinentry.c:672-675). An unknown topic gives ASS_PARAMETER.
- **SETKEYINFO** takes `<x/hexgrip>` or `--clear` and is an opaque cache id (P :1338-1352).
- **SETTIMEOUT** takes seconds; on expiry the result is TIMEOUT (P :1484-1492; tty/pinentry-tty.c:324-326).
- **SETQUALITYBAR[_TT] and SETGENPIN[_TT].** The agent tolerates unknown-command for these four
  (G call-pinentry.c:1199-1204, 1227-1231, 1023-1028), so vogix-pinentry can leave them unimplemented
  with ASS_UNKNOWN_CMD. It must not answer NOT_IMPLEMENTED: the agent aborts on that, which is
  wayprompt's bug (W src/wayprompt-pinentry.zig:381-400).
- **OPTION.** The syntax is `name[ [=] value]`, and a leading `--` is allowed (A assuan-handler.c:77-128).
  - Known names (P pinentry.c:1025-1253): no-grab, grab, ttyname, ttytype, ttyalert, lc-ctype,
    lc-messages, display, owner, parent-wid, touch-file, the default-* labels, invisible-char,
    allow-external-password-cache, formatted-passphrase[-hint], constraints-*.
  - Upstream answers anything else with UNKNOWN_OPTION, and the agent tolerates that for all but four
    names: an error on ttyname, ttytype, lc-ctype or lc-messages aborts the request
    (G call-pinentry.c:470-514).
- **RESET** keeps the agent's per-start options (tty*, lc-*, default-*, grab, owner, timeout,
  constraints-*) and clears the rest (P pinentry.c:66-115, 229-237).
- **BYE** replies `OK closing connection` and exits (A assuan-handler.c:143-155). Stdin EOF ends the
  process the same way (A :882-885; P :2032-2046).
- **NOP, HELP, CANCEL, END** are built in.

### 1.3 Error values on the wire
- A code is composed as `(source & 127) << 24 | code` (E src/gpg-error.h.in:110-145, 349-353).
- pinentry's source is PINENTRY = 5 (P configure.ac:865; E src/err-sources.h.in:37). libassuan's own errors
  use USER_1 = 32 (A src/assuan.c:48).
- The client reads only the number (A client.c:271-272).

| Error | Code | Wire value |
|---|---|---|
| CANCELED | 99 | 83886179 |
| NOT_CONFIRMED | 114 | 83886194 |
| TIMEOUT | 62 | 83886142 |
| UNKNOWN_OPTION | 174 | 83886254 |
| FULLY_CANCELED | 198 | 83886278 |
| ASS_PARAMETER | 280 | 83886360 |
| ASS_UNKNOWN_CMD | 275 | 536871187 |

### 1.4 How gpg-agent drives it
- After a bad PIN the agent sends `SETERROR <msg> (try n of m)` and GETPIN again
  (G call-pinentry.c:1556-1640). The retry count is the agent's and the card's, never the pinentry's
  (auth-surfaces.md §4).
- ASS_TOO_MUCH_DATA turns into a "PIN too long" retry (G :1556-1640).
- WAYLAND_DISPLAY, XDG_SESSION_TYPE and DBUS_SESSION_BUS_ADDRESS arrive as environment variables, not
  OPTIONs (G call-pinentry.c:224-238).
- **TTY.**
  - The gpg client sends `OPTION ttyname=$GPG_TTY`, or ttyname(0) when that is unset (G common/asshelp.c:148-205).
  - The agent passes it on before any SET* (G call-pinentry.c:470-492).
  - ssh-agent requests have no tty of their own. They take the agent's startup tty, or whatever the
    last UPDATESTARTUPTTY copied (G agent/command-ssh.c:3959, 4042; G command.c:3902-3954).
  - Upstream's tty front end opens ttyname for both input and output, and uses the Assuan pipe only when
    no ttyname came (P tty/pinentry-tty.c:530-560).
  - The CLI front end therefore uses ttyname only, never the protocol fds.
  - mynixos's comment on today's pinentry-qt choice names the risk: a curses fallback takes over "whichever
    terminal last ran `updatestartuptty`" (mynixos my/hardware/security-keys/yubico/gpg.nix:290-299).
    §6 settles the fallback.

### 1.5 What other implementations get wrong (lessons as tests)
- **wayprompt.**
  - It sends the PIN unescaped, then END (W :170), so a `%` or LF in a PIN corrupts the reply.
  - Its reader does not handle a partial line (W :116-119).
  - It answers NOT_IMPLEMENTED where the agent needs unknown-command (W :381-400).
- **pinentry-egui** (crate 0.2.1).
  - Its reader breaks on non-UTF-8 input (R src/main.rs:279-283) and trims lines (:284).
  - At GETPIN it drops the ttyname and options the agent set (:325).
  - CONFIRM never returns NOT_CONFIRMED (:337-346).
  - Unknown commands get OK (:355, 364).
  - Lines have no length limit.
- Each of these becomes a conformance test case for the scripted client (§7).

## 5. PIN memory hygiene

### 5.1 The baseline: GnuPG's pinentry
- **Pool.** Secure memory is a 16 KiB pool, mmap'd anonymously and mlock'd (P secmem/secmem.c:87, 190-192, 141-144).
- **Wiping.** Freed memory is wiped 0xff, 0xaa, 0x55, then 0x00, and the pool is wiped at exit (P :386-389, 409-412).
- **PIN buffer.** At least 2048 bytes, grown with secmem_realloc (P pinentry/pinentry.c:645-651).
- **Reply.** Sent under Assuan confidential mode. libassuan wipes its outbound line under that flag (P :1729-1733; A src/assuan-buffer.c:501).
- **Three gaps vogix-pinentry closes:**
  - If mlock fails it only warns "using insecure memory!" and carries on (P secmem.c:122, 158-160).
  - It sets neither PR_SET_DUMPABLE nor RLIMIT_CORE (a grep of P found neither). GnuPG's own `disable_core_dumps` is in G common/sysutils.c:160-180.
  - systemd sets RLIMIT_CORE to infinity (systemd man/systemd-system.conf.xml:274-276), so a pinentry crash can dump.

### 5.2 Safe-Rust building blocks (forbid(unsafe_code) holds in our crate)
- **rustix 1.1.6, safe functions:**
  - `set_dumpable_behavior(DumpableBehavior::NotDumpable)` (REG rustix-1.1.6/src/process/prctl.rs:140, 85-88)
  - `setrlimit(Resource::Core, ..)` (src/process/rlimit.rs:39)
  - `mlockall` / `munlockall` (src/mm/mmap.rs:408, 441)
  - `io::read` / `io::write` on a BorrowedFd (src/io/read_write.rs:39, 69)
  - termios (feature `termios`)
- **rustix 1.1.6, unsafe functions (so out of reach):** `mlock`, `munlock`, `madvise` (DONTDUMP, WIPEONFORK) and `mmap_anonymous` (src/mm/mmap.rs:312, 376; src/mm/madvise.rs:47).
- **zeroize 1.8.2.**
  - The wipe is volatile and fenced (REG zeroize-1.8.2/src/lib.rs:159-176).
  - It does not undo copies left by moves or Vec/String reallocation (:192-205). A fixed array in a Box never reallocates (:571).
  - `[u8; N]` is Zeroize and ZeroizeOnDrop (:369, 379).
- **secrecy 0.10.** Typing and redaction (`SecretBox`, `ExposeSecret`), with no mlock (https://docs.rs/secrecy/latest/secrecy/).
- **Crates rejected for mlock:**
  - memsec: its API is unsafe (https://docs.rs/memsec/latest/memsec/fn.mlock.html).
  - secrets: libsodium-based and "explicitly not panic-safe" (https://github.com/stouset/secrets).
  - seckey: stale, wraps memsec 0.6.
- **RLIMIT_MEMLOCK.** 8 MiB by default (linux include/uapi/linux/resource.h:79; systemd man :272). This host shows 8192 KiB.
  - mlockall(FUTURE) on a GUI process with fonts and buffers risks ENOMEM or SIGSEGV past the limit (https://man7.org/linux/man-pages/man2/mlock.2.html).
  - Locks don't stack: one munlock undoes them all (same page).

### 5.3 The safe mlock path (architect rider (d), V2 §11)
- **The crate.** region 4.0.2 (2026-11-19). It has 22.25M downloads, 3.61M of them recent, and it is maintained
  (crates.io API, saved at `.build/pinentry-myoslabs/measure/logs/region-crates-io.json`). The source read is
  `~/Code/github/darfink/region-rs` at 61ec3c6.
- **`lock` is a safe fn.** `pub fn lock<T>(address: *const T, size: usize) -> Result<LockGuard>` rounds to page
  boundaries and calls mlock (src/lock.rs:35-38; src/os/unix.rs:55-56).
  - It is sound for any address: a bad one only returns an error.
  - The unsafe is inside region, in the one libc call.
- **`LockGuard` munlocks on drop** (src/lock.rs:94-97).
- **Pages are shared.** Locks don't stack, and an unlock covers the whole rounded page. So the secret buffer
  must own its page alone. `#[repr(C, align(4096))]` gives it that.
- **Not checked:** region's entry in RustSec and in the cargo-vet audit sets (no advisory-db clone is here).
  rust-template's `deny` gate checks RustSec on every commit (`deny.toml`, `advisory-db.rev`).
- **Rejected: mlockall.** The rustix call is safe, but the GUI's fonts and buffers press on the 8 MiB limit,
  and allocations past it fail. UNVERIFIED: the size at first frame; the measuring was stopped (§8).
- **Vet R1-R4** (security §11, PE1b 2026-11-28; `.build/pinentry-myoslabs/vet.sh`, `vet.log`):
  - R1: `region = "=4.0.2"`. The Cargo.lock checksum 2b10e978…4c63f1c5 equals the sha256 of the registry's
    region-4.0.2.crate.
  - R2: the registry copy that builds (region-4.0.2/src) is byte-identical to the git checkout at 61ec3c6
    (`diff -r` exit 0). So this section's reading holds for the published crate.
  - R3: crates.io lists darfink as the publisher of 4.0.0-4.0.2 and of 3.0.0-3.0.2
    (`vet-region-versions.json`).
  - R4: our crate reaches region's unsafe only through the safe `lock` (src/lock.rs:35-38), which calls
    `libc::mlock` (src/os/unix.rs:56), and through the guard's drop, which calls `libc::munlock`
    (src/os/unix.rs:63). The unsafe `unlock` (src/lock.rs:68) is never called. region has 98 `unsafe`
    mentions in all; the rest serve query, protect and alloc, which we don't call.

### 5.4 The design this supports (for the shape page)
- **One buffer.** `#[repr(C, align(4096))] SecretPage { pin: [u8; 256], length, reply: [u8; 1024] }`.
  - It sits on `main`'s stack and is never moved (passed as `&mut`). It is locked with
    `region::lock(&page, size_of::<SecretPage>())`, and ZeroizeOnDrop wipes it before the guard unlocks.
  - No allocation and no reallocation, so no stale copies (zeroize lib.rs:192-205).
- **The reply is built in the page itself.**
  - A 256-byte PIN escapes to at most 768 bytes, so `D ` plus 768 plus LF fits one line (A assuan.h.in:80).
  - It is written with `rustix::io::write(stdout, ..)`, never std's buffered Stdout, which would keep an
    unlocked copy.
  - It is wiped right after the write.
- **Startup, first lines of main:**
  1. `set_dumpable_behavior(NotDumpable)`
  2. `setrlimit(Core, 0/0)`
  3. lock the page; failing that is a typed error and the process exits, never a warning (beats P secmem.c:122)
- **The CLI** reads `ttyname` with echo off (rustix termios), straight into `page.pin`.
- **The GUI** feeds key events into `page.pin`. No toolkit text widget, String or clipboard ever holds the PIN.
- **Not covered:** CPU registers and stack temporaries (zeroize lib.rs:212-218), and the copies held by
  gpg-agent and the kernel tty layer.

## 2. Prior art
Read in source for this note:
- **upstream pinentry**: its protocol core (§1) and its tty front end (P tty/pinentry-tty.c)
- **wayprompt**: Zig, layer-shell (W)
- **pinentry-egui**: Rust (R)

Everything else is UNVERIFIED. The survey agent was stopped before it reported (§8). That covers the gtk,
qt, gnome3 and curses front ends, pinentry-rofi, pinentry-bemenu and any fuzzel pinentry.
- **Known from the host config (mynixos my/hardware/security-keys/yubico/gpg.nix:290-301).**
  - pinentry-gnome3 needs the Gcr System Prompter, which this profile turns off. It then falls back to
    curses on whatever terminal last ran `updatestartuptty`.
  - So the host uses pinentry-qt, an ordinary Qt window. It is the UI the owner wants replaced (brief).
- **wayprompt** is the closest model: a layer-shell surface, a pinentry mode, and a small native drawing
  stack. Its protocol faults are in §1.5.
- **Packages kept for the measuring row.** nixpkgs builds of pinentry-qt, pinentry-gnome3, pinentry-bemenu
  0.14.0, pinentry-rofi 3.0.0, wayprompt 0.1.2, fuzzel 1.15.0, pinentry-curses, pinentry-tty and sway
  1.12. They are under `.build/pinentry-myoslabs/measure/bin/`.

## 3. Rust crates for Assuan and pinentry
- **pinentry-egui 0.2.1** is the one Rust pinentry server whose source I read (R). Its faults are in §1.5.
  It is a std-only egui app with no sans-IO core, so there is nothing to reuse.
- **UNVERIFIED:** libpinentry 0.0.1 (vlad-anger/pinentry-rs) calls itself "Not feature complete".
- **UNVERIFIED:** the `pinentry` crate (client side, used by age plugins), and sequoia-ipc's Assuan, which is
  client side too.
- **Conclusion: write the Assuan machine ourselves.**
  - None of these is a no_std, allocation-free server machine, and the client-side ones are the wrong end.
  - The surface is small: about 25 commands (§1.2) and one line format (§1.1).
  - Rust rule 9 (research before building a protocol) is met by §1's reading of the reference
    implementation.

## 4. GUI toolkit options (not measured; see §8)
Hard needs:
- an Overlay layer-shell surface with Exclusive keyboard (auth-surfaces.md C6)
- a short-lived process
- the theme's colour roles read at runtime
- crisp fractional scale
- pulse and blink motion (design-system.md §7)
- no unsafe in our code
- the smallest output is 1920×1080 at scale 1 (decision 0193, relayed by vogix-myoslabs); resolution tests start there, and nothing smaller needs to fit

Hyprland gives an Exclusive layer surface keyboard focus on map, and keeps it on refocus (hyprwm/Hyprland
@efb509937 src/desktop/view/LayerSurface.cpp:184-189; src/managers/input/InputManager.cpp:641,734).

| Option | Layer-shell + Exclusive | GPU needed | Weight | Verdict |
|---|---|---|---|---|
| SCTK 0.21 + tiny-skia 0.12 + fontdue or cosmic-text, wl_shm | yes; Exclusive is documented "for lock screens or password prompts" (docs.rs smithay_client_toolkit::shell::wlr_layer::KeyboardInteractivity) | no | SCTK has 19 direct deps; UNVERIFIED: 40-90 crates in all | **chosen** |
| iced 0.14 + iced_layershell / iced_exwlshell 0.21 | yes (LayerShellSettings; the exwlshell example) | wgpu by default, tiny-skia fallback | the whole iced runtime; iced_layershell is deprecated from 0.20 | heavier, churning |
| Slint 1.19 | no backend; maintainers call it out of scope (slint discussions/1765) | layer-shika uses femtovg + EGL | - | out |
| egui | through SCTK + wgpu or glow only | yes | everything SCTK has, plus more | out |
| GTK4 + gtk4-layer-shell 0.9 | yes (KeyboardMode::Exclusive) | GSK GL/Vulkan, cairo fallback | the GLib/Pango/GSK C stack | heavier |
| one-shot Quickshell (QML) | WlrKeyboardFocus.Exclusive, whose own header says "You CANNOT use this to make a secure lock screen" (quickshell @9b0f339 src/wayland/wlr_layershell/wlr_layershell.hpp:54-59) | Qt Quick | Qt6 plus a QML engine | out for a secret: QString can't be wiped, and its crash handler forks a core dump (src/crash/handler.cpp:90-93) |

Why SCTK + tiny-skia:
- It is the only option that meets every hard need with no GPU and no toolkit runtime. iced, slint and egui
  all reach layer-shell through SCTK anyway.
- First frame is just connect, configure, one CPU raster and attach. That is a claim about structure, not a
  measurement.
- Fractional scale: bind wp_fractional_scale_v1 and wp_viewporter through wayland-protocols, draw at
  logical size × N/120, and set the viewport to the logical size (https://wayland.app/protocols/fractional-scale-v1).
- Pulse and blink: a `wl_surface.frame` callback redraws one small rect.
- The PIN never enters a widget: the core takes key events straight into SecretPage (§5.4).
- The cost is our own layout and drawing code. UNVERIFIED: about 1-2k lines.
- The look stays open: the designers' options draw on the same primitives. There is no GUI code before the
  owner's pick (brief).

### 5.5 The SIGINT path: signal-hook (PE1b)
- **Why.** gpg-agent sends SIGINT when its client goes away (gnupg agent/call-pinentry.c:1319, libassuan
  assuan-pipe-connect.c:483). Its default action would end the process with the terminal's echo still off.
  rustix has no safe sigaction (only the unsafe `kernel_sigprocmask`), so our crate needs one from a crate.
- **The call.** `signal_hook::low_level::pipe::register(SIGINT, OwnedFd)` is a safe fn (signal-hook 0.4.6
  src/low_level/pipe.rs:196).
  - The handler writes one byte to our pipe, and every wait polls it.
  - signal-hook-registry sets SA_RESTART (lib.rs:187). poll still returns EINTR, and the pipe makes the wake
    race-free.
- **Vet, as for region:**
  - R1: `signal-hook = "=0.4.6"`. The lock checksums 49f7447a… (signal-hook) and c4db69cb…
    (signal-hook-registry 1.4.8) equal the registry .crate sha256s.
  - R2: read in the registry copy that builds; no git checkout was read.
  - R3: vorner publishes every listed version of both crates (`vet-signal-hook-versions.json`,
    `vet-signal-hook-registry-versions.json`).
  - R4: the unsafe we reach:
    - pipe.rs:175 `libc::send` (a 0-byte probe)
    - pipe.rs:185 `super::register`
    - the handler's wake (pipe.rs:103-129)
    - the registry's `libc::sigaction` (lib.rs:165-199)
    The registry has 31 `unsafe` mentions in all.
- Only the binary uses it, behind `host`. The library stays no_std, with no signal code.

## 6. The no-display fallback
- security-myoslabs C14: fall back to the TTY when WAYLAND_DISPLAY is unset.
- The host's own lesson (gpg.nix:290-299): a TTY fallback can take over a terminal nobody is watching,
  whenever the request is ssh-agent's and the tty is the stale UPDATESTARTUPTTY one (§1.4).
- **Recommendation (one).** With no display, the TTY mode runs only when gpg-agent sent `OPTION ttyname`.
  It writes the full SETDESC there, so the terminal shows what is asking.
  - With no display and no ttyname, the answer is an error, not a guess.
  - An explicit `--mode tty` forces the TTY.
- Security-myoslabs reviews this at the shape read.

## 7. Testing without a YubiKey
- **A scripted Assuan client** plays gpg-agent. The script is the agent's real order:
  1. the OPTIONs, ttyname first
  2. SETDESC and SETPROMPT
  3. GETPIN
  4. SETERROR and GETPIN again
  5. CONFIRM --one-button, then BYE
- **It checks every reply byte for byte against §1.2-§1.3**, including:
  - the empty PIN (a bare OK)
  - a PIN with `%` and LF (escaped)
  - a 1001-byte line (refused)
  - a partial line split over reads (chunk invariance, as rust-template's property test does)
  - unknown OPTION (UNKNOWN_OPTION) and unknown command (ASS_UNKNOWN_CMD)
  - EOF without BYE
- **The front end is a test double.** The machine is sans-IO, so tests hand it "entered", "cancelled",
  "closed" and "timed out". No terminal or display is needed (C14).
- **Hygiene tests:**
  - the SecretPage is all zeros after drop (C14)
  - a marker PIN never appears in stderr or any log (C8)
  - the process is non-dumpable: /proc/self/status Dumpable is 0, read by the binary's own test
- **End to end with a real gpg-agent** and a scratch GNUPGHOME, no card: `gpg --pinentry-mode ask` on a
  passphrase key, with our binary as `pinentry-program`. That is the real caller, and it needs no YubiKey.

## 8. Not done in this note (stopped at the research cap, 149k, by vogix-myoslabs's budget)
- **Startup time to first frame** of each toolkit and of today's pinentry-qt. The harness design is kept
  for the GUI row:
  - headless sway 1.12, pixman renderer
  - WAYLAND_DEBUG=server timestamps
  - t1 = the first commit after a non-null attach
  - an A/A arm and interleaved rounds
  - The binaries are under `.build/pinentry-myoslabs/measure/bin/`.
  - The GUI row measures the real vogix-pinentry against pinentry-qt end to end, before its look lands.
- The prior-art front ends listed UNVERIFIED in §2, and the Rust crates in §3.
- region's RustSec and cargo-vet status (§5.3; the `deny` gate covers RustSec).
