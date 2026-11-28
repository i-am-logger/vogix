//! The binary over pipes, as gpg-agent runs it: hardened before it greets,
//! and a conversation read back byte for byte (auth-surfaces.md C14; the
//! PE1 shape §6).

#![expect(
    clippy::expect_used,
    reason = "a test helper fails its test by panicking with the reason"
)]

use std::fs;
use std::io::{BufRead as _, BufReader, Read as _, Write as _};
use std::os::unix::fs::MetadataExt as _;
use std::process::{Child, ChildStdout, Command, Stdio};

/// The greeting's start, before the process id.
const GREETING: &str = "OK Pleased to meet you, process ";

/// The smallest lock: the one secret page.
const PAGE_KIB: u64 = 4;

/// Starts the binary with gpg-agent's pipes and waits for its greeting, which
/// it writes only once hardened.
fn started() -> (Child, BufReader<ChildStdout>, String) {
    let mut child = Command::new(env!("CARGO_BIN_EXE_vogix-pinentry"))
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("the binary starts");
    let mut reader = BufReader::new(child.stdout.take().expect("its stdout"));
    let mut greeting = String::new();
    let _read = reader.read_line(&mut greeting).expect("it greets");
    (child, reader, greeting)
}

/// The number on a `/proc/<pid>/status` line such as `VmLck:  4 kB`.
fn status_kib(status: &str, field: &str) -> u64 {
    let line = status
        .lines()
        .find(|line| line.starts_with(field))
        .expect("the field is there");
    line.split_whitespace()
        .nth(1)
        .and_then(|number| number.parse().ok())
        .expect("a number")
}

#[test]
fn it_is_hardened_before_it_greets() {
    let (mut child, _reader, greeting) = started();
    assert_eq!(
        greeting,
        format!("{GREETING}{}\n", child.id()),
        "the greeting names the process"
    );
    let proc_dir = format!("/proc/{}", child.id());
    let status = fs::read_to_string(format!("{proc_dir}/status")).expect("its status");
    let limits = fs::read_to_string(format!("{proc_dir}/limits")).expect("its limits");
    let owner = fs::metadata(format!("{proc_dir}/status"))
        .expect("its status file")
        .uid();
    drop(child.stdin.take());
    let exit = child.wait().expect("it exits");
    let ours = fs::metadata("/proc/self").expect("our own /proc").uid();
    // proc(5): a non-dumpable process's files belong to root, which a user
    // namespace such as the Nix build sandbox shows as the overflow id.
    assert_ne!(
        owner, ours,
        "non-dumpable: /proc/<pid> no longer belongs to its user"
    );
    let core = limits
        .lines()
        .find(|line| line.starts_with("Max core file size"))
        .expect("the core limit");
    assert_eq!(
        core.split_whitespace().skip(4).take(2).collect::<Vec<_>>(),
        ["0", "0"],
        "core limit 0, soft and hard"
    );
    assert!(
        status_kib(&status, "VmLck:") >= PAGE_KIB,
        "at least the secret page is locked"
    );
    assert!(exit.success(), "the end of input is a clean exit");
}

/// gpg-agent asking two things and saying goodbye.
const AGENT: &[u8] = b"GETINFO flavor\nOPTION ttyname=/dev/pts/9\nBYE\n";

/// What it reads back after the greeting.
const HEARD: &str = "D vogix\nOK\nOK\nOK closing connection\n";

#[test]
fn a_conversation_over_pipes_reads_back_byte_for_byte() {
    let (mut child, mut reader, _greeting) = started();
    child
        .stdin
        .take()
        .expect("its stdin")
        .write_all(AGENT)
        .expect("the agent writes");
    let mut heard = String::new();
    let _read = reader
        .read_to_string(&mut heard)
        .expect("it answers until it closes");
    let exit = child.wait().expect("it exits");
    assert_eq!(heard, HEARD, "the agent reads exactly this");
    assert!(exit.success(), "BYE is a clean exit");
}
