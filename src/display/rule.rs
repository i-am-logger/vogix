//! One complete Hyprland monitor rule per monitor (C1).
//!
//! `hl.monitor` merges over an existing rule only when the `output` string is
//! identical; a new string starts from the parser's defaults and silently drops
//! the Nix rule's colour, HDR, VRR, bit depth and mirror fields (Hyprland
//! config/lua/bindings/LuaBindingsConfigRules.cpp:81-140, :1096-1100 at
//! v0.57.2). So vogix always sends the whole effective rule: the baseline with
//! the user's override merged field by field. vogix edits five fields; the rest
//! pass through from the baseline as they came.

use core::fmt::{self, Write};

use super::identity::{ConnectorBinding, MonitorKey};
use super::scale::{PixelSize, Scale};
use crate::input::hypr_lua::{write_lua_escaped, write_lua_str};

/// A refresh rate in millihertz, as Hyprland's modes state it (59.951 Hz is 59951).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct RefreshMillihertz(u32);

impl RefreshMillihertz {
    pub(crate) const fn new(millihertz: u32) -> Self {
        Self(millihertz)
    }

    /// How far apart two refresh rates are, in millihertz.
    pub(crate) const fn distance(self, other: Self) -> u32 {
        self.0.abs_diff(other.0)
    }
}

/// Hertz with up to three decimals, trailing zeros dropped: 143998 is `143.998`, 60000 is `60`.
impl fmt::Display for RefreshMillihertz {
    fn fmt(&self, out: &mut fmt::Formatter<'_>) -> fmt::Result {
        const MILLIHERTZ_PER_HERTZ: u32 = 1000;
        write_decimal(
            out,
            self.0 / MILLIHERTZ_PER_HERTZ,
            self.0 % MILLIHERTZ_PER_HERTZ,
            3,
        )
    }
}

/// Writes `whole.fraction`, the fraction `digits` wide with trailing zeros
/// dropped, and no point at all when the fraction is zero.
pub(crate) fn write_decimal(
    out: &mut impl Write,
    whole: u32,
    mut fraction: u32,
    mut digits: usize,
) -> fmt::Result {
    write!(out, "{whole}")?;
    if fraction == 0 {
        return Ok(());
    }
    const DECIMAL_BASE: u32 = 10;
    while fraction.is_multiple_of(DECIMAL_BASE) {
        fraction /= DECIMAL_BASE;
        digits -= 1;
    }
    write!(out, ".{fraction:0digits$}")
}

/// A mode: a pixel size at a refresh rate.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Mode {
    pub(crate) size: PixelSize,
    pub(crate) refresh: RefreshMillihertz,
}

/// Which mode the rule asks for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum ModeChoice {
    /// The monitor's preferred mode, as Hyprland picks it.
    Preferred,
    Exact(Mode),
}

/// A logical x coordinate in the layout.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct LogicalX(i32);
/// A logical y coordinate in the layout.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct LogicalY(i32);

impl fmt::Display for LogicalX {
    fn fmt(&self, out: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(out, "{}", self.0)
    }
}

impl fmt::Display for LogicalY {
    fn fmt(&self, out: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(out, "{}", self.0)
    }
}

impl LogicalX {
    pub(crate) const fn new(x: i32) -> Self {
        Self(x)
    }
}

impl LogicalY {
    pub(crate) const fn new(y: i32) -> Self {
        Self(y)
    }
}

/// Where the monitor sits in the layout.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Placement {
    /// Hyprland places it.
    Automatic,
    At {
        x: LogicalX,
        y: LogicalY,
    },
}

/// The scale the rule asks for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum ScaleChoice {
    /// Hyprland's own `auto`.
    Automatic,
    Fixed(Scale),
}

/// The output's rotation and flip, in Hyprland's (wl_output's) numbering.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Transform {
    Normal,
    Rotated90,
    Rotated180,
    Rotated270,
    Flipped,
    FlippedRotated90,
    FlippedRotated180,
    FlippedRotated270,
}

