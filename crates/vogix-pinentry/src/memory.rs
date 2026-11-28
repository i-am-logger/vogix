//! The one place the PIN lives: a page of its own, never copied, wiped on drop.

use core::fmt;
use core::marker::PhantomData;

use zeroize::{Zeroize, ZeroizeOnDrop};

/// The longest PIN or passphrase the page holds.
const PIN_LIMIT: usize = 256;

/// Room for the line end a terminal read brings after the PIN.
const LINE_END: usize = 1;

/// The PIN's room in the page: the PIN, and its line end while it is read.
const PIN_ROOM: usize = PIN_LIMIT + LINE_END;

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

/// The page's unused room, lent to one read from a terminal.
///
/// Whatever the read writes lands inside the page. Bytes past the count it
/// reports are not part of the PIN, but they stay in the page until
/// [`SecretPage::wipe`] zeroes them with the rest.
#[derive(Debug)]
pub struct FreeSpace<'page> {
    /// The page's unused tail.
    bytes: &'page mut [u8],
}

impl<'page> FreeSpace<'page> {
    /// The seam where a terminal's bytes enter: the room to read into.
    pub const fn bytes(&mut self) -> &mut [u8] {
        self.bytes
    }

    /// What the read reports it wrote. A count past the room is refused, so
    /// a wrong count is a typed error, never a cut or a panic.
    ///
    /// # Errors
    ///
    /// [`Overfilled`] when `count` is more than the room.
    ///
    /// A count is tied to the read that made it: one saved from an earlier read
    /// cannot be handed back.
    ///
    /// ```rust,compile_fail
    /// use vogix_pinentry::{Overfilled, SecretPage};
    ///
    /// let mut page = SecretPage::new();
    /// let mut saved = None;
    /// let _first = page.read_line(|space| {
    ///     saved = Some(space.filled(0)?);
    ///     Err(Overfilled)
    /// });
    /// let _second = page.read_line(|_space| saved.take().ok_or(Overfilled));
    /// ```
    pub const fn filled(self, count: usize) -> Result<Filled<'page>, Overfilled> {
        if count <= self.bytes.len() {
            Ok(Filled {
                count,
                read: PhantomData,
            })
        } else {
            Err(Overfilled)
        }
    }
}

/// How much one read wrote into a [`FreeSpace`], checked against its room.
/// It lives no longer than that read, and is not Copy, so a count from an
/// earlier read cannot be handed back.
#[derive(PartialEq, Eq, Debug)]
pub struct Filled<'page> {
    /// The bytes written.
    count: usize,
    /// The read it belongs to.
    read: PhantomData<&'page mut [u8]>,
}

/// A read reported more bytes than its room holds.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Overfilled;

/// What one read from a terminal left in the page.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum LineRead {
    /// The line ended: the page holds the PIN, which may be empty, without
    /// its line end.
    Complete,
    /// Part of a line came, with no line end yet: read again.
    Partial,
    /// The line passed what the page holds. The page is wiped; the rest of
    /// the line is the host's to flush, and the PIN is refused, never cut.
    TooLong,
    /// The terminal ended with nothing more to read.
    EndOfInput,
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
    pin: [u8; PIN_ROOM],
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
            pin: [0; PIN_ROOM],
            reply: [0; REPLY_LIMIT],
            length: 0,
        }
    }

    /// Appends one byte of the PIN.
    pub fn push(&mut self, byte: PinByte) -> Pushed {
        if self.length >= PIN_LIMIT {
            return Pushed::Full;
        }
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

    /// Lends the page's unused room to one read from a terminal, straight
    /// into `pin`, and says what it left. A terminal in canonical mode hands
    /// over at most one line per read, its line end included.
    ///
    /// ```rust
    /// use vogix_pinentry::{LineRead, Overfilled, SecretPage};
    ///
    /// let mut page = SecretPage::new();
    /// let read = page.read_line(|mut space| {
    ///     space.bytes().get_mut(..4).ok_or(Overfilled)?.copy_from_slice(b"123\n");
    ///     space.filled(4)
    /// });
    /// assert_eq!(read, Ok(LineRead::Complete));
    /// assert_eq!(page.reply(), b"D 123\n");
    /// ```
    ///
    /// # Errors
    ///
    /// Whatever `read` fails with; the page keeps what it held before.
    pub fn read_line<Failure, Reader>(&mut self, read: Reader) -> Result<LineRead, Failure>
    where
        Reader: for<'space> FnOnce(FreeSpace<'space>) -> Result<Filled<'space>, Failure>,
    {
        let start = self.length;
        let room = self.pin.get_mut(start..).unwrap_or_default();
        let count = read(FreeSpace { bytes: room })?.count;
        let stop = start.saturating_add(count).min(PIN_ROOM);
        let arrived = self.pin.get(start..stop).unwrap_or_default();
        if arrived.is_empty() {
            return Ok(LineRead::EndOfInput);
        }
        let Some(end) = arrived.iter().position(|&byte| byte == b'\n') else {
            if stop > PIN_LIMIT {
                self.wipe();
                return Ok(LineRead::TooLong);
            }
            self.length = stop;
            return Ok(LineRead::Partial);
        };
        self.length = start.saturating_add(end);
        if let Some(rest) = self.pin.get_mut(self.length..stop) {
            rest.zeroize();
        }
        Ok(LineRead::Complete)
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
