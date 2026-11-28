//! Scales Hyprland accepts, and the scale vogix recommends for a monitor (C8).
//!
//! Hyprland accepts a scale only if the logical size, pixel size / scale, is a
//! whole number on both axes, searched in 1/120 steps (the wp-fractional-scale-v1
//! denominator; Hyprland output/Monitor.cpp:942-994 at v0.57.2). vogix lists and
//! recommends only such scales, so Hyprland never substitutes its own.

/// Width of a mode in device pixels.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct PixelWidth(u32);

/// Height of a mode in device pixels.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct PixelHeight(u32);

impl PixelWidth {
    pub(crate) const fn new(pixels: u32) -> Self {
        Self(pixels)
    }
}

impl PixelHeight {
    pub(crate) const fn new(pixels: u32) -> Self {
        Self(pixels)
    }
}

/// A mode's size in device pixels.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct PixelSize {
    width: PixelWidth,
    height: PixelHeight,
}

/// `WIDTHxHEIGHT`, as Hyprland writes a mode.
impl core::fmt::Display for PixelSize {
    fn fmt(&self, out: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        write!(out, "{}x{}", self.width.0, self.height.0)
    }
}

/// The scale as a decimal, to six places with trailing zeros dropped: 150 steps is `1.25`.
impl core::fmt::Display for Scale {
    fn fmt(&self, out: &mut core::fmt::Formatter<'_>) -> core::fmt::Result {
        const MILLIONTHS: u32 = 1_000_000;
        let millionths = (self.0 * MILLIONTHS + STEPS_PER_UNIT / 2) / STEPS_PER_UNIT;
        super::rule::write_decimal(out, millionths / MILLIONTHS, millionths % MILLIONTHS, 6)
    }
}

impl PixelSize {
    pub(crate) const fn new(width: PixelWidth, height: PixelHeight) -> Self {
        Self { width, height }
    }
}

/// A length in millimetres, as the EDID (DRM `mm_width`/`mm_height`) states it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Millimetres(u32);

impl Millimetres {
    pub(crate) const fn new(millimetres: u32) -> Self {
        Self(millimetres)
    }
}

/// A monitor's physical size, from Hyprland's `physicalWidth`/`physicalHeight`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct PhysicalSize {
    width: Millimetres,
    height: Millimetres,
}

impl PhysicalSize {
    pub(crate) const fn new(width: Millimetres, height: Millimetres) -> Self {
        Self { width, height }
    }
}

/// The scale denominator: Hyprland validates scales in 1/120 steps.
const STEPS_PER_UNIT: u32 = 120;
/// The smallest scale vogix offers: 1.
const FEWEST_STEPS: u32 = STEPS_PER_UNIT;
/// The largest scale vogix offers: 4, as mutter's range (research/d1.md §4).
const MOST_STEPS: u32 = 4 * STEPS_PER_UNIT;
/// A quarter step, which the recommendation prefers.
const QUARTER_STEPS: u32 = STEPS_PER_UNIT / 4;

/// An output scale, a whole number of 1/120 steps.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) struct Scale(u32);

impl Scale {
    /// Scale 1: one logical pixel per device pixel.
    pub(crate) const ONE: Self = Self(STEPS_PER_UNIT);

    /// Every scale from 1 to 4 that Hyprland accepts for `size`, smallest first.
    pub(crate) fn valid_for(size: PixelSize) -> impl Iterator<Item = Self> {
        (FEWEST_STEPS..=MOST_STEPS)
            .map(Self)
            .filter(move |scale| scale.gives_whole_logical_pixels(size))
    }

    /// Whether `size / self` is a whole number of logical pixels on both axes.
    pub(crate) fn gives_whole_logical_pixels(self, size: PixelSize) -> bool {
        // pixels / (steps / 120) is whole exactly when pixels * 120 is a
        // multiple of steps (the same test as mutter's, at denominator 120).
        let whole = |pixels: u32| {
            (u64::from(pixels) * u64::from(STEPS_PER_UNIT)).is_multiple_of(u64::from(self.0))
        };
        whole(size.width.0) && whole(size.height.0)
    }

    /// The valid scale for `size` nearest to `wanted` (in steps), preferring a
    /// quarter step; any valid step when no quarter step fits; 1 when nothing does.
    fn nearest_valid(size: PixelSize, wanted: f64) -> Self {
        let distance = |scale: &Self| (f64::from(scale.0) - wanted).abs();
        let nearest = |candidates: &mut dyn Iterator<Item = Self>| {
            candidates.min_by(|left, right| distance(left).total_cmp(&distance(right)))
        };
        // Only scales that keep the desktop at the supported logical size (0193).
        let fitting = || {
            Self::valid_for(size)
                .filter(move |scale| scale.logical_fit(size) == LogicalFit::Supported)
        };
        nearest(&mut fitting().filter(|scale| scale.is_quarter_step()))
            .or_else(|| nearest(&mut fitting()))
            .unwrap_or(Self::ONE)
    }