impl Transform {
    /// Hyprland's transform number, 0-7.
    pub(crate) const fn from_number(number: u8) -> Option<Self> {
        Some(match number {
            0 => Self::Normal,
            1 => Self::Rotated90,
            2 => Self::Rotated180,
            3 => Self::Rotated270,
            4 => Self::Flipped,
            5 => Self::FlippedRotated90,
            6 => Self::FlippedRotated180,
            7 => Self::FlippedRotated270,
            _ => return None,
        })
    }

    pub(crate) const fn number(self) -> u8 {
        match self {
            Self::Normal => 0,
            Self::Rotated90 => 1,
            Self::Rotated180 => 2,
            Self::Rotated270 => 3,
            Self::Flipped => 4,
            Self::FlippedRotated90 => 5,
            Self::FlippedRotated180 => 6,
            Self::FlippedRotated270 => 7,
        }
    }
}

/// Whether the output is on.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum OutputPower {
    Enabled,
    Disabled,
}

/// A rule field vogix never edits, carried from the baseline (C1). Its value
/// was validated at the baseline seam and is rendered as it came.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct PassthroughField<'baseline> {
    pub(crate) name: PassthroughName,
    pub(crate) value: PassthroughValue<'baseline>,
}

/// The rule fields mynixos renders that vogix never edits
/// (mynixos my/graphical/hyprland/default.nix:195-229).
#[allow(
    dead_code,
    reason = "built by the baseline option, programs.vogix.desktop.display.baseline (follow-up row); tests build only some"
)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum PassthroughName {
    Vrr,
    BitDepth,
    Mirror,
    ColourManagement,
    SdrMaxLuminance,
    SdrBrightness,
    SdrSaturation,
    MinLuminance,
    MaxLuminance,
    MaxAverageLuminance,
    IccProfile,
}

impl PassthroughName {
    const fn lua_key(self) -> &'static str {
        match self {
            Self::Vrr => "vrr",
            Self::BitDepth => "bitdepth",
            Self::Mirror => "mirror",
            Self::ColourManagement => "cm",
            Self::SdrMaxLuminance => "sdr_max_luminance",
            Self::SdrBrightness => "sdrbrightness",
            Self::SdrSaturation => "sdrsaturation",
            Self::MinLuminance => "min_luminance",
            Self::MaxLuminance => "max_luminance",
            Self::MaxAverageLuminance => "max_avg_luminance",
            Self::IccProfile => "icc",
        }
    }
}

/// A passthrough value: a number as the baseline wrote it, or a text.
#[cfg_attr(
    not(test),
    expect(
        dead_code,
        reason = "built by the baseline option, programs.vogix.desktop.display.baseline (follow-up row)"
    )
)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum PassthroughValue<'baseline> {
    /// Validated as a number at the seam; rendered bare.
    Number(&'baseline str),
    /// Rendered as a Lua string.
    Text(&'baseline str),
}

/// A monitor's complete rule.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct MonitorRule<'baseline> {
    pub(crate) key: MonitorKey,
    pub(crate) power: OutputPower,
    pub(crate) mode: ModeChoice,
    pub(crate) placement: Placement,
    pub(crate) scale: ScaleChoice,
    pub(crate) transform: Transform,
    pub(crate) passthrough: &'baseline [PassthroughField<'baseline>],
}

/// The fields a user changed; a missing one means "as the baseline says".
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub(crate) struct Override {
    pub(crate) power: Option<OutputPower>,
    pub(crate) mode: Option<ModeChoice>,
    pub(crate) placement: Option<Placement>,
    pub(crate) scale: Option<ScaleChoice>,
    pub(crate) transform: Option<Transform>,
}

impl Override {
    /// `changes` over `self`: each field `changes` sets wins, the rest stay.
    pub(crate) fn then(self, changes: &Self) -> Self {
        Self {
            power: changes.power.or(self.power),
            mode: changes.mode.or(self.mode),
            placement: changes.placement.or(self.placement),
            scale: changes.scale.or(self.scale),
            transform: changes.transform.or(self.transform),
        }
    }
}

