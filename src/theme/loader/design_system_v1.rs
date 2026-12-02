//! design-system v1 theme files (vogix-design-system 1.0.0-unstable and later)
//!
//! A v1 file holds 16 role keys (`background`, `danger`, … `foreground-bright`)
//! and a `polarity`. Every vogix renderer keys on the vogix16 slots
//! base00..base0F, so a v1 file is translated once, here, into those slots
//! (research/V2A.md and research/V2A-designer.md in the logger workspace):
//! copies, plus four levels computed as the design system's §4 defines them.
//! A level is a point on the straight Oklab line between two stored colours,
//! gamut-mapped per CSS Color 4 §14.2.2 and rounded half up to 8 bits
//! (vogix-design-system scripts/vogix.py `level`, `mix`, `gamut_map`).

use std::collections::HashMap;

/// A v1 scale: a stored colour and its `-bright`.
#[derive(Clone, Copy)]
pub(super) enum Scale {
    Background,
    Danger,
    Success,
    Warning,
    Link,
    Highlight,
    Active,
    Foreground,
}

impl Scale {
    const ALL: [Scale; 8] = [
        Scale::Background,
        Scale::Danger,
        Scale::Success,
        Scale::Warning,
        Scale::Link,
        Scale::Highlight,
        Scale::Active,
        Scale::Foreground,
    ];

    fn key(self) -> &'static str {
        match self {
            Scale::Background => "background",
            Scale::Danger => "danger",
            Scale::Success => "success",
            Scale::Warning => "warning",
            Scale::Link => "link",
            Scale::Highlight => "highlight",
            Scale::Active => "active",
            Scale::Foreground => "foreground",
        }
    }

    fn bright_key(self) -> String {
        format!("{}-bright", self.key())
    }
}

/// A level on a scale, in the design system's default ±10 steps: below 0 it
/// runs toward `background`, above 0 toward the scale's bright.
#[derive(Clone, Copy)]
pub(super) struct Level {
    steps: i8,
}

impl Level {
    /// Its steps from 0: below 0 toward background, above 0 toward bright.
    pub(super) fn steps(&self) -> i8 {
        self.steps
    }
}

const STEPS: f64 = 10.0;
const SURFACE: Level = Level { steps: 1 };
const SELECTION: Level = Level { steps: -8 };
const BORDER: Level = Level { steps: -2 };
const HEADING: Level = Level { steps: 5 };
/// The one selection colour, active[-2] (SEL1): the root mode's focused border and
/// the workspace pill (the owner: "two selections here and two different colors do
/// not make sense"; designer-myoslabs, 2026-11-28).
const FOCUSED: Level = Level { steps: -2 };
/// The key the selection colour is stored under, beside base00..base0F.
pub(super) const SELECTION_KEY: &str = "selection";

/// The derived levels theme.json carries beside the slots (PE2k), each a
/// role's level below 0 in every theme: the pinentry Gate's border, its corner
/// brackets and its Caps Lock chip border (architect-myoslabs, pe2-review.md);
/// and one above: background +3, Liquid's inactive window border (LFX21).
pub(super) const DERIVED_LEVELS: [(&str, Scale, Level); 4] = [
    ("foreground_minus_5", Scale::Foreground, Level { steps: -5 }),
    ("foreground_minus_3", Scale::Foreground, Level { steps: -3 }),
    ("warning_minus_4", Scale::Warning, Level { steps: -4 }),
    ("background_border", Scale::Background, Level { steps: 3 }),
];

/// A palette's polarity: the near extreme its background sinks toward.
#[derive(Clone, Copy)]
pub(super) enum Polarity {
    Dark,
    Light,
}

impl Polarity {
    pub(super) fn parse(name: &str) -> Option<Polarity> {
        match name {
            "dark" => Some(Polarity::Dark),
            "light" => Some(Polarity::Light),
            _ => None,
        }
    }

    fn near_extreme(self) -> &'static str {
        match self {
            Polarity::Dark => "#000000",
            Polarity::Light => "#ffffff",
        }
    }
}

/// The design system's default step count.
const DEFAULT_STEPS: u8 = 10;
/// How far background[-steps] runs toward the near extreme: sunken surfaces.
const SUNKEN: f64 = 0.5;

