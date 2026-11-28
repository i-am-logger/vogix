//! The seam where Hyprland's `monitors all -j` reply becomes domain types.
//!
//! The reply is parsed once into borrowed views: a string borrows from the
//! reply unless it holds a JSON escape (zero-copy; design, property 3). Each
//! raw number is converted here, once, and refused if it doesn't fit its type.
//! Field names: Hyprland src/ipc/s1/Commands.cpp:224-262 at v0.57.2; a mode is
//! written `WxH@R.RRHz` (:117-119).

use std::borrow::Cow;

use serde::Deserialize;

use super::identity::{ConnectedMonitor, Connector, MonitorIdentity, MonitorKey};
use super::rule::{
    LogicalX, LogicalY, Mode, ModeChoice, MonitorRule, OutputPower, Placement, RefreshMillihertz,
    ScaleChoice, Transform,
};
use super::safe_apply::Readback;
use super::scale::{Millimetres, PhysicalSize, PixelHeight, PixelSize, PixelWidth, Scale};

/// One monitor as `monitors all -j` reports it, borrowed from the reply.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ReportedMonitor<'reply> {
    #[serde(borrow)]
    name: Cow<'reply, str>,
    #[serde(borrow)]
    description: Cow<'reply, str>,
    width: u32,
    height: u32,
    physical_width: u32,
    physical_height: u32,
    refresh_rate: f64,
    x: i32,
    y: i32,
    scale: f64,
    transform: u8,
    disabled: bool,
    #[serde(borrow)]
    available_modes: Vec<Cow<'reply, str>>,
}

/// Why a reply couldn't become domain types.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum ReportError {
    /// Not the JSON shape `monitors all -j` writes.
    Shape,
    /// A description or connector longer than its key holds.
    TooLong,
    /// A scale that isn't a whole number of 1/120 steps valid for the mode.
    Scale,
    /// A transform outside 0-7.
    Transform,
    /// A mode string not in `WxH@R.RRHz` form.
    Mode,
}

/// Parses the whole reply; the views borrow from `reply`.
pub(crate) fn parse_report(reply: &str) -> Result<Vec<ReportedMonitor<'_>>, ReportError> {
    serde_json::from_str(reply).map_err(|_| ReportError::Shape)
}

impl ReportedMonitor<'_> {
    /// The monitor's identity and connector.
    pub(crate) fn connected(&self) -> Result<ConnectedMonitor, ReportError> {
        Ok(ConnectedMonitor {
            identity: MonitorIdentity::new(&self.description).map_err(|_| ReportError::TooLong)?,
            connector: Connector::new(&self.name).map_err(|_| ReportError::TooLong)?,
        })
    }

    /// The EDID physical size.
    pub(crate) fn physical(&self) -> PhysicalSize {
        PhysicalSize::new(
            Millimetres::new(self.physical_width),
            Millimetres::new(self.physical_height),
        )
    }

    fn size(&self) -> PixelSize {
        PixelSize::new(PixelWidth::new(self.width), PixelHeight::new(self.height))
    }

    /// What Hyprland set now, as a rule under `key`, with no passthrough fields
    /// (the reply doesn't carry them; the baseline option does, C2).
    pub(crate) fn current_rule(
        &self,
        key: MonitorKey,
    ) -> Result<MonitorRule<'static>, ReportError> {
        let size = self.size();
        Ok(MonitorRule {
            key,
            power: if self.disabled {
                OutputPower::Disabled
            } else {
                OutputPower::Enabled
            },
            mode: ModeChoice::Exact(Mode {
                size,
                refresh: millihertz(self.refresh_rate).ok_or(ReportError::Mode)?,
            }),
            placement: Placement::At {
                x: LogicalX::new(self.x),
                y: LogicalY::new(self.y),
            },
            scale: ScaleChoice::Fixed(
                Scale::from_number(self.scale, size).ok_or(ReportError::Scale)?,
            ),
            transform: Transform::from_number(self.transform).ok_or(ReportError::Transform)?,
            passthrough: &[],
        })
    }

    /// The modes the monitor offers (C7d: `--mode` takes only these).
    pub(crate) fn available_modes(&self) -> impl Iterator<Item = Result<Mode, ReportError>> + '_ {
        self.available_modes.iter().map(|mode| parse_mode(mode))
    }

    /// Whether what Hyprland set now is what `applied` asked for (R4, C5).
    pub(crate) fn readback(&self, applied: &MonitorRule<'_>) -> Readback {
        let Ok(current) = self.current_rule(applied.key) else {
            return Readback::NotYet;
        };
        let matched = match applied.power {
            OutputPower::Disabled => current.power == OutputPower::Disabled,
            OutputPower::Enabled => {
                current.power == OutputPower::Enabled
                    && modes_match(applied.mode, current.mode)
                    && (applied.placement == Placement::Automatic
                        || applied.placement == current.placement)
                    && (applied.scale == ScaleChoice::Automatic || applied.scale == current.scale)
                    && applied.transform == current.transform
            }
        };
        if matched {
            Readback::Matched
        } else {
            Readback::NotYet
        }
    }
}

