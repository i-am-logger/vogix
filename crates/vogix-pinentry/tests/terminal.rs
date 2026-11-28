//! The TTY front end on a pty the test opens: security's guards T1-T6 and the
//! mode rule (auth-surfaces.md §11), each seen from the agent's side and the
//! terminal's.

#![expect(
    clippy::expect_used,
    reason = "a test helper fails its test by panicking with the reason"
)]

use std::io::{BufRead as _, BufReader, Write as _};
use std::process::{Child, ChildStdin, ChildStdout, Command, ExitStatus, Stdio};

use rustix::event::{PollFd, PollFlags, Timespec, poll};
use rustix::fd::OwnedFd;
use rustix::fs::{Mode, OFlags};
use rustix::process::{Pid, Signal};
use rustix::pty::{self, OpenptFlags};
use rustix::termios::{self, LocalModes};

/// How long the screen is watched for what it should show.
const SCREEN_WAIT: Timespec = Timespec {
    tv_sec: 5,
    tv_nsec: 0,
};

/// A pty: the test types on the master side; the pinentry opens the slave.
struct Pty {
    /// The side the test types into and reads the screen from.
    master: OwnedFd,
    /// The slave, held open so its settings can be read.
    slave: OwnedFd,
    /// The slave's name, for OPTION ttyname.
    name: String,
}

/// Opens a pty that belongs to this user.
fn pty() -> Pty {
    let master =
        pty::openpt(OpenptFlags::RDWR | OpenptFlags::NOCTTY | OpenptFlags::CLOEXEC).expect("a pty");
    pty::grantpt(&master).expect("granted");
    pty::unlockpt(&master).expect("unlocked");
    let name = pty::ptsname(&master, Vec::new())
        .expect("its name")
        .into_string()
        .expect("a UTF-8 name");
    let slave = rustix::fs::open(
        name.as_str(),
        OFlags::RDWR | OFlags::NOCTTY | OFlags::CLOEXEC,
        Mode::empty(),
    )
    .expect("its slave");
    Pty {
        master,
        slave,
        name,
    }
}

impl Pty {
    /// Reads the screen until it shows `marker`; fails the test after a wait.
    fn screen_until(&self, marker: &str) -> String {
        let mut shown = Vec::new();
        while !String::from_utf8_lossy(&shown).contains(marker) {
            let mut watched = [PollFd::new(&self.master, PollFlags::IN)];
            let ready = poll(&mut watched, Some(&SCREEN_WAIT)).expect("poll");
            assert!(
                ready > 0,
                "the screen shows {marker:?}; it showed {:?}",
                String::from_utf8_lossy(&shown)
            );
            let mut chunk = [0_u8; 512];
            let count = rustix::io::read(&self.master, &mut chunk).expect("the screen");
            shown.extend_from_slice(chunk.get(..count).unwrap_or_default());
        }
        String::from_utf8_lossy(&shown).into_owned()
    }

    /// Types `keys` on the terminal.
    fn type_keys(&self, keys: &[u8]) {
        let written = rustix::io::write(&self.master, keys).expect("typed");
        assert_eq!(written, keys.len(), "all keys typed");
    }

    /// Whether the terminal echoes what is typed.
    fn echoes(&self) -> bool {
        termios::tcgetattr(&self.slave)
            .expect("its settings")
            .local_modes
            .contains(LocalModes::ECHO)
    }
}

/// The pinentry with gpg-agent's pipes.
struct Agent {
    /// The process.
    child: Child,
    /// What the agent writes.
    stdin: ChildStdin,
    /// What the agent reads.
    stdout: BufReader<ChildStdout>,
}

