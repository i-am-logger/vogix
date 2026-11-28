//! The pinentry gpg-agent starts to ask for a PIN, as a type system and one
//! sans-IO machine.
//!
//! * **Bytes in, lines out.** A [`Splitter`] turns the host's reads into
//!   [`Event`]s, one complete Assuan line at a time, whatever the reads' sizes.
//! * **Events in, effects out.** [`Machine::handle`] takes one [`Event`]; what
//!   the host owes gpg-agent or the person is queued as [`Effect`]s and polled.
//!   No callbacks, no clock, no I/O, no allocation.
//! * **The PIN never enters the machine.** A front end writes it into the
//!   [`SecretPage`], which escapes it in place into its own reply line; the
//!   machine only says when to send it.
//! * **Text is bounded and says so.** A [`Text`] that would overflow is cut at a
//!   character boundary and ends in a visible mark.
//!
//! ```rust
//! use vogix_pinentry::{Answer, Effect, Encoder, Event, Machine, ProcessId, Splitter, Wire};
//!
//! let mut machine = Machine::new(ProcessId::of(7));
//! let mut splitter = Splitter::new();
//! let mut encoder = Encoder::new();
//! let mut sent = Vec::new();
//! let mut wire = Wire::of(b"SETDESC Card%0A0006\nGETPIN\n");
//! loop {
//!     for effect in machine.effects() {
//!         if let Effect::Send(reply) = effect {
//!             sent.extend_from_slice(encoder.encode(reply, &machine));
//!         }
//!     }
//!     machine.clear_effects();
//!     let Some(event) = splitter.push(&mut wire) else { break };
//!     machine.handle(event);
//! }
//! assert_eq!(machine.dialog().description().get(), "Card\n0006");
//! machine.handle(Event::Answer(Answer::Cancelled));
//! let Some(Effect::Send(reply)) = machine.effects().next() else { panic!("a reply") };
//! assert_eq!(encoder.encode(reply, &machine), b"ERR 83886179 Operation cancelled <Pinentry>\n");
//! assert!(sent.starts_with(b"OK Pleased to meet you, process 7\nOK\n"));
//! ```
//!
//! `no_std`, no alloc, `forbid(unsafe_code)`. The binary (feature `host`) is the
//! only part that touches the outside world.

#![no_std]

mod command;
mod machine;
mod memory;
mod reply;
mod text;
mod wire;

pub use machine::{
    Answer, Buttons, Dialog, Effect, Effects, Event, Machine, ProcessId, Repeat, Seconds,
};
pub use memory::{Filled, FreeSpace, LineRead, Overfilled, PinByte, Pushed, SecretPage};
pub use reply::{Datum, Encoder, Reply, Status, WireError};
pub use text::Text;
pub use wire::{Line, Splitter, Wire};