/// Whether the current mode is the asked one. A mode from `availableModes` is
/// written to two decimals, so a refresh within 10 mHz matches (kanshi allows 50).
fn modes_match(asked: ModeChoice, current: ModeChoice) -> bool {
    const REFRESH_TOLERANCE: u32 = 10;
    match (asked, current) {
        (ModeChoice::Preferred, _) => true,
        (ModeChoice::Exact(asked), ModeChoice::Exact(current)) => {
            asked.size == current.size
                && asked.refresh.distance(current.refresh) <= REFRESH_TOLERANCE
        }
        (ModeChoice::Exact(_), ModeChoice::Preferred) => false,
    }
}

/// Hertz as Hyprland writes them, to millihertz; `None` if negative or absurd.
fn millihertz(hertz: f64) -> Option<RefreshMillihertz> {
    const MILLIHERTZ_PER_HERTZ: f64 = 1000.0;
    let millihertz = (hertz * MILLIHERTZ_PER_HERTZ).round();
    (millihertz.is_finite() && millihertz >= 0.0 && millihertz <= f64::from(u32::MAX))
        .then(|| RefreshMillihertz::new(millihertz as u32))
}

/// `3840x2160@60.00Hz` into a mode.
fn parse_mode(text: &str) -> Result<Mode, ReportError> {
    let (size, rate) = text.split_once('@').ok_or(ReportError::Mode)?;
    let (width, height) = size.split_once('x').ok_or(ReportError::Mode)?;
    let rate = rate.strip_suffix("Hz").ok_or(ReportError::Mode)?;
    let number = |text: &str| text.parse::<u32>().map_err(|_| ReportError::Mode);
    Ok(Mode {
        size: PixelSize::new(
            PixelWidth::new(number(width)?),
            PixelHeight::new(number(height)?),
        ),
        refresh: millihertz(rate.parse().map_err(|_| ReportError::Mode)?)
            .ok_or(ReportError::Mode)?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::display::identity::ConnectorBinding;

    /// Two monitors as Hyprland 0.57.2 writes them, trimmed to the fields vogix
    /// reads plus one it doesn't (`id`). The second is disabled and its
    /// description holds an escaped quote.
    const REPLY: &str = r#"[
      { "id": 0, "name": "DP-1", "description": "Dell Inc. DELL U2720Q 5KC0R83",
        "width": 3840, "height": 2160, "physicalWidth": 600, "physicalHeight": 340,
        "refreshRate": 59.99700, "x": 0, "y": 0, "scale": 1.50, "transform": 1,
        "disabled": false, "availableModes": ["3840x2160@60.00Hz", "2560x1440@59.95Hz"] },
      { "id": 1, "name": "HDMI-A-1", "description": "Acme \"Pro\" 27",
        "width": 1920, "height": 1080, "physicalWidth": 0, "physicalHeight": 0,
        "refreshRate": 60.00000, "x": 3840, "y": 0, "scale": 1.00, "transform": 0,
        "disabled": true, "availableModes": [] }
    ]"#;
    const DELL: &str = "Dell Inc. DELL U2720Q 5KC0R83";
    const DELL_CONNECTOR: &str = "DP-1";
    const ULTRA_HD: PixelSize = PixelSize::new(PixelWidth::new(3840), PixelHeight::new(2160));
    const QUAD_HD: PixelSize = PixelSize::new(PixelWidth::new(2560), PixelHeight::new(1440));
    const DELL_REFRESH: RefreshMillihertz = RefreshMillihertz::new(59_997);
    const SIXTY_HERTZ: RefreshMillihertz = RefreshMillihertz::new(60_000);
    const QUAD_HD_REFRESH: RefreshMillihertz = RefreshMillihertz::new(59_950);
    const ONE_AND_A_HALF: f64 = 1.5;
    const DELL_WIDTH_MILLIMETRES: u32 = 600;
    const DELL_HEIGHT_MILLIMETRES: u32 = 340;

    fn dell_key() -> MonitorKey {
        MonitorKey {
            identity: MonitorIdentity::new(DELL).expect("fits"),
            binding: ConnectorBinding::Unbound,
        }
    }

    #[test]
    fn a_plain_description_borrows_from_the_reply() {
        let monitors = parse_report(REPLY).expect("parses");
        assert_eq!(monitors.len(), 2);
        assert!(matches!(monitors[0].description, Cow::Borrowed(_)));
        assert_eq!(monitors[1].description, "Acme \"Pro\" 27");
    }

    #[test]
    fn a_report_becomes_the_monitor_and_its_current_rule() {
        let monitors = parse_report(REPLY).expect("parses");
        let dell = &monitors[0];
        assert_eq!(
            dell.connected(),
            Ok(ConnectedMonitor {
                identity: MonitorIdentity::new(DELL).expect("fits"),
                connector: Connector::new(DELL_CONNECTOR).expect("fits"),
            })
        );
        assert_eq!(
            dell.physical(),
            PhysicalSize::new(
                Millimetres::new(DELL_WIDTH_MILLIMETRES),
                Millimetres::new(DELL_HEIGHT_MILLIMETRES)
            )
        );
        let rule = dell.current_rule(dell_key()).expect("converts");
        assert_eq!(rule.power, OutputPower::Enabled);
        assert_eq!(
            rule.mode,
            ModeChoice::Exact(Mode {
                size: ULTRA_HD,
                refresh: DELL_REFRESH
            })
        );
        assert_eq!(rule.transform, Transform::Rotated90);
        let ScaleChoice::Fixed(scale) = rule.scale else {
            panic!("a fixed scale: {:?}", rule.scale)
        };
        assert_eq!(scale.as_number(), ONE_AND_A_HALF);
        assert_eq!(
            monitors[1]
                .current_rule(dell_key())
                .expect("converts")
                .power,
            OutputPower::Disabled
        );
    }

    #[test]
    fn available_modes_parse_from_hyprlands_mode_strings() {
        let monitors = parse_report(REPLY).expect("parses");
        let modes: Vec<Mode> = monitors[0]
            .available_modes()
            .collect::<Result<_, _>>()
            .expect("all parse");
        assert_eq!(
            modes,
            vec![
                Mode {
                    size: ULTRA_HD,
                    refresh: SIXTY_HERTZ
                },
                Mode {
                    size: QUAD_HD,
                    refresh: QUAD_HD_REFRESH
                },
            ]
        );
    }

    /// R4: a readback matches only when Hyprland set the asked mode.
    #[test]
    fn a_readback_matches_only_the_mode_that_was_asked() {
        let monitors = parse_report(REPLY).expect("parses");
        let dell = &monitors[0];
        let current = dell.current_rule(dell_key()).expect("converts");
        assert_eq!(dell.readback(&current), Readback::Matched);
        let other_mode = MonitorRule {
            mode: ModeChoice::Exact(Mode {
                size: QUAD_HD,
                refresh: QUAD_HD_REFRESH,
            }),
            ..current
        };
        assert_eq!(dell.readback(&other_mode), Readback::NotYet);
    }

    #[test]
    fn a_scale_hyprland_could_not_have_set_is_refused() {
        let invalid = REPLY.replacen("\"scale\": 1.50", "\"scale\": 1.33", 1);
        let monitors = parse_report(&invalid).expect("parses");
        assert_eq!(
            monitors[0].current_rule(dell_key()),
            Err(ReportError::Scale)
        );
    }
}