/// Starts the pinentry with `arguments`, no display unless `display`, and
/// reads its greeting.
fn agent(arguments: &[&str], display: Option<&str>) -> Agent {
    let mut command = Command::new(env!("CARGO_BIN_EXE_vogix-pinentry"));
    let _configured = command
        .args(arguments)
        .env_remove("DISPLAY")
        .env_remove("WAYLAND_DISPLAY")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    if let Some(name) = display {
        let _with_display = command.env("WAYLAND_DISPLAY", name);
    }
    let mut child = command.spawn().expect("the binary starts");
    let stdin = child.stdin.take().expect("its stdin");
    let stdout = BufReader::new(child.stdout.take().expect("its stdout"));
    let mut agent = Agent {
        child,
        stdin,
        stdout,
    };
    assert!(
        agent.hear().starts_with("OK Pleased to meet you"),
        "it greets"
    );
    agent
}

impl Agent {
    /// Sends `lines` as gpg-agent would.
    fn send(&mut self, lines: &str) {
        self.stdin
            .write_all(lines.as_bytes())
            .expect("the agent writes");
    }

    /// The next line the agent reads.
    fn hear(&mut self) -> String {
        let mut line = String::new();
        let _read = self.stdout.read_line(&mut line).expect("a reply");
        line
    }

    /// Hears `count` lines and checks each is OK.
    fn hear_ok(&mut self, count: usize) {
        for _ in 0..count {
            assert_eq!(self.hear(), "OK\n", "the setup is accepted");
        }
    }

    /// Says goodbye and waits for the exit.
    fn bye(mut self) -> ExitStatus {
        self.send("BYE\n");
        self.child.wait().expect("it exits")
    }
}

/// Starts a pinentry with no display, given `pty` as its terminal and a
/// short timeout, the four setup lines heard.
fn on_terminal(pty: &Pty) -> Agent {
    let mut agent = agent(&[], None);
    agent.send(&format!(
        "OPTION ttyname={}\nSETDESC Card 0006%0AUnlock it\nSETERROR Bad try\nSETTIMEOUT 3\n",
        pty.name
    ));
    agent.hear_ok(4);
    agent
}

#[test]
fn a_pin_typed_on_the_terminal_reaches_the_agent_unechoed() {
    let pty = pty();
    let mut agent = on_terminal(&pty);
    agent.send("GETPIN\n");
    let shown = pty.screen_until("PIN: ");
    let (error, description, prompt) = (
        shown.find("Bad try"),
        shown.find("Card 0006"),
        shown.rfind("PIN: "),
    );
    assert!(
        error < description && description < prompt,
        "T3: error, description, prompt in order: {shown:?}"
    );
    assert!(!pty.echoes(), "echo is off while the PIN is typed");
    pty.type_keys(b"123456\n");
    assert_eq!(agent.hear(), "D 123456\n", "the PIN reaches the agent");
    assert_eq!(agent.hear(), "OK\n", "then OK");
    assert!(
        !pty.screen_until("\n").contains("123456"),
        "the PIN is not shown"
    );
    assert!(pty.echoes(), "T6: echo is back after the answer");
    assert!(agent.bye().success(), "BYE is a clean exit");
}

#[test]
fn type_ahead_is_never_the_pin() {
    let pty = pty();
    let mut agent = on_terminal(&pty);
    pty.type_keys(b"rm -rf typed-ahead\n");
    // Its echo means the line discipline holds it, waiting to be read.
    let _echoed = pty.screen_until("typed-ahead");
    agent.send("GETPIN\n");
    let _shown = pty.screen_until("PIN: ");
    pty.type_keys(b"654321\n");
    assert_eq!(
        agent.hear(),
        "D 654321\n",
        "T2: what was typed before the question is dropped"
    );
    assert_eq!(agent.hear(), "OK\n", "then OK");
}

#[test]
fn a_terminal_that_is_not_ours_or_not_a_tty_is_refused() {
    for name in ["/dev/ptmx", "/dev/null"] {
        let mut agent = agent(&[], None);
        agent.send(&format!("OPTION ttyname={name}\nSETTIMEOUT 1\nGETPIN\n"));
        agent.hear_ok(2);
        assert_eq!(
            agent.hear(),
            "ERR 83886165 No pinentry <Pinentry>\n",
            "T1: {name} is refused"
        );
    }
}

