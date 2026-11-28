//! Text gpg-agent sends to show: bounded, UTF-8, and visibly cut when too long.

/// What ends a text that was cut: U+2026, the horizontal ellipsis.
const CUT_MARK: &str = "\u{2026}";

/// Whether a text kept everything it was given.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Kept {
    /// All of it.
    Whole,
    /// A prefix, and the mark.
    Cut,
}

/// Up to `N` bytes of UTF-8 text, held in place.
///
/// Text longer than `N` is cut at a character boundary and ends in "…", so a
/// person sees that something is missing; it is never silently dropped and
/// never an error gpg-agent would have to handle.
///
/// ```rust
/// use vogix_pinentry::Text;
///
/// let short: Text<16> = Text::decoded(b"Card%0A0006");
/// assert_eq!(short.get(), "Card\n0006");
/// let long: Text<8> = Text::decoded(b"0123456789");
/// assert_eq!(long.get(), "01234\u{2026}");
/// ```
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Text<const N: usize> {
    /// The bytes, of which the first `length` are the text.
    bytes: [u8; N],
    /// How many bytes are the text.
    length: usize,
}

impl<const N: usize> Default for Text<N> {
    fn default() -> Self {
        Self::EMPTY
    }
}

impl<const N: usize> Text<N> {
    /// No text.
    pub const EMPTY: Self = Self {
        bytes: [0; N],
        length: 0,
    };

    /// `argument` with every `%XX` decoded to its byte, as pinentry decodes a
    /// command's argument (pinentry `pinentry.c:1257-1272`). A `%` not followed
    /// by two hex digits stays as it is.
    #[must_use]
    pub fn decoded(argument: &[u8]) -> Self {
        let mut text = Self::EMPTY;
        let mut kept = Kept::Whole;
        let mut rest = argument;
        while let Some((&first, after)) = rest.split_first() {
            let (byte, next) = match (first, after) {
                (b'%', [high, low, tail @ ..]) => {
                    hex_pair(*high, *low).map_or((first, after), |decoded| (decoded, tail))
                }
                (other, _) => (other, after),
            };
            if text.push(byte).is_err() {
                kept = Kept::Cut;
                break;
            }
            rest = next;
        }
        text.settle(kept);
        text
    }

    /// `argument` as it is, for an OPTION value, which nothing decodes
    /// (libassuan `assuan-handler.c:77-128`).
    #[must_use]
    pub fn raw(argument: &[u8]) -> Self {
        let mut text = Self::EMPTY;
        let kept = if argument
            .iter()
            .try_for_each(|&byte| text.push(byte))
            .is_ok()
        {
            Kept::Whole
        } else {
            Kept::Cut
        };
        text.settle(kept);
        text
    }

    /// The seam where the text leaves the type system, for a front end to draw.
    #[must_use]
    pub fn get(&self) -> &str {
        self.bytes
            .get(..self.length)
            .and_then(|bytes| core::str::from_utf8(bytes).ok())
            .unwrap_or_default()
    }

    /// Appends `byte` if there is room for it.
    fn push(&mut self, byte: u8) -> Result<(), Kept> {
        let slot = self.bytes.get_mut(self.length).ok_or(Kept::Cut)?;
        *slot = byte;
        self.length = self.length.saturating_add(1);
        Ok(())
    }

    /// Ends the text at its last whole UTF-8 character, then adds the mark if
    /// it was cut.
    fn settle(&mut self, kept: Kept) {
        let held = self.bytes.get(..self.length).unwrap_or_default();
        if let Err(invalid) = core::str::from_utf8(held) {
            self.length = invalid.valid_up_to();
        }
        if kept == Kept::Cut {
            self.length = self.length.min(N.saturating_sub(CUT_MARK.len()));
            let held_cut = self.bytes.get(..self.length).unwrap_or_default();
            if let Err(invalid) = core::str::from_utf8(held_cut) {
                self.length = invalid.valid_up_to();
            }
            let start = self.length;
            let stop = start.saturating_add(CUT_MARK.len());
            if let Some(slot) = self.bytes.get_mut(start..stop) {
                slot.copy_from_slice(CUT_MARK.as_bytes());
                self.length = stop;
            }
        }
    }
}

/// The byte two hex digits spell, either case.
const fn hex_pair(high: u8, low: u8) -> Option<u8> {
    match (hex_digit(high), hex_digit(low)) {
        (Some(upper), Some(lower)) => Some(upper.wrapping_shl(4) | lower),
        (None, _) | (_, None) => None,
    }
}

/// The value of one hex digit.
const fn hex_digit(digit: u8) -> Option<u8> {
    match digit {
        b'0'..=b'9' => Some(digit.wrapping_sub(b'0')),
        b'a'..=b'f' => Some(digit.wrapping_sub(b'a').wrapping_add(10)),
        b'A'..=b'F' => Some(digit.wrapping_sub(b'A').wrapping_add(10)),
        _ => None,
    }
}
