//! One reading of the status-line file: when it was saved and the week window.

use serde::{Deserialize, Serialize};

/// Whole seconds since the epoch.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(transparent)]
pub struct UnixSeconds(u64);

impl UnixSeconds {
    /// The given second.
    pub const fn new(seconds: u64) -> Self {
        Self(seconds)
    }
}

/// When a reading was written.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(transparent)]
pub struct SavedAt(UnixSeconds);

/// When a window resets.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(transparent)]
pub struct ResetsAt(UnixSeconds);

/// A percentage used, `0.0 ..= 100.0`; refused outside, never clamped.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(try_from = "f64", into = "f64")]
pub struct PercentUsed(f64);

/// A percentage outside `0.0 ..= 100.0`, or not a number.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct OutOfRange;

impl std::fmt::Display for OutOfRange {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("a percentage outside 0 to 100")
    }
}

impl PercentUsed {
    /// Validates a percentage.
    pub fn new(percent: f64) -> Result<Self, OutOfRange> {
        if (0.0..=100.0).contains(&percent) {
            Ok(Self(percent))
        } else {
            Err(OutOfRange)
        }
    }
}

impl TryFrom<f64> for PercentUsed {
    type Error = OutOfRange;
    fn try_from(percent: f64) -> Result<Self, OutOfRange> {
        Self::new(percent)
    }
}

impl From<PercentUsed> for f64 {
    fn from(percent: PercentUsed) -> Self {
        percent.0
    }
}

/// An open window: how much is used and when it resets.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct WindowReading {
    #[serde(rename(deserialize = "used_percentage", serialize = "used"))]
    used: PercentUsed,
    resets_at: ResetsAt,
}

#[derive(Deserialize)]
struct RateLimits {
    seven_day: WindowReading,
}

/// The status-line file as the recorder writes it: `saved_at` and the `rate_limits`
/// it was handed. Only the week is read in this slice.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Reading {
    saved_at: SavedAt,
    week: WindowReading,
}

impl<'de> Deserialize<'de> for Reading {
    fn deserialize<D: serde::Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        struct Recorded {
            saved_at: SavedAt,
            rate_limits: RateLimits,
        }
        let recorded = Recorded::deserialize(deserializer)?;
        Ok(Self {
            saved_at: recorded.saved_at,
            week: recorded.rate_limits.seven_day,
        })
    }
}

impl Reading {
    /// When it was saved.
    pub fn saved_at(&self) -> SavedAt {
        self.saved_at
    }
    /// The week window.
    pub fn week(&self) -> WindowReading {
        self.week
    }
}