#[test]
fn the_timeout_answers_timeout_and_restores_the_terminal() {
    let pty = pty();
    let mut agent = agent(&[], None);
    agent.send(&format!(
        "OPTION ttyname={}\nSETTIMEOUT 1\nGETPIN\n",
        pty.name
    ));
    agent.hear_ok(2);
    assert_eq!(
        agent.hear(),
        "ERR 83886142 Timeout <Pinentry>\n",
        "T4: an unwatched terminal is let go"
    );
    assert!(pty.echoes(), "T6: echo is back");
}

/// A PIN one byte longer than the page holds.
const TOO_LONG: [u8; 257] = [b'7'; 257];

#[test]
fn a_pin_longer_than_the_page_is_refused_not_cut() {
    let pty = pty();
    let mut agent = on_terminal(&pty);
    agent.send("GETPIN\n");
    let _shown = pty.screen_until("PIN: ");
    pty.type_keys(&TOO_LONG);
    pty.type_keys(b"\n");
    assert_eq!(
        agent.hear(),
        "ERR 83886353 Too much data for IPC layer <Pinentry>\n",
        "T5: refused, so the agent asks again"
    );
    assert!(pty.echoes(), "T6: echo is back");
}

#[test]
#[expect(
    clippy::disallowed_methods,
    reason = "the test plays gpg-agent, which sends SIGINT (libassuan assuan-pipe-connect.c:483)"
)]
fn the_agents_sigint_and_a_stop_signal_restore_the_terminal() {
    // SIGINT is the agent's; SIGTERM and SIGQUIT come from outside (pkill, a
    // session manager), and must not leave echo off either.
    for signal in [Signal::INT, Signal::TERM, Signal::QUIT] {
        let pty = pty();
        let mut agent = on_terminal(&pty);
        agent.send("GETPIN\n");
        let _shown = pty.screen_until("PIN: ");
        let pid =
            Pid::from_raw(i32::try_from(agent.child.id()).expect("a pid")).expect("a live pid");
        rustix::process::kill_process(pid, signal).expect("the signal sent");
        assert_eq!(
            agent.hear(),
            "ERR 83886278 Operation fully cancelled <Pinentry>\n",
            "as upstream answers SIGINT: {signal:?}"
        );
        assert!(!agent.child.wait().expect("it exits").success(), "it stops");
        assert!(pty.echoes(), "T6: echo is back after {signal:?}");
    }
}

#[test]
fn a_display_is_an_error_until_the_gui_and_mode_tty_forces_the_terminal() {
    let pty = pty();
    let ask = format!("OPTION ttyname={}\nSETTIMEOUT 3\nGETPIN\n", pty.name);
    let mut shown_a_display = agent(&[], Some("wayland-test"));
    shown_a_display.send(&ask);
    shown_a_display.hear_ok(2);
    assert_eq!(
        shown_a_display.hear(),
        "ERR 83886165 No pinentry <Pinentry>\n",
        "a display is an error, not the terminal"
    );
    let mut forced = agent(&["--mode", "tty"], Some("wayland-test"));
    forced.send(&ask);
    forced.hear_ok(2);
    let _shown = pty.screen_until("PIN: ");
    pty.type_keys(b"42\n");
    assert_eq!(forced.hear(), "D 42\n", "--mode tty asks on the terminal");
    let mut nameless = agent(&["--mode", "tty"], None);
    nameless.send("GETPIN\n");
    assert_eq!(
        nameless.hear(),
        "ERR 83886165 No pinentry <Pinentry>\n",
        "--mode tty without a ttyname is an error"
    );
}

#[test]
fn a_repeated_entry_fails_closed() {
    let pty = pty();
    let mut agent = agent(&[], None);
    agent.send(&format!(
        "OPTION ttyname={}\nSETTIMEOUT 1\nSETREPEAT Repeat:\nGETPIN\n",
        pty.name
    ));
    agent.hear_ok(3);
    assert_eq!(
        agent.hear(),
        "ERR 83886165 No pinentry <Pinentry>\n",
        "no repeat claimed that was not checked"
    );
}
