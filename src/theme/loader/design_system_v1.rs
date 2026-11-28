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
/// brackets and its Caps Lock chip border (architect-myoslabs, pe2-review.md).
pub(super) const DERIVED_LEVELS: [(&str, Scale, Level); 3] = [
    ("foreground_minus_5", Scale::Foreground, Level { steps: -5 }),
    ("foreground_minus_3", Scale::Foreground, Level { steps: -3 }),
    ("warning_minus_4", Scale::Warning, Level { steps: -4 }),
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