/// Level `j` of ±`steps` of `scale`, as the reference's `level` computes it
/// (scripts/vogix.py, DS §4): below 0 toward `background`, above 0 toward the
/// scale's bright; the background below 0 sinks toward the polarity's near
/// extreme, half way at -steps (DSY1V). Stored colours come back exactly at
/// t = 0 and t = 1.
pub(super) fn level(
    colors: &HashMap<String, String>,
    scale: Scale,
    j: i8,
    steps: u8,
    polarity: Option<Polarity>,
) -> Result<String, String> {
    if steps == 0 || j.unsigned_abs() > steps {
        return Err(format!("level {j} of ±{steps}"));
    }
    let stored = |key: &str| colors.get(key).ok_or_else(|| format!("no {key}"));
    let t = f64::from(j.unsigned_abs()) / f64::from(steps);
    // (from, toward, t, whether toward is reached at ±steps)
    let (from, toward, t, reaches) = match (scale, j < 0) {
        (Scale::Background, true) => {
            let polarity =
                polarity.ok_or_else(|| format!("background[{j}] needs the palette's polarity"))?;
            (
                stored(scale.key())?.as_str(),
                polarity.near_extreme(),
                SUNKEN * t,
                false,
            )
        }
        (_, true) => (
            stored(scale.key())?.as_str(),
            stored(Scale::Background.key())?.as_str(),
            t,
            true,
        ),
        (_, false) => (
            stored(scale.key())?.as_str(),
            stored(&scale.bright_key())?.as_str(),
            t,
            true,
        ),
    };
    let exact = |hex: &str| format!("#{}", hex.trim_start_matches('#').to_lowercase());
    if j == 0 {
        return Ok(exact(from));
    }
    if reaches && j.unsigned_abs() == steps {
        return Ok(exact(toward));
    }
    match (hex_to_oklab(from), hex_to_oklab(toward)) {
        (Some(from), Some(toward)) => Ok(mix(from, toward, t)),
        _ => Err(format!("not a hex colour: {from} or {toward}")),
    }
}

/// A level below 0 of `from`: |steps|/10 of the way toward `background`, as the
/// reference's `level` computes it; `None` when either colour is not hex.
pub(super) fn below(from: &str, background: &str, level: Level) -> Option<String> {
    Some(mix(
        hex_to_oklab(from)?,
        hex_to_oklab(background)?,
        f64::from(level.steps.unsigned_abs()) / STEPS,
    ))
}

/// Where one vogix16 slot's colour comes from.
enum Source {
    Stored(Scale),
    Bright(Scale),
    Leveled(Scale, Level),
}

/// vogix16 slot ← design-system v1 (designer-myoslabs's pass, V2A).
const TABLE: [(&str, Source); 16] = [
    ("base00", Source::Stored(Scale::Background)),
    ("base01", Source::Leveled(Scale::Background, SURFACE)),
    ("base02", Source::Leveled(Scale::Active, SELECTION)),
    ("base03", Source::Bright(Scale::Background)),
    ("base04", Source::Leveled(Scale::Foreground, BORDER)),
    ("base05", Source::Stored(Scale::Foreground)),
    ("base06", Source::Leveled(Scale::Foreground, HEADING)),
    ("base07", Source::Bright(Scale::Foreground)),
    ("base08", Source::Stored(Scale::Success)),
    ("base09", Source::Stored(Scale::Warning)),
    // notice: no v1 role; vogix's own documented meaning is warning
    ("base0A", Source::Stored(Scale::Warning)),
    ("base0B", Source::Stored(Scale::Danger)),
    ("base0C", Source::Stored(Scale::Active)),
    ("base0D", Source::Stored(Scale::Link)),
    ("base0E", Source::Stored(Scale::Highlight)),
    // special: no v1 role and no room for a third text grey
    ("base0F", Source::Stored(Scale::Foreground)),
];

/// The v1 role keys a file lacks; empty when it is a complete v1 file.
pub(super) fn missing_roles(colors: &HashMap<String, String>) -> Vec<String> {
    Scale::ALL
        .iter()
        .flat_map(|scale| [scale.key().to_string(), scale.bright_key()])
        .filter(|key| !colors.contains_key(key))
        .collect()
}