    fn is_quarter_step(self) -> bool {
        self.0.is_multiple_of(QUARTER_STEPS)
    }

    /// The scale Hyprland reports as a number, if it is a whole number of
    /// 1/120 steps valid for `size`: Hyprland never sets any other (C5).
    pub(crate) fn from_number(number: f64, size: PixelSize) -> Option<Self> {
        Self::from_any_number(number).filter(|scale| scale.gives_whole_logical_pixels(size))
    }

    /// A whole number of 1/120 steps from 1 to 4, not yet checked against a mode:
    /// display.toml may hold a scale without its mode, checked when applied.
    pub(crate) fn from_any_number(number: f64) -> Option<Self> {
        /// How far from a whole step a reported scale may be: its decimals are rounded.
        const TOLERANCE_IN_STEPS: f64 = 0.05;
        let steps = number * f64::from(STEPS_PER_UNIT);
        let whole = steps.round();
        let in_range = (f64::from(FEWEST_STEPS)..=f64::from(MOST_STEPS)).contains(&whole);
        ((steps - whole).abs() <= TOLERANCE_IN_STEPS && in_range).then_some(Self(whole as u32))
    }

    /// The scale as a number, for tests' comparisons.
    #[cfg(test)]
    pub(crate) fn as_number(self) -> f64 {
        f64::from(self.0) / f64::from(STEPS_PER_UNIT)
    }
}

/// Whether a scale keeps the logical desktop at least 1920x1080, the smallest vogix supports
/// (decision 0193; the minimum-logical-size rule of kwin and mutter, research/d1.md §4).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum LogicalFit {
    Supported,
    /// Allowed when picked by hand, but outside what vogix supports.
    BelowSupported,
}

impl Scale {
    /// Whether `size / self` is at least 1920x1080 logical pixels.
    pub(crate) fn logical_fit(self, size: PixelSize) -> LogicalFit {
        const SUPPORTED: PixelSize = PixelSize::new(PixelWidth::new(1920), PixelHeight::new(1080));
        let logical =
            |pixels: u32| u64::from(pixels) * u64::from(STEPS_PER_UNIT) / u64::from(self.0);
        if logical(size.width.0) >= u64::from(SUPPORTED.width.0)
            && logical(size.height.0) >= u64::from(SUPPORTED.height.0)
        {
            LogicalFit::Supported
        } else {
            LogicalFit::BelowSupported
        }
    }
}

/// Whether the EDID's physical size could be trusted.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum SizeKnowledge {
    /// The size is plausible, and the scale follows from it.
    Known,
    /// The size is missing or implausible (projectors, TVs, EDIDs that state
    /// only an aspect ratio), so the recommendation is 1.
    Unknown,
}

/// The scale vogix recommends, and whether the size behind it was trusted.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Recommendation {
    pub(crate) scale: Scale,
    pub(crate) size: SizeKnowledge,
}

/// Recommends a scale that aims at about 104 logical dpi, the middle of
/// V2 §3.2's 96-110 target, among the scales Hyprland accepts for `mode`.
pub(crate) fn recommended_scale(mode: PixelSize, physical: PhysicalSize) -> Recommendation {
    const UNKNOWN: Recommendation = Recommendation {
        scale: Scale::ONE,
        size: SizeKnowledge::Unknown,
    };
    let Some(pixels_per_inch) = plausible_pixels_per_inch(mode, physical) else {
        return UNKNOWN;
    };
    let wanted = pixels_per_inch / TARGET_LOGICAL_DPI * f64::from(STEPS_PER_UNIT);
    Recommendation {
        scale: Scale::nearest_valid(mode, wanted.max(f64::from(FEWEST_STEPS))),
        size: SizeKnowledge::Known,
    }
}

/// The logical dpi the recommendation aims at (C8).
const TARGET_LOGICAL_DPI: f64 = 104.0;
/// Under this many millimetres on either axis the EDID states no real size (kwin's guard).
const SMALLEST_REAL_MILLIMETRES: u32 = 3;
/// Pixel densities outside this range are projectors, TVs or aspect-ratio-only EDIDs (C8).
const PLAUSIBLE_PIXELS_PER_INCH: core::ops::RangeInclusive<f64> = 50.0..=400.0;
const MILLIMETRES_PER_INCH: f64 = 25.4;

/// Diagonal pixels per inch, or `None` when the physical size can't be trusted.
fn plausible_pixels_per_inch(mode: PixelSize, physical: PhysicalSize) -> Option<f64> {
    if physical.width.0 < SMALLEST_REAL_MILLIMETRES || physical.height.0 < SMALLEST_REAL_MILLIMETRES
    {
        return None;
    }
    let diagonal_pixels = f64::from(mode.width.0).hypot(f64::from(mode.height.0));
    let diagonal_inches =
        f64::from(physical.width.0).hypot(f64::from(physical.height.0)) / MILLIMETRES_PER_INCH;
    let pixels_per_inch = diagonal_pixels / diagonal_inches;
    PLAUSIBLE_PIXELS_PER_INCH
        .contains(&pixels_per_inch)
        .then_some(pixels_per_inch)
}

