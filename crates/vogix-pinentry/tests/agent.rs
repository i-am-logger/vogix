//! The real caller: gpg-agent in a scratch GNUPGHOME, with this binary as its
//! `pinentry-program`, unlocking a passphrase key to sign (the PE1 shape
//! §5.3). The test plays the person: it types the passphrase on a pty, so no
//! secret source is built into the code. No card is needed.

#![expect(
    clippy::expect_used,
    reason = "a test helper fails its test by panicking with the reason"
)]

use std::fs;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use rustix::event::{PollFd, PollFlags, Timespec, poll};
use rustix::fd::OwnedFd;
use rustix::fs::{Mode, OFlags};
use rustix::pty::{self, OpenptFlags};

/// The test key's passphrase, typed on the pty like a person would.
const PASSPHRASE: &str = "correct horse battery staple";

/// The test key's user id.
const USER_ID: &str = "PE1b round trip <round-trip@vogix.invalid>";

/// How long the screen is watched for the agent's prompt.
const SCREEN_WAIT: Timespec = Timespec {
    tv_sec: 10,
    tv_nsec: 0,
};

/// What the agent writes as its passphrase prompt (gnupg `agent/call-pinentry.c`).
const PROMPT: &str = "Passphrase:";

/// A fresh GNUPGHOME whose agent runs this pinentry, keeps no passphrase
/// cached, and gives up after ten seconds.
fn scratch_home() -> PathBuf {
    let home = Path::new(env!("CARGO_TARGET_TMPDIR")).join("gnupg-round-trip");
    let _gone = fs::remove_dir_all(&home);
    fs::create_dir_all(&home).expect("a scratch GNUPGHOME");
    let _locked = Command::new("chmod")
        .arg("700")
        .arg(&home)
        .status()
        .expect("chmod");
    let conf = format!(
        "pinentry-program {}\nallow-loopback-pinentry\ndefault-cache-ttl 0\nmax-cache-ttl 0\npinentry-timeout 10\n",
        env!("CARGO_BIN_EXE_vogix-pinentry")
    );
    fs::write(home.join("gpg-agent.conf"), conf).expect("gpg-agent.conf");
    home
}

/// gpg with `home`, no display, and the pty as its terminal.
fn gpg(home: &Path, tty: &str) -> Command {
    let mut command = Command::new("gpg");
    let _configured = command
        .env("GNUPGHOME", home)
        .env("GPG_TTY", tty)
        .env_remove("DISPLAY")
        .env_remove("WAYLAND_DISPLAY")
        .env_remove("GPG_AGENT_INFO")
        .args(["--batch", "--yes", "--quiet"]);
    command
}

/// Stops the scratch agent.
fn kill_agent(home: &Path) {
    let _stopped = Command::new("gpgconf")
        .env("GNUPGHOME", home)
        .args(["--kill", "gpg-agent"])
        .status();
}

/// Reads the pty until it shows `marker`; fails the test after a wait.
fn screen_until(master: &OwnedFd, marker: &str) -> String {
    let mut shown = Vec::new();
    while !String::from_utf8_lossy(&shown).contains(marker) {
        let mut watched = [PollFd::new(master, PollFlags::IN)];
        let ready = poll(&mut watched, Some(&SCREEN_WAIT)).expect("poll");
        assert!(
            ready > 0,
            "the screen shows {marker:?}; it showed {:?}",
            String::from_utf8_lossy(&shown)
        );
        let mut chunk = [0_u8; 512];
        let count = rustix::io::read(master, &mut chunk).expect("the screen");
        shown.extend_from_slice(chunk.get(..count).unwrap_or_default());
    }
    String::from_utf8_lossy(&shown).into_owned()
}

#[test]
fn gpg_agent_unlocks_a_key_through_the_terminal_and_signs() {
    let home = scratch_home();
    let master =
        pty::openpt(OpenptFlags::RDWR | OpenptFlags::NOCTTY | OpenptFlags::CLOEXEC).expect("a pty");
    pty::grantpt(&master).expect("granted");
    pty::unlockpt(&master).expect("unlocked");
    let tty = pty::ptsname(&master, Vec::new())
        .expect("its name")
        .into_string()
        .expect("a UTF-8 name");
    let _slave = rustix::fs::open(
        tty.as_str(),
        OFlags::RDWR | OFlags::NOCTTY | OFlags::CLOEXEC,
        Mode::empty(),
    )
    .expect("its slave");

    let mut generate = gpg(&home, &tty)
        .args([
            "--pinentry-mode",
            "loopback",
            "--passphrase-fd",
            "0",
            "--quick-gen-key",
            USER_ID,
            "ed25519",
            "sign",
            "never",
        ])
        .stdin(Stdio::piped())
        .spawn()
        .expect("gpg generates the key");
    generate
        .stdin
        .take()
        .expect("its stdin")
        .write_all(PASSPHRASE.as_bytes())
        .expect("the passphrase");
    assert!(
        generate.wait().expect("it ends").success(),
        "the key exists"
    );
    kill_agent(&home);

    let data = home.join("data.txt");
    let signature = home.join("data.txt.asc");
    fs::write(&data, "signed through vogix-pinentry\n").expect("the data");
    let mut sign = gpg(&home, &tty)
        .args([
            "--pinentry-mode",
            "ask",
            "--local-user",
            USER_ID,
            "--armor",
            "--output",
        ])
        .arg(&signature)
        .arg("--detach-sign")
        .arg(&data)
        .spawn()
        .expect("gpg signs");
    let shown = screen_until(&master, PROMPT);
    assert!(
        shown.contains("PE1b round trip"),
        "the agent's description names the key: {shown:?}"
    );
    let typed = format!("{PASSPHRASE}\n");
    let written = rustix::io::write(&master, typed.as_bytes()).expect("typed");
    assert_eq!(written, typed.len(), "the passphrase is typed");
    let signed = sign.wait().expect("gpg ends");
    let verified = gpg(&home, &tty)
        .arg("--verify")
        .arg(&signature)
        .arg(&data)
        .status()
        .expect("gpg verifies");
    kill_agent(&home);
    assert!(
        signed.success(),
        "gpg-agent took the passphrase from vogix-pinentry and signed"
    );
    assert!(verified.success(), "the signature verifies");
}