/// A complete v1 role set translated to base00..base0F; the error names a
/// role whose value is not a `#rrggbb` colour.
pub(super) fn to_vogix16(
    colors: &HashMap<String, String>,
    polarity: Option<Polarity>,
) -> Result<HashMap<String, String>, String> {
    let stored = |key: &str| -> Result<Lab, String> {
        colors
            .get(key)
            .and_then(|hex| hex_to_oklab(hex))
            .ok_or_else(|| format!("{key} is not a #rrggbb colour"))
    };
    // A stored colour is copied, as the reference's `resolve` copies a slot
    let copied = |key: &str| -> Result<String, String> {
        stored(key)?;
        Ok(format!(
            "#{}",
            colors[key].trim_start_matches('#').to_lowercase()
        ))
    };
    // A slot's level, in the default ±10 steps
    let leveled = |scale: Scale, at: Level| level(colors, scale, at.steps, DEFAULT_STEPS, polarity);
    TABLE
        .iter()
        .map(|(slot, source)| {
            let hex = match source {
                Source::Stored(scale) => copied(scale.key())?,
                Source::Bright(scale) => copied(&scale.bright_key())?,
                Source::Leveled(scale, level) => leveled(*scale, *level)?,
            };
            Ok((slot.to_string(), hex))
        })
        .collect::<Result<HashMap<_, _>, _>>()
        .and_then(|mut slots| {
            let selection = leveled(Scale::Active, FOCUSED)?;
            slots.insert(SELECTION_KEY.to_owned(), selection);
            Ok(slots)
        })
}

// ── colour math, as scripts/vogix.py computes it ─────────────────────────────

type Rgb = [f64; 3];
type Lab = [f64; 3];

const JND: f64 = 0.02;
const EPSILON: f64 = 0.0001;
const GAMUT_EPSILON: f64 = 1e-6;

fn hex_to_oklab(hex: &str) -> Option<Lab> {
    let digits = hex.strip_prefix('#').unwrap_or(hex);
    if digits.len() != 6 || !digits.chars().all(|c| c.is_ascii_hexdigit()) {
        return None;
    }
    let channel = |at: usize| {
        u8::from_str_radix(&digits[at..at + 2], 16)
            .ok()
            .map(|v| f64::from(v) / 255.0)
    };
    Some(linear_srgb_to_oklab([
        to_linear(channel(0)?),
        to_linear(channel(2)?),
        to_linear(channel(4)?),
    ]))
}

fn to_linear(v: f64) -> f64 {
    if v.abs() <= 0.04045 {
        v / 12.92
    } else {
        ((v.abs() + 0.055) / 1.055).powf(2.4).copysign(v)
    }
}

fn to_encoded(v: f64) -> f64 {
    if v.abs() <= 0.0031308 {
        12.92 * v
    } else {
        (1.055 * v.abs().powf(1.0 / 2.4) - 0.055).copysign(v)
    }
}

