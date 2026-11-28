//! The one place the PIN lives: a page of its own, never copied, wiped on drop.

use core::fmt;

use zeroize::{Zeroize, ZeroizeOnDrop};

/// The longest PIN or passphrase the page holds.
const PIN_LIMIT: usize = 256;

/// The reply line: "D ", the PIN with every byte escaped at worst into three,
/// and LF.
const REPLY_LIMIT: usize = 1024;

/// One byte a front end read from the person.
#[derive(Clone, Copy, PartialEq, Eq)]
pub struct PinByte(u8);

impl fmt::Debug for PinByte {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("PinByte(..)")
    }
}

impl PinByte {
    /// The seam where a typed byte enters.
    #[must_use]
    pub const fn of(byte: u8) -> Self {
        Self(byte)
    }
}

/// Whether the page took a byte.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Pushed {
    /// Taken.
    Taken,
    /// The page is full: the front end refuses the entry, since a cut PIN
    /// would spend one of the card's tries.
    Full,
}

/// The PIN and the line that carries it, in one page-aligned block.
///
/// It is meant to sit on `main`'s stack, lent out as `&mut`, never moved,
/// with its page locked in RAM by the host. No part of the PIN is ever
/// copied elsewhere: the reply is escaped from `pin` into `reply` inside the
/// page itself. Dropping it wipes all of it.
///
/// ```rust
/// use vogix_pinentry::{PinByte, Pushed, SecretPage};
///
/// let mut page = SecretPage::new();
/// for byte in b"1%2\n" {
///     assert_eq!(page.push(PinByte::of(*byte)), Pushed::Taken);
/// }
/// assert_eq!(page.reply(), b"D 1%252%0A\n");
/// page.wipe();
/// assert!(page.is_blank());
/// ```
#[derive(Zeroize, ZeroizeOnDrop)]
#[repr(C, align(4096))]
pub struct SecretPage {
    /// The PIN's bytes, of which the first `length` are entered.
    pin: [u8; PIN_LIMIT],
    /// The reply line, built by [`SecretPage::reply`].
    reply: [u8; REPLY_LIMIT],
    /// How many bytes of `pin` are entered.
    length: usize,
}

impl fmt::Debug for SecretPage {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("SecretPage(..)")
    }
}

impl Default for SecretPage {
    fn default() -> Self {
        Self::new()
    }
}

impl SecretPage {
    /// An empty page.
    #[must_use]
    pub const fn new() -> Self {
        Self {
            pin: [0; PIN_LIMIT],
            reply: [0; REPLY_LIMIT],
            length: 0,
        }
    }

    /// Appends one byte of the PIN.
    pub fn push(&mut self, byte: PinByte) -> Pushed {
        let Some(slot) = self.pin.get_mut(self.length) else {
            return Pushed::Full;
        };
        *slot = byte.0;
        self.length = self.length.saturating_add(1);
        Pushed::Taken
    }

    /// Removes the last byte, for backspace.
    pub fn pop(&mut self) {
        self.length = self.length.saturating_sub(1);
        if let Some(slot) = self.pin.get_mut(self.length) {
            *slot = 0;
        }
    }

    /// Whether nothing is entered.
    #[must_use]
    pub const fn is_empty(&self) -> bool {
        self.length == 0
    }

    /// The seam where the PIN leaves, as the one data line that carries it:
    /// `D `, the PIN with `%`, CR and LF escaped, and LF (libassuan
    /// `assuan.texi:266-271`). Built inside the page; wipe it once written.
    pub fn reply(&mut self) -> &[u8] {
        let mut written = 0_usize;
        let pin = self.pin.get(..self.length).unwrap_or_default();
        let reply = &mut self.reply;
        let mut put = |bytes: &[u8]| {
            let stop = written.saturating_add(bytes.len());
            if let Some(slot) = reply.get_mut(written..stop) {
                slot.copy_from_slice(bytes);
                written = stop;
            }
        };
        put(b"D ");
        for &byte in pin {
            match byte {
                b'%' => put(b"%25"),
                b'\r' => put(b"%0D"),
                b'\n' => put(b"%0A"),
                other => put(&[other]),
            }
        }
        put(b"\n");
        self.reply.get(..written).unwrap_or_default()
    }

    /// Zeroes the whole page now, without waiting for drop.
    pub fn wipe(&mut self) {
        self.zeroize();
    }

    /// Whether every byte of the page is zero.
    #[must_use]
    pub fn is_blank(&self) -> bool {
        self.length == 0
            && self
                .pin
                .iter()
                .chain(self.reply.iter())
                .all(|&byte| byte == 0)
    }
}
