//! A scripted gpg-agent: each test plays the agent's lines and a front end's
//! answers through the machine, the splitter, the encoder and the secret page
//! together, and checks the bytes the agent would read, byte for byte
//! (docs/research/pe1-vogix-pinentry.md §1, §7).

#![expect(
    clippy::expect_used,
    reason = "a test helper fails its test by panicking with the reason"
)]

use vogix_pinentry::{
    Answer, Effect, Encoder, Event, Machine, PinByte, ProcessId, Pushed, SecretPage, Splitter, Wire,
};

/// The process id the tests' machine reports.
const PROCESS: u32 = 4242;

/// What the transcript shows where the machine closed.
const CLOSED: &[u8] = b"#closed\n";

/// What a front end does when the machine asks.
#[derive(Clone, Copy, Debug)]
enum Step {
    /// Types this PIN and presses Enter.
    Types(&'static [u8]),
    /// Answers this way.
    Answers(Answer),
}

/// Plays `chunks` (the agent's reads) and `steps` (the front end), then the
/// agent's end of the connection; returns what the agent read, and the machine.
fn converse(chunks: &[&[u8]], steps: &[Step]) -> (Vec<u8>, Machine) {
    let mut machine = Machine::new(ProcessId::of(PROCESS));
    let mut splitter = Splitter::new();
    let mut encoder = Encoder::new();
    let mut page = SecretPage::new();
    let mut heard = Vec::new();
    let mut front = steps.iter();
    drain(
        &mut machine,
        &mut encoder,
        &mut page,
        &mut front,
        &mut heard,
    );
    for chunk in chunks {
        let mut wire = Wire::of(chunk);
        while let Some(event) = splitter.push(&mut wire) {
            machine.handle(event);
            drain(
                &mut machine,
                &mut encoder,
                &mut page,
                &mut front,
                &mut heard,
            );
        }
    }
    machine.handle(Event::End);
    drain(
        &mut machine,
        &mut encoder,
        &mut page,
        &mut front,
        &mut heard,
    );
    assert!(front.next().is_none(), "every front-end step was asked for");
    (heard, machine)
}

/// Does what the machine owes, as the host does, until it owes nothing.
fn drain(
    machine: &mut Machine,
    encoder: &mut Encoder,
    page: &mut SecretPage,
    front: &mut core::slice::Iter<'_, Step>,
    heard: &mut Vec<u8>,
) {
    loop {
        let owed: Vec<Effect> = machine.effects().collect();
        if owed.is_empty() {
            return;
        }
        machine.clear_effects();
        for effect in owed {
            match effect {
                Effect::Send(reply) => heard.extend_from_slice(encoder.encode(reply, machine)),
                Effect::SendPin => {
                    heard.extend_from_slice(page.reply());
                    page.wipe();
                }
                Effect::AskPin | Effect::AskConfirm(_) => {
                    let answer = match front.next().expect("the front end has an answer") {
                        Step::Types(pin) => {
                            for byte in *pin {
                                assert_eq!(
                                    page.push(PinByte::of(*byte)),
                                    Pushed::Taken,
                                    "the page takes the PIN"
                                );
                            }
                            if pin.is_empty() {
                                Answer::Empty
                            } else {
                                Answer::Entered
                            }
                        }
                        Step::Answers(answer) => *answer,
                    };
                    machine.handle(Event::Answer(answer));
                }
                Effect::Close => heard.extend_from_slice(CLOSED),
            }
        }
    }
}

/// gpg-agent's order for a card PIN with one wrong try, then a touch message.
const AGENT: &[u8] = b"OPTION ttyname=/dev/pts/9\n\
OPTION ttytype=xterm-256color\n\
OPTION --lc-ctype C.UTF-8\n\
OPTION allow-external-password-cache\n\
OPTION no-such-option\n\
# a comment\n\
SETDESC Please enter the PIN%0A%0ANumber: 0006 12345678\n\
SETPROMPT PIN:\r\n\
GETPIN\n\
SETERROR Bad PIN (try 2 of 3)\n\
getpin\n\
CONFIRM --one-button\n\
GETINFO flavor\n\
GETINFO pid\n\
GETINFO no-such-topic\n\
SETQUALITYBAR\n\
BYE\n";

/// The front end for [`AGENT`]: a wrong PIN, a PIN that needs escaping, OK.
const FRONT: &[Step] = &[
    Step::Types(b"wrong"),
    Step::Types(b"12%45\n6"),
    Step::Answers(Answer::Confirmed),
];

/// What gpg-agent reads back.
const HEARD: &[u8] = b"OK Pleased to meet you, process 4242\n\
OK\nOK\nOK\nOK\n\
ERR 83886254 Unknown option <Pinentry>\n\
OK\nOK\n\
D wrong\nOK\n\
OK\n\
D 12%2545%0A6\nOK\n\
OK\n\
D vogix\nOK\n\
D 4242\nOK\n\
ERR 83886360 IPC parameter error <Pinentry>\n\
ERR 536871187 Unknown IPC command <User defined source 1>\n\
OK closing connection\n\
#closed\n";

#[test]
fn a_card_conversation_reads_back_byte_for_byte() {
    let (heard, _) = converse(&[AGENT], FRONT);
    assert_eq!(
        String::from_utf8_lossy(&heard),
        String::from_utf8_lossy(HEARD),
        "the agent reads exactly this"
    );
}

#[test]
fn every_split_of_the_reads_gives_the_same_conversation() {
    for split in 0..=AGENT.len() {
        let (heard, _) = converse(&[&AGENT[..split], &AGENT[split..]], FRONT);
        assert_eq!(heard, HEARD, "split at byte {split}");
    }
}

#[test]
fn an_empty_pin_is_a_bare_ok_with_no_data_line() {
    let (heard, _) = converse(&[b"GETPIN\n"], &[Step::Types(b"")]);
    assert_eq!(
        heard,
        b"OK Pleased to meet you, process 4242\nOK\n#closed\n".as_slice(),
        "no D line"
    );
}

#[test]
fn cancel_close_and_timeout_each_have_their_error() {
    let steps = [
        Step::Answers(Answer::Cancelled),
        Step::Answers(Answer::Closed),
        Step::Answers(Answer::TimedOut),
    ];
    let (heard, _) = converse(&[b"GETPIN\nGETPIN\nGETPIN\n"], &steps);
    let expected: &[u8] = b"OK Pleased to meet you, process 4242\n\
ERR 83886179 Operation cancelled <Pinentry>\n\
S BUTTON_INFO close\nERR 83886179 Operation cancelled <Pinentry>\n\
ERR 83886142 Timeout <Pinentry>\n\
#closed\n";
    assert_eq!(
        String::from_utf8_lossy(&heard),
        String::from_utf8_lossy(expected),
        "each answer has its own error"
    );
}

#[test]
fn confirm_and_message_answer_as_upstream_does() {
    let steps = [
        Step::Answers(Answer::Confirmed),
        Step::Answers(Answer::NotConfirmed),
        Step::Answers(Answer::Cancelled),
        Step::Answers(Answer::Cancelled),
    ];
    let (heard, _) = converse(&[b"CONFIRM\nCONFIRM\nCONFIRM\nMESSAGE\n"], &steps);
    let expected: &[u8] = b"OK Pleased to meet you, process 4242\n\
OK\n\
ERR 83886194 Not confirmed <Pinentry>\n\
ERR 83886179 Operation cancelled <Pinentry>\n\
OK\n\
#closed\n";
    assert_eq!(
        String::from_utf8_lossy(&heard),
        String::from_utf8_lossy(expected),
        "pinentry.c:1786-1810"
    );
}

#[test]
fn a_matched_repeat_is_reported_before_the_pin() {
    let (heard, _) = converse(&[b"SETREPEAT Repeat:\nGETPIN\n"], &[Step::Types(b"123456")]);
    assert_eq!(
        heard,
        b"OK Pleased to meet you, process 4242\nOK\nS PIN_REPEATED\nD 123456\nOK\n#closed\n"
            .as_slice(),
        "S PIN_REPEATED first"
    );
}

/// A line one byte past Assuan's 1000.
const LONG_LINE: [u8; 1001] = [b'A'; 1001];

#[test]
fn a_line_past_the_limit_is_refused_and_the_next_line_still_works() {
    let (heard, _) = converse(&[&LONG_LINE, b"\nnop\n"], &[]);
    let expected: &[u8] = b"OK Pleased to meet you, process 4242\n\
ERR 536871175 Line passed to IPC too long <User defined source 1>\n\
OK\n#closed\n";
    assert_eq!(
        String::from_utf8_lossy(&heard),
        String::from_utf8_lossy(expected),
        "refused, then recovered"
    );
}

#[test]
fn a_line_starting_with_a_space_is_a_syntax_error() {
    let (heard, _) = converse(&[b" NOP\n"], &[]);
    assert_eq!(heard, b"OK Pleased to meet you, process 4242\nERR 536871188 IPC syntax error <User defined source 1>\n#closed\n".as_slice(), "syntax");
}

#[test]
fn the_end_of_input_without_bye_closes_without_a_reply() {
    let (heard, _) = converse(&[b"NOP\n"], &[]);
    assert_eq!(
        heard,
        b"OK Pleased to meet you, process 4242\nOK\n#closed\n".as_slice(),
        "closed, no OK closing"
    );
}

#[test]
fn seterror_is_cleared_by_the_question_and_reset_keeps_the_tty() {
    let (_, machine) = converse(
        &[b"OPTION ttyname /dev/pts/3\nSETDESC Card\nSETERROR Bad PIN\nGETPIN\nRESET\n"],
        &[Step::Answers(Answer::Cancelled)],
    );
    assert_eq!(
        machine.dialog().error().get(),
        "",
        "SETERROR is cleared after GETPIN"
    );
    assert_eq!(
        machine.dialog().description().get(),
        "",
        "RESET clears the texts"
    );
    assert_eq!(
        machine.tty_name().get(),
        "/dev/pts/3",
        "RESET keeps the tty"
    );
}

/// A description longer than the dialog holds.
const LONG_DESCRIPTION: [u8; 600] = [b'x'; 600];

#[test]
fn a_description_too_long_to_hold_is_cut_visibly() {
    let mut line = b"SETDESC ".to_vec();
    line.extend_from_slice(&LONG_DESCRIPTION);
    line.push(b'\n');
    let (heard, machine) = converse(&[&line], &[]);
    let shown = machine.dialog().description().get();
    assert!(shown.ends_with('\u{2026}'), "the cut is marked");
    assert!(shown.len() <= 512, "it fits the dialog");
    assert_eq!(
        heard,
        b"OK Pleased to meet you, process 4242\nOK\n#closed\n".as_slice(),
        "still OK"
    );
}

/// One byte more than the page holds.
const TOO_LONG_PIN: [u8; 257] = [b'7'; 257];

#[test]
fn a_full_page_refuses_the_next_byte_rather_than_cut_the_pin() {
    let mut page = SecretPage::new();
    let pushed: Vec<Pushed> = TOO_LONG_PIN
        .iter()
        .map(|byte| page.push(PinByte::of(*byte)))
        .collect();
    assert_eq!(
        pushed.last(),
        Some(&Pushed::Full),
        "the 257th byte is refused"
    );
    assert!(
        pushed
            .iter()
            .rev()
            .skip(1)
            .all(|outcome| *outcome == Pushed::Taken),
        "the first 256 are taken"
    );
}

#[test]
fn the_page_is_blank_once_wiped() {
    let mut page = SecretPage::new();
    for byte in b"123456" {
        assert_eq!(page.push(PinByte::of(*byte)), Pushed::Taken, "taken");
    }
    assert!(!page.reply().is_empty(), "the reply is built in the page");
    page.wipe();
    assert!(page.is_blank(), "pin, reply and length are all zero");
}