fn linear_srgb_to_oklab([r, g, b]: Rgb) -> Lab {
    let cube_root = |x: f64| x.abs().powf(1.0 / 3.0).copysign(x);
    let l = cube_root(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    let m = cube_root(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    let s = cube_root(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    [
        0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    ]
}

fn oklab_to_linear_srgb([lightness, a, b]: Lab) -> Rgb {
    let l = (lightness + 0.3963377774 * a + 0.2158037573 * b).powi(3);
    let m = (lightness - 0.1055613458 * a - 0.0638541728 * b).powi(3);
    let s = (lightness - 0.0894841775 * a - 1.2914855480 * b).powi(3);
    [
        4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
    ]
}

fn oklch_to_oklab(lightness: f64, chroma: f64, hue_degrees: f64) -> Lab {
    let hue = hue_degrees.to_radians();
    [lightness, chroma * hue.cos(), chroma * hue.sin()]
}

fn encoded(lab: Lab) -> Rgb {
    oklab_to_linear_srgb(lab).map(to_encoded)
}

fn encoded_to_oklab(rgb: Rgb) -> Lab {
    linear_srgb_to_oklab(rgb.map(to_linear))
}

fn in_gamut(rgb: &Rgb) -> bool {
    rgb.iter()
        .all(|v| (-GAMUT_EPSILON..=1.0 + GAMUT_EPSILON).contains(v))
}

fn clip(rgb: Rgb) -> Rgb {
    rgb.map(|v| v.clamp(0.0, 1.0))
}

fn delta_eok(x: Lab, y: Lab) -> f64 {
    ((x[0] - y[0]).powi(2) + (x[1] - y[1]).powi(2) + (x[2] - y[2]).powi(2)).sqrt()
}

/// An Oklab colour to encoded sRGB in [0, 1], by binary search with local MINDE.
fn gamut_map(lab: Lab) -> Rgb {
    let [lightness, a, b] = lab;
    let (chroma, hue) = (a.hypot(b), b.atan2(a).to_degrees().rem_euclid(360.0));
    if lightness >= 1.0 {
        return [1.0; 3];
    }
    if lightness <= 0.0 {
        return [0.0; 3];
    }
    let rgb = encoded(oklch_to_oklab(lightness, chroma, hue));
    if in_gamut(&rgb) {
        return clip(rgb);
    }
    let mut clipped = clip(rgb);
    if delta_eok(
        encoded_to_oklab(clipped),
        oklch_to_oklab(lightness, chroma, hue),
    ) < JND
    {
        return clipped;
    }
    let (mut low, mut high, mut low_in_gamut) = (0.0, chroma, true);
    while high - low > EPSILON {
        let middle = (low + high) / 2.0;
        let current = oklch_to_oklab(lightness, middle, hue);
        let rgb = encoded(current);
        if low_in_gamut && in_gamut(&rgb) {
            low = middle;
            continue;
        }
        clipped = clip(rgb);
        let error = delta_eok(encoded_to_oklab(clipped), current);
        if error < JND {
            if JND - error < EPSILON {
                return clipped;
            }
            low_in_gamut = false;
            low = middle;
        } else {
            high = middle;
        }
    }
    clipped
}

fn to_hex(rgb: &Rgb) -> String {
    let byte = |v: f64| (v * 255.0 + 0.5).floor().clamp(0.0, 255.0) as u8;
    format!(
        "#{:02x}{:02x}{:02x}",
        byte(rgb[0]),
        byte(rgb[1]),
        byte(rgb[2])
    )
}

/// The point `t` (0..1) on the straight Oklab line from `from` to `toward`.
fn mix(from: Lab, toward: Lab, t: f64) -> String {
    let point = [0, 1, 2].map(|i| from[i] + (toward[i] - from[i]) * t);
    to_hex(&gamut_map(point))
}

// ── importing other schemes (DS §8; scripts/vogix.py derive_bright,
// ends_through, import_base16) ──
/// The key a level is carried under beside the slots, as the Nix lib's
/// `levelKey`: `level_<scale>_<j + steps>`.
pub(super) fn level_key(scale: Scale, j: i8) -> String {
    format!(
        "level_{}_{}",
        scale.key(),
        i16::from(j) + i16::from(DEFAULT_STEPS)
    )
}

/// Every scale's levels -steps..+steps of a v1 palette, keyed by `level_key`
/// (decisions/0247 A): what theme.json's `levels` carries.
pub(super) fn level_keys(
    palette: &HashMap<String, String>,
    polarity: Option<Polarity>,
) -> Option<Vec<(String, String)>> {
    let top = i8::try_from(DEFAULT_STEPS).ok()?;
    let mut keys = Vec::new();
    for scale in Scale::ALL {
        for j in -top..=top {
            keys.push((
                level_key(scale, j),
                level(palette, scale, j, DEFAULT_STEPS, polarity).ok()?,
            ));
        }
    }
    Some(keys)
}

/// theme.json's `levels` from a theme's level keys: `steps` and each scale's
/// colours from -steps to +steps, as the Nix lib's `levelsDocument`.
pub(super) fn levels_document(
    keys: &HashMap<String, String>,
) -> Option<serde_json::Map<String, serde_json::Value>> {
    let top = i8::try_from(DEFAULT_STEPS).ok()?;
    let mut document = serde_json::Map::new();
    document.insert("steps".to_owned(), serde_json::Value::from(DEFAULT_STEPS));
    for scale in Scale::ALL {
        let levels = (-top..=top)
            .map(|j| {
                keys.get(&level_key(scale, j))
                    .cloned()
                    .map(serde_json::Value::String)
            })
            .collect::<Option<Vec<_>>>()?;
        document.insert(scale.key().to_owned(), serde_json::Value::Array(levels));
    }
    Some(document)
}

/// The derived levels (PE2k) a theme's level keys hold, keyed as theme.json's
/// `semantic` carries them.
pub(super) fn derived_levels(
    keys: &HashMap<String, String>,
) -> Option<Vec<(&'static str, String)>> {
    DERIVED_LEVELS
        .iter()
        .map(|(key, scale, level)| Some((*key, keys.get(&level_key(*scale, level.steps))?.clone())))
        .collect()
}

pub(super) mod import {
    use super::{
        JND, Polarity, Scale, delta_eok, encoded, gamut_map, hex_to_oklab, in_gamut,
        oklch_to_oklab, to_hex, to_linear,
    };
    use std::collections::HashMap;

    /// A bright is a third of the remaining way to the far extreme (dark).
    const BRIGHT_FRACTION: f64 = 1.0 / 3.0;
    /// Two colours that must stay distinguishable are at least two JND apart.
    const DISTINCT: f64 = 2.0 * JND;
    /// A light bright is 0.020 .. 0.050 darker, in thousandths of Oklab L.
    const LIGHT_STEPS: std::ops::RangeInclusive<u16> = 20..=50;
    const THOUSANDTHS: f64 = 1000.0;
    /// A light-palette placement searches the normal's lightness this far up.
    const PLACEMENT_REACH: f64 = 0.06;
    /// Halvings of the light-palette placement bisection.
    const PLACEMENT_SOLVE: u8 = 64;
    /// base16 roles are placed in tenths of their scale.
    const PLACEMENT_STEPS: u8 = 10;
    /// WCAG 2.1 AA for text, the bar a placed normal must reach.
    const AA_TEXT: f64 = 4.5;

    impl Polarity {
        /// The Oklab lightness of the far extreme: white on dark, black on light.
        fn far_extreme(self) -> f64 {
            match self {
                Polarity::Dark => 1.0,
                Polarity::Light => 0.0,
            }
        }

        /// Dark when the background is darker (in Oklab) than the foreground.
        fn of(background: &str, foreground: &str) -> Option<Polarity> {
            Some(
                if hex_to_oklab(background)?[0] < hex_to_oklab(foreground)?[0] {
                    Polarity::Dark
                } else {
                    Polarity::Light
                },
            )
        }
    }

    /// A colour as Oklab lightness, chroma and hue (degrees).
    fn oklch_of(hex: &str) -> Option<[f64; 3]> {
        let [lightness, a, b] = hex_to_oklab(hex)?;
        Some([
            lightness,
            a.hypot(b),
            b.atan2(a).to_degrees().rem_euclid(360.0),
        ])
    }

    fn oklch_to_hex(lightness: f64, chroma: f64, hue: f64) -> String {
        to_hex(&gamut_map(oklch_to_oklab(lightness, chroma, hue)))
    }

    /// WCAG 2.1 relative luminance.
    fn relative_luminance(hex: &str) -> Option<f64> {
        let digits = hex.strip_prefix('#').unwrap_or(hex);
        let channel = |at: usize| {
            u8::from_str_radix(digits.get(at..at + 2)?, 16)
                .ok()
                .map(|v| to_linear(f64::from(v) / 255.0))
        };
        Some(0.2126 * channel(0)? + 0.7152 * channel(2)? + 0.0722 * channel(4)?)
    }

    /// WCAG 2.1 contrast ratio, the lighter luminance over the darker.
    fn contrast(x: &str, y: &str) -> Option<f64> {
        let (a, b) = (relative_luminance(x)?, relative_luminance(y)?);
        Some((a.max(b) + 0.05) / (a.min(b) + 0.05))
    }

    /// A bright for a colour that has only its normal (DS §8). Dark: the
    /// lightness a third of the remaining way to white. Light: for dL = 0.020 ..
    /// 0.050, (L - dL, C + sqrt(0.04² - dL²), h), the first inside sRGB, darker in
    /// luminance than the normal and two JND from it; else (L - 0.05, C, h).
    pub(in crate::theme::loader) fn derive_bright(
        normal: &str,
        polarity: Polarity,
    ) -> Option<String> {
        let [lightness, chroma, hue] = oklch_of(normal)?;
        match polarity {
            Polarity::Light => {
                let luminance = relative_luminance(normal)?;
                let normal_lab = hex_to_oklab(normal)?;
                for step in LIGHT_STEPS {
                    let darker = f64::from(step) / THOUSANDTHS;
                    let candidate = (
                        lightness - darker,
                        chroma + (DISTINCT.powi(2) - darker.powi(2)).max(0.0).sqrt(),
                    );
                    if in_gamut(&encoded(oklch_to_oklab(candidate.0, candidate.1, hue))) {
                        let bright = oklch_to_hex(candidate.0, candidate.1, hue);
                        if relative_luminance(&bright)? < luminance
                            && delta_eok(hex_to_oklab(&bright)?, normal_lab) >= DISTINCT
                        {
                            return Some(bright);
                        }
                    }
                }
                let darkest = f64::from(*LIGHT_STEPS.end()) / THOUSANDTHS;
                Some(oklch_to_hex(lightness - darkest, chroma, hue))
            }
            Polarity::Dark => {
                let target = polarity.far_extreme();
                Some(oklch_to_hex(
                    lightness + (target - lightness) * BRIGHT_FRACTION,
                    chroma,
                    hue,
                ))
            }
        }
    }

    /// A scale's two ends, the stored colour and its bright.
    pub(in crate::theme::loader) struct Ends {
        pub(in crate::theme::loader) normal: String,
        pub(in crate::theme::loader) bright: String,
    }

    /// The (normal, bright) of the scale on which `color` sits at `fraction`
    /// (0..1) of the way from normal to bright, under the bright rule.
    pub(in crate::theme::loader) fn ends_through(
        color: &str,
        fraction: f64,
        polarity: Polarity,
    ) -> Option<Ends> {
        let [lightness, chroma, hue] = oklch_of(color)?;
        let stored = normalize(color);
        let (normal, bright) = match polarity {
            Polarity::Light => {
                let (mut low, mut high) = (lightness, (lightness + PLACEMENT_REACH).min(1.0));
                for _ in 0..PLACEMENT_SOLVE {
                    let middle = (low + high) / 2.0;
                    let normal = oklch_to_hex(middle, chroma, hue);
                    let bright_lightness = hex_to_oklab(&derive_bright(&normal, polarity)?)?[0];
                    if middle + fraction * (bright_lightness - middle) < lightness {
                        low = middle;
                    } else {
                        high = middle;
                    }
                }
                let normal = if fraction == 0.0 {
                    stored.clone()
                } else {
                    oklch_to_hex(low, chroma, hue)
                };
                let bright = if fraction == 1.0 {
                    stored
                } else {
                    derive_bright(&normal, polarity)?
                };
                (normal, bright)
            }
            Polarity::Dark => {
                let target = polarity.far_extreme();
                let k = fraction * BRIGHT_FRACTION;
                let normal_lightness = ((lightness - target * k) / (1.0 - k)).clamp(0.0, 1.0);
                let bright_lightness =
                    normal_lightness + (target - normal_lightness) * BRIGHT_FRACTION;
                let normal = if fraction == 0.0 {
                    stored.clone()
                } else {
                    oklch_to_hex(normal_lightness, chroma, hue)
                };
                let bright = if fraction == 1.0 {
                    stored
                } else {
                    oklch_to_hex(bright_lightness, chroma, hue)
                };
                (normal, bright)
            }
        };
        Some(Ends { normal, bright })
    }

    fn normalize(hex: &str) -> String {
        format!("#{}", hex.trim_start_matches('#').to_ascii_lowercase())
    }

    /// The six functional roles and the base16 slot each comes from.
    const BASE16_ROLES: [(Scale, &str); 6] = [
        (Scale::Danger, "base08"),
        (Scale::Success, "base0b"),
        (Scale::Warning, "base0a"),
        (Scale::Link, "base0d"),
        (Scale::Highlight, "base0e"),
        (Scale::Active, "base0c"),
    ];

    /// A base16 palette as a v1 palette (DS §8), and the level each role was
    /// placed at: each role's lightness along the base00..base07 ruler, rounded
    /// half up to tenths, both ends built through it (`ends_through`), the level
    /// lowered while the normal misses 4.5:1 on the background.
    pub(in crate::theme::loader) struct Imported {
        pub(in crate::theme::loader) palette: HashMap<String, String>,
        #[cfg_attr(
            not(test),
            expect(
                dead_code,
                reason = "theme.json carries the scales; the placed levels are read by the vector tests"
            )
        )]
        pub(in crate::theme::loader) levels: HashMap<String, u8>,
    }

    /// The polarity of a v1 palette by the design system's rule.
    pub(in crate::theme::loader) fn polarity_of(
        palette: &HashMap<String, String>,
    ) -> Option<Polarity> {
        Polarity::of(palette.get("background")?, palette.get("foreground")?)
    }

    /// base24's v1 palette: every slot has a source (DS §8).
    pub(in crate::theme::loader) fn from_base24(
        colors: &HashMap<String, String>,
    ) -> Option<HashMap<String, String>> {
        const SOURCES: [(&str, &str); 16] = [
            ("background", "base00"),
            ("danger", "base08"),
            ("success", "base0b"),
            ("warning", "base0a"),
            ("link", "base0d"),
            ("highlight", "base0e"),
            ("active", "base0c"),
            ("foreground", "base05"),
            ("background-bright", "base03"),
            ("danger-bright", "base12"),
            ("success-bright", "base14"),
            ("warning-bright", "base13"),
            ("link-bright", "base16"),
            ("highlight-bright", "base17"),
            ("active-bright", "base15"),
            ("foreground-bright", "base07"),
        ];
        let keyed: HashMap<String, &String> = colors
            .iter()
            .map(|(key, value)| (key.to_ascii_lowercase(), value))
            .collect();
        SOURCES
            .iter()
            .map(|(slot, key)| Some(((*slot).to_owned(), normalize(keyed.get(*key)?))))
            .collect()
    }

    /// ANSI 16's v1 palette: the identity on ANSI numbers (DS §8).
    pub(in crate::theme::loader) fn from_ansi16(
        colors: &HashMap<String, String>,
    ) -> Option<HashMap<String, String>> {
        Scale::ALL
            .iter()
            .map(|scale| scale.key().to_owned())
            .chain(Scale::ALL.iter().map(|scale| scale.bright_key()))
            .enumerate()
            .map(|(ansi, slot)| Some((slot, normalize(colors.get(&format!("color{ansi:02}"))?))))
            .collect()
    }

    /// An old-format vogix16 table (semantic keys, no brights) through base16
    /// by its roles (decisions/0247 Changes).
    pub(in crate::theme::loader) fn from_vogix16_roles(
        semantic: &HashMap<String, String>,
    ) -> Option<HashMap<String, String>> {
        const SOURCES: [(&str, &str); 16] = [
            ("base00", "background"),
            ("base01", "background_surface"),
            ("base02", "background_selection"),
            ("base03", "foreground_comment"),
            ("base04", "foreground_border"),
            ("base05", "foreground_text"),
            ("base06", "foreground_heading"),
            ("base07", "foreground_bright"),
            ("base08", "danger"),
            ("base09", "notice"),
            ("base0a", "warning"),
            ("base0b", "success"),
            ("base0c", "active"),
            ("base0d", "link"),
            ("base0e", "highlight"),
            ("base0f", "special"),
        ];
        let base16: HashMap<String, String> = SOURCES
            .iter()
            .map(|(slot, key)| Some(((*slot).to_owned(), semantic.get(*key)?.clone())))
            .collect::<Option<_>>()?;
        import_base16(&base16).map(|imported| imported.palette)
    }

    pub(in crate::theme::loader) fn import_base16(
        colors: &HashMap<String, String>,
    ) -> Option<Imported> {
        let keyed: HashMap<String, String> = colors
            .iter()
            .map(|(key, value)| (key.to_ascii_lowercase(), normalize(value)))
            .collect();
        let slot = |key: &str| keyed.get(key).cloned();
        let background = slot("base00")?;
        let foreground = slot("base05")?;
        let polarity = Polarity::of(&background, &foreground)?;
        let ruler_low = hex_to_oklab(&background)?[0];
        let ruler_high = hex_to_oklab(&slot("base07")?)?[0];
        let mut palette = HashMap::from([
            (Scale::Background.key().to_owned(), background.clone()),
            (Scale::Foreground.key().to_owned(), foreground),
            (Scale::Background.bright_key(), slot("base03")?),
            (Scale::Foreground.bright_key(), slot("base07")?),
        ]);
        let mut levels = HashMap::new();
        for (scale, key) in BASE16_ROLES {
            let given = slot(key)?;
            let along = if ruler_high == ruler_low {
                0.0
            } else {
                ((hex_to_oklab(&given)?[0] - ruler_low) / (ruler_high - ruler_low)).clamp(0.0, 1.0)
            };
            let tenths = f64::from(PLACEMENT_STEPS);
            let mut level = (along * tenths + 0.5).floor() as u8;
            let ends = loop {
                let ends = ends_through(&given, f64::from(level) / tenths, polarity)?;
                if level == 0 || contrast(&ends.normal, &background)? >= AA_TEXT {
                    break ends;
                }
                level -= 1;
            };
            palette.insert(scale.key().to_owned(), ends.normal);
            palette.insert(scale.bright_key(), ends.bright);
            levels.insert(scale.key().to_owned(), level);
        }
        Some(Imported { palette, levels })
    }
}
