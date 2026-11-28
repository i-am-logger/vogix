//! A child started through the vogix trampoline runs with an empty signal
//! mask, though its parent blocks the owner's signals (research/vu1.md,
//! decision E): systemd's SIGTERM reaches it.

use nix::sys::signal::{SigSet, Signal};
use std::process::Command;

/// The kernel's mask of a process with nothing blocked, as /proc shows it.
const NOTHING_BLOCKED: &str = "0000000000000000";

#[test]
fn a_child_of_the_trampoline_has_no_signal_blocked() {
    let mut owner_signals = SigSet::empty();
    for signal in [
        Signal::SIGTERM,
        Signal::SIGINT,
        Signal::SIGHUP,
        Signal::SIGCHLD,
    ] {
        owner_signals.add(signal);
    }
    // Blocked on this thread, which the child is spawned from.
    owner_signals
        .thread_block()
        .expect("block the owner's signals");
    let output = Command::new(env!("CARGO_BIN_EXE_vogix"))
        .args(["__exec-unblocked", "/bin/sh", "-c"])
        .arg("while read -r key value; do if [ \"$key\" = SigBlk: ]; then printf '%s' \"$value\"; fi; done < /proc/self/status")
        .output()
        .expect("the trampoline runs");
    owner_signals.thread_unblock().expect("unblock");
    assert!(output.status.success(), "{output:?}");
    assert_eq!(String::from_utf8_lossy(&output.stdout), NOTHING_BLOCKED);
}