#[cfg(test)]
mod tests {
    use super::*;

    const fn size(width: u32, height: u32) -> PixelSize {
        PixelSize::new(PixelWidth::new(width), PixelHeight::new(height))
    }

    const fn physical(width: u32, height: u32) -> PhysicalSize {
        PhysicalSize::new(Millimetres::new(width), Millimetres::new(height))
    }

    const FULL_HD: PixelSize = size(1920, 1080);
    const QUAD_HD: PixelSize = size(2560, 1440);
    const ULTRA_HD: PixelSize = size(3840, 2160);
    const LAPTOP_3K_WIDTH: u32 = 2880;
    const LAPTOP_3K_HEIGHT: u32 = 1800;
    const LAPTOP_3K: PixelSize = size(LAPTOP_3K_WIDTH, LAPTOP_3K_HEIGHT);

    const MONITOR_24_INCH: PhysicalSize = physical(531, 299);
    const MONITOR_27_INCH: PhysicalSize = physical(598, 336);
    const MONITOR_32_INCH: PhysicalSize = physical(708, 398);
    const LAPTOP_14_INCH: PhysicalSize = physical(302, 189);

    const fn steps(count: u32) -> Scale {
        Scale(count)
    }
    const ONE_AND_A_QUARTER: Scale = steps(150);
    const ONE_AND_A_HALF: Scale = steps(180);
    const TWO_AND_A_QUARTER: Scale = steps(270);
    /// 1.3: 2880 / 1.3 is not a whole number.
    const ONE_POINT_THREE: Scale = steps(156);

    #[test]
    fn every_valid_scale_gives_whole_logical_pixels() {
        let valid: Vec<Scale> = Scale::valid_for(LAPTOP_3K).collect();
        assert!(valid.contains(&TWO_AND_A_QUARTER), "{valid:?}");
        assert!(!valid.contains(&ONE_POINT_THREE), "{valid:?}");
        for scale in valid {
            let steps = scale.0;
            assert_eq!(LAPTOP_3K_WIDTH * STEPS_PER_UNIT % steps, 0, "{scale:?}");
            assert_eq!(LAPTOP_3K_HEIGHT * STEPS_PER_UNIT % steps, 0, "{scale:?}");
        }
    }

    /// The C8 table: each scale keeps the monitor within 96-110 logical dpi.
    #[test]
    fn recommendation_follows_the_c8_table() {
        let table = [
            (FULL_HD, MONITOR_24_INCH, Scale::ONE),
            (QUAD_HD, MONITOR_27_INCH, Scale::ONE),
            (ULTRA_HD, MONITOR_27_INCH, ONE_AND_A_HALF),
            (ULTRA_HD, MONITOR_32_INCH, ONE_AND_A_QUARTER),
            // 2.25 would give 1280x800 logical, under decision 0193's 1920x1080.
            (LAPTOP_3K, LAPTOP_14_INCH, ONE_AND_A_HALF),
        ];
        for (mode, monitor, expected) in table {
            let recommendation = recommended_scale(mode, monitor);
            assert_eq!(
                recommendation,
                Recommendation {
                    scale: expected,
                    size: SizeKnowledge::Known
                },
                "{mode:?} on {monitor:?}"
            );
        }
    }

    /// No size, an aspect-ratio-only EDID, and a TV-sized panel all give 1, unknown.
    #[test]
    fn an_implausible_size_recommends_one() {
        const NO_SIZE: PhysicalSize = physical(0, 0);
        const ASPECT_RATIO_ONLY: PhysicalSize = physical(16, 9);
        /// A 90" panel: 4K at about 49 pixels per inch.
        const UNDER_FIFTY_PPI: PhysicalSize = physical(2000, 1125);
        for monitor in [NO_SIZE, ASPECT_RATIO_ONLY, UNDER_FIFTY_PPI] {
            assert_eq!(
                recommended_scale(ULTRA_HD, monitor),
                Recommendation {
                    scale: Scale::ONE,
                    size: SizeKnowledge::Unknown
                },
                "{monitor:?}"
            );
        }
    }

    /// Decision 0193: a hand-picked scale under 1920x1080 logical is allowed,
    /// and marked, so `list` can mark it and `set` can warn.
    #[test]
    fn a_scale_under_the_supported_logical_size_is_marked() {
        assert_eq!(
            TWO_AND_A_QUARTER.logical_fit(LAPTOP_3K),
            LogicalFit::BelowSupported
        );
        assert_eq!(ONE_AND_A_HALF.logical_fit(LAPTOP_3K), LogicalFit::Supported);
        assert_eq!(Scale::ONE.logical_fit(FULL_HD), LogicalFit::Supported);
    }
}