impl<'baseline> MonitorRule<'baseline> {
    /// The effective rule: `changes` merged over `self`, field by field.
    pub(crate) fn with(self, changes: &Override) -> Self {
        Self {
            power: changes.power.unwrap_or(self.power),
            mode: changes.mode.unwrap_or(self.mode),
            placement: changes.placement.unwrap_or(self.placement),
            scale: changes.scale.unwrap_or(self.scale),
            transform: changes.transform.unwrap_or(self.transform),
            ..self
        }
    }

    /// Writes the rule as one `hl.monitor({...})` expression for `eval`.
    /// A disabled monitor gets its selector and `disabled` only, as mynixos
    /// renders it; vogix's `Enabled` is Hyprland's absent `disabled`.
    pub(crate) fn write_lua(&self, out: &mut impl Write) -> fmt::Result {
        out.write_str("hl.monitor({ output = ")?;
        self.write_selector(out)?;
        if self.power == OutputPower::Disabled {
            return out.write_str(", disabled = true })");
        }
        out.write_str(", mode = ")?;
        match self.mode {
            ModeChoice::Preferred => write_lua_str(out, "preferred")?,
            ModeChoice::Exact(mode) => {
                write!(out, "\"{}@{}\"", mode.size, mode.refresh)?;
            }
        }
        out.write_str(", position = ")?;
        match self.placement {
            Placement::Automatic => write_lua_str(out, "auto")?,
            Placement::At { x, y } => write!(out, "\"{}x{}\"", x.0, y.0)?,
        }
        // Hyprland's `scale` is a string field.
        out.write_str(", scale = ")?;
        match self.scale {
            ScaleChoice::Automatic => write_lua_str(out, "auto")?,
            ScaleChoice::Fixed(scale) => write!(out, "\"{scale}\"")?,
        }
        write!(out, ", transform = {}", self.transform.number())?;
        for field in self.passthrough {
            write!(out, ", {} = ", field.name.lua_key())?;
            match field.value {
                PassthroughValue::Number(number) => out.write_str(number)?,
                PassthroughValue::Text(text) => write_lua_str(out, text)?,
            }
        }
        out.write_str(" })")
    }

