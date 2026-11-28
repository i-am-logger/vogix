//! A closed output pipe ends vogix quietly with exit 0 (`vogix … | head`),
//! with no panic message and no signal death (research/vu1.md, decision B).

use std::io::Read;
use std::process::{Command, Stdio};

/// Completion scripts run to hundreds of KiB, far past a pipe's buffer, so
/// closing the reader early always leaves vogix writing into a closed pipe.
const SHELL: &str = "bash";

#[test]
fn a_closed_pipe_ends_vogix_quietly() {
    let mut child = Command::new(env!("CARGO_BIN_EXE_vogix"))
        .args(["completions", SHELL])
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("vogix starts");
    let mut first = [0_u8; 1];
    let mut stdout = child.stdout.take().expect("piped stdout");
    stdout.read_exact(&mut first).expect("vogix writes");
    drop(stdout);
    let output = child.wait_with_output().expect("vogix ends");
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(
        output.status.success(),
        "a closed pipe ended vogix with {:?}; stderr: {stderr}",
        output.status
    );
    assert!(
        !stderr.contains("panicked"),
        "a closed pipe made vogix panic: {stderr}"
    );
}
