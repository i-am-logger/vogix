//! Bytes from gpg-agent, and the lines they carry.
//!
//! An Assuan line is at most 1000 bytes and ends in LF, with one CR before it
//! stripped (libassuan `assuan.h.in:80`, `assuan-buffer.c:201-202`). A read can
//! end anywhere, so the [`Splitter`] carries a partial line between reads.

use crate::machine::Event;

/// The longest line content Assuan allows, without its line end.
const LINE_LIMIT: usize = 1000;

/// One read from gpg-agent, borrowed: the bytes not yet split into lines.
///
/// ```rust
/// use vogix_pinentry::{Splitter, Wire};
///
/// let mut wire = Wire::of(b"NOP\nBY");
/// let mut splitter = Splitter::new();
/// assert!(splitter.push(&mut wire).is_some());
/// // The rest is a partial line: carried, nothing yet.
/// assert!(splitter.push(&mut wire).is_none());
/// ```
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Wire<'bytes> {
    /// What is left of the read.
    bytes: &'bytes [u8],
}

impl<'bytes> Wire<'bytes> {
    /// The seam where bytes from the host enter the type system.
    #[must_use]
    pub const fn of(bytes: &'bytes [u8]) -> Self {
        Self { bytes }
    }
}

/// One complete Assuan line, its line end removed.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Line<'bytes> {
    /// The line's content.
    content: &'bytes [u8],
}

impl<'bytes> Line<'bytes> {
    /// The seam where a complete line enters the type system, for a host that
    /// splits lines itself.
    #[must_use]
    pub const fn of(content: &'bytes [u8]) -> Self {
        Self { content }
    }

    /// The line's bytes.
    pub(crate) const fn content(self) -> &'bytes [u8] {
        self.content
    }
}

/// Whether the line being carried has passed the limit.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Fill {
    /// Within the limit.
    Within,
    /// Past it: the rest up to the next line end is dropped.
    Over,
}

/// Turns reads into lines, carrying a partial line between them in a fixed
/// buffer. A line past the limit becomes [`Event::LineTooLong`] once its end
/// arrives; nothing grows.
#[derive(Debug)]
pub struct Splitter {
    /// The partial line carried from earlier reads.
    carry: [u8; LINE_LIMIT],
    /// How many bytes of `carry` hold the line.
    carried: usize,
    /// Whether the carried line is over the limit.
    fill: Fill,
}

impl Default for Splitter {
    fn default() -> Self {
        Self::new()
    }
}

impl Splitter {
    /// A splitter at the start of a stream.
    #[must_use]
    pub const fn new() -> Self {
        Self {
            carry: [0; LINE_LIMIT],
            carried: 0,
            fill: Fill::Within,
        }
    }

    /// The next complete line in `wire`, which is advanced past it, or `None`
    /// when `wire` is used up with the line still incomplete.
    ///
    /// A line that lies whole inside one read is borrowed from that read; only
    /// a line split across reads is copied, once, into the carry.
    pub fn push<'this, 'bytes>(&'this mut self, wire: &mut Wire<'bytes>) -> Option<Event<'this>>
    where
        'bytes: 'this,
    {
        let Some(end) = wire.bytes.iter().position(|&byte| byte == b'\n') else {
            self.take(wire.bytes);
            *wire = Wire::of(&[]);
            return None;
        };
        let (head, rest) = wire.bytes.split_at(end);
        *wire = Wire::of(rest.get(1..).unwrap_or_default());
        if self.carried == 0 && self.fill == Fill::Within {
            return Some(Self::finish(head, Fill::Within));
        }
        self.take(head);
        let fill = self.fill;
        let carried = self.carried;
        self.carried = 0;
        self.fill = Fill::Within;
        Some(Self::finish(
            self.carry.get(..carried).unwrap_or_default(),
            fill,
        ))
    }

    /// Carries `bytes` as part of the current line, or marks it over the limit.
    fn take(&mut self, bytes: &[u8]) {
        let start = self.carried;
        let Some(stop) = start
            .checked_add(bytes.len())
            .filter(|&stop| stop <= LINE_LIMIT)
        else {
            self.fill = Fill::Over;
            return;
        };
        if let Some(slot) = self.carry.get_mut(start..stop) {
            slot.copy_from_slice(bytes);
            self.carried = stop;
        }
    }

    /// The event for a line whose end has arrived: its CR dropped, or a refusal.
    fn finish(ended: &[u8], fill: Fill) -> Event<'_> {
        let content = ended.strip_suffix(b"\r").unwrap_or(ended);
        match fill {
            Fill::Over => Event::LineTooLong,
            Fill::Within if content.len() > LINE_LIMIT => Event::LineTooLong,
            Fill::Within => Event::Line(Line::of(content)),
        }
    }
}