    /// `desc:<the full description>`, or the connector for a twin (C9, R3).
    fn write_selector(&self, out: &mut impl Write) -> fmt::Result {
        match self.key.binding {
            ConnectorBinding::Bound(connector) => write_lua_str(out, connector.as_str()),
            ConnectorBinding::Unbound => {
                out.write_str("\"desc:")?;
                write_lua_escaped(out, self.key.identity.as_str())?;
                out.write_char('"')
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::display::identity::{Connector, MonitorIdentity};
    use crate::display::scale::{PixelHeight, PixelWidth};

    const DESCRIPTION: &str = "LG Electronics LG ULTRAGEAR 210NTAB4F123";
    const TWIN_CONNECTOR: &str = "DP-2";
    const QUAD_HD_144: Mode = Mode {
        size: PixelSize::new(PixelWidth::new(2560), PixelHeight::new(1440)),
        refresh: RefreshMillihertz::new(143_998),
    };
    const ULTRA_HD_60: Mode = Mode {
        size: PixelSize::new(PixelWidth::new(3840), PixelHeight::new(2160)),
        refresh: RefreshMillihertz::new(60_000),
    };
    const ORIGIN: Placement = Placement::At {
        x: LogicalX::new(0),
        y: LogicalY::new(0),
    };
    const ONE_AND_A_QUARTER: f64 = 1.25;
    const HDR_FIELDS: [PassthroughField<'static>; 3] = [
        PassthroughField {
            name: PassthroughName::Vrr,
            value: PassthroughValue::Number("1"),
        },
        PassthroughField {
            name: PassthroughName::ColourManagement,
            value: PassthroughValue::Text("hdr"),
        },
        PassthroughField {
            name: PassthroughName::SdrMaxLuminance,
            value: PassthroughValue::Number("203"),
        },
    ];

    fn key(description: &str, binding: ConnectorBinding) -> MonitorKey {
        MonitorKey {
            identity: MonitorIdentity::new(description).expect("fits"),
            binding,
        }
    }

    fn baseline<'a>(passthrough: &'a [PassthroughField<'a>]) -> MonitorRule<'a> {
        MonitorRule {
            key: key(DESCRIPTION, ConnectorBinding::Unbound),
            power: OutputPower::Enabled,
            mode: ModeChoice::Exact(QUAD_HD_144),
            placement: ORIGIN,
            scale: ScaleChoice::Fixed(Scale::ONE),
            transform: Transform::Normal,
            passthrough,
        }
    }

    fn lua(rule: &MonitorRule<'_>) -> String {
        let mut out = String::new();
        rule.write_lua(&mut out).expect("a String takes any write");
        out
    }

    /// C1: a scale change keeps the baseline's HDR and VRR fields, under the full description.
    #[test]
    fn a_complete_rule_keeps_the_fields_vogix_does_not_edit() {
        let one_and_a_quarter = Scale::valid_for(QUAD_HD_144.size)
            .find(|scale| scale.as_number() == ONE_AND_A_QUARTER)
            .expect("1.25 fits 2560x1440");
        let changes = Override {
            scale: Some(ScaleChoice::Fixed(one_and_a_quarter)),
            ..Override::default()
        };
        assert_eq!(
            lua(&baseline(&HDR_FIELDS).with(&changes)),
            "hl.monitor({ output = \"desc:LG Electronics LG ULTRAGEAR 210NTAB4F123\", \
             mode = \"2560x1440@143.998\", position = \"0x0\", scale = \"1.25\", transform = 0, \
             vrr = 1, cm = \"hdr\", sdr_max_luminance = 203 })"
        );
    }

    #[test]
    fn the_override_wins_field_by_field() {
        let changes = Override {
            mode: Some(ModeChoice::Exact(ULTRA_HD_60)),
            transform: Some(Transform::Rotated90),
            ..Override::default()
        };
        let merged = baseline(&[]).with(&changes);
        assert_eq!(merged.mode, ModeChoice::Exact(ULTRA_HD_60));
        assert_eq!(merged.transform, Transform::Rotated90);
        assert_eq!(merged.scale, baseline(&[]).scale);
        assert_eq!(merged.placement, baseline(&[]).placement);
    }

    /// As mynixos renders a disabled monitor: its selector and `disabled` only.
    #[test]
    fn a_disabled_monitor_renders_its_selector_and_disabled() {
        let changes = Override {
            power: Some(OutputPower::Disabled),
            ..Override::default()
        };
        assert_eq!(
            lua(&baseline(&HDR_FIELDS).with(&changes)),
            "hl.monitor({ output = \"desc:LG Electronics LG ULTRAGEAR 210NTAB4F123\", disabled = true })"
        );
    }

    #[test]
    fn a_twin_is_selected_by_its_connector() {
        let connector = Connector::new(TWIN_CONNECTOR).expect("fits");
        let rule = MonitorRule {
            key: key(DESCRIPTION, ConnectorBinding::Bound(connector)),
            ..baseline(&[])
        };
        assert!(
            lua(&rule).starts_with("hl.monitor({ output = \"DP-2\", "),
            "{}",
            lua(&rule)
        );
    }

    #[test]
    fn a_quote_in_a_description_is_escaped() {
        const QUOTED: &str = "Acme \"Pro\" 27";
        let rule = MonitorRule {
            key: key(QUOTED, ConnectorBinding::Unbound),
            ..baseline(&[])
        };
        assert!(
            lua(&rule).starts_with("hl.monitor({ output = \"desc:Acme \\\"Pro\\\" 27\", "),
            "{}",
            lua(&rule)
        );
    }
}
