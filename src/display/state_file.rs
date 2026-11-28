//! `~/.local/state/vogix/display.toml`: the confirmed overrides, per profile.
//!
//! The seam between the file's text and the domain's store. Values are read
//! into domain types here and refused if they don't fit; an unknown schema is
//! refused whole, never half-read.

use serde::{Deserialize, Serialize};

use super::identity::{Connector, ConnectorBinding, MonitorIdentity, MonitorKey, ProfileKey};
use super::profiles::ProfileStore;
use super::rule::{
    LogicalX, LogicalY, Mode, ModeChoice, OutputPower, Override, Placement, RefreshMillihertz,
    ScaleChoice, Transform,
};
use super::scale::{PixelHeight, PixelSize, PixelWidth, Scale};

/// The schema this build reads and writes.
const SCHEMA: u32 = 1;

/// Why display.toml couldn't be read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum StateFileError {
    /// Not TOML, or not this file's shape.
    Shape(String),
    /// A schema this build doesn't know.
    Schema(u32),
    /// A value that doesn't fit its domain type.
    Value(&'static str),
}

#[derive(Debug, Serialize, Deserialize)]
struct File {
    schema: u32,
    #[serde(default, rename = "profile")]
    profiles: Vec<FileProfile>,
}

#[derive(Debug, Serialize, Deserialize)]
struct FileProfile {
    monitors: Vec<FileMonitor>,
    #[serde(default, rename = "override")]
    overrides: Vec<FileOverride>,
}

#[derive(Debug, Serialize, Deserialize)]
struct FileMonitor {
    description: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    connector: Option<String>,
}

#[derive(Debug, Serialize, Deserialize)]
struct FileOverride {
    #[serde(flatten)]
    monitor: FileMonitor,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    power: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    mode: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    position: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    scale: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    transform: Option<u8>,
}

/// Reads display.toml's text into a store.
pub(crate) fn load(text: &str) -> Result<ProfileStore, StateFileError> {
    let file: File =
        toml::from_str(text).map_err(|error| StateFileError::Shape(error.to_string()))?;
    if file.schema != SCHEMA {
        return Err(StateFileError::Schema(file.schema));
    }
    let mut store = ProfileStore::default();
    for profile in &file.profiles {
        let keys = profile
            .monitors
            .iter()
            .map(monitor_key)
            .collect::<Result<Vec<_>, _>>()?;
        let profile_key =
            ProfileKey::from_keys(&keys).map_err(|_| StateFileError::Value("monitors"))?;
        for stored in &profile.overrides {
            store
                .persist(
                    &profile_key,
                    monitor_key(&stored.monitor)?,
                    read_override(stored)?,
                )
                .map_err(|_| StateFileError::Value("profile"))?;
        }
    }
    Ok(store)
}

/// Writes a store as display.toml's text.
pub(crate) fn save(store: &ProfileStore) -> String {
    let file = File {
        schema: SCHEMA,
        profiles: store
            .profiles()
            .map(|(key, overrides)| FileProfile {
                monitors: key.keys().map(|monitor| file_monitor(&monitor)).collect(),
                overrides: overrides
                    .map(|(monitor, changes)| file_override(&monitor, &changes))
                    .collect(),
            })
            .collect(),
    };
    toml::to_string(&file).expect("display.toml's shape always serialises")
}

fn monitor_key(monitor: &FileMonitor) -> Result<MonitorKey, StateFileError> {
    Ok(MonitorKey {
        identity: MonitorIdentity::new(&monitor.description)
            .map_err(|_| StateFileError::Value("description"))?,
        binding: match &monitor.connector {
            None => ConnectorBinding::Unbound,
            Some(name) => ConnectorBinding::Bound(
                Connector::new(name).map_err(|_| StateFileError::Value("connector"))?,
            ),
        },
    })
}

fn file_monitor(key: &MonitorKey) -> FileMonitor {
    FileMonitor {
        description: key.identity.as_str().to_owned(),
        connector: match key.binding {
            ConnectorBinding::Unbound => None,
            ConnectorBinding::Bound(connector) => Some(connector.as_str().to_owned()),
        },
    }
}

fn file_override(key: &MonitorKey, changes: &Override) -> FileOverride {
    FileOverride {
        monitor: file_monitor(key),
        power: changes.power.map(|power| {
            match power {
                OutputPower::Enabled => POWER_ENABLED,
                OutputPower::Disabled => POWER_DISABLED,
            }
            .to_owned()
        }),
        mode: changes.mode.map(|mode| match mode {
            ModeChoice::Preferred => MODE_PREFERRED.to_owned(),
            ModeChoice::Exact(mode) => format!("{}@{}", mode.size, mode.refresh),
        }),
        position: changes.placement.map(|placement| match placement {
            Placement::Automatic => AUTOMATIC.to_owned(),
            Placement::At { x, y } => format!("{x}x{y}"),
        }),
        scale: changes.scale.map(|scale| match scale {
            ScaleChoice::Automatic => AUTOMATIC.to_owned(),
            ScaleChoice::Fixed(scale) => scale.to_string(),
        }),
        transform: changes.transform.map(Transform::number),
    }
}

const POWER_ENABLED: &str = "enabled";
const POWER_DISABLED: &str = "disabled";
const MODE_PREFERRED: &str = "preferred";
const AUTOMATIC: &str = "auto";

fn read_override(stored: &FileOverride) -> Result<Override, StateFileError> {
    let power = stored
        .power
        .as_deref()
        .map(|power| match power {
            POWER_ENABLED => Ok(OutputPower::Enabled),
            POWER_DISABLED => Ok(OutputPower::Disabled),
            _ => Err(StateFileError::Value("power")),
        })
        .transpose()?;
    let mode = stored
        .mode
        .as_deref()
        .map(|mode| match mode {
            MODE_PREFERRED => Ok(ModeChoice::Preferred),
            exact => parse_mode(exact)
                .map(ModeChoice::Exact)
                .ok_or(StateFileError::Value("mode")),
        })
        .transpose()?;
    let placement = stored
        .position
        .as_deref()
        .map(|position| match position {
            AUTOMATIC => Ok(Placement::Automatic),
            at => parse_position(at).ok_or(StateFileError::Value("position")),
        })
        .transpose()?;
    let scale = stored
        .scale
        .as_deref()
        .map(|scale| match scale {
            AUTOMATIC => Ok(ScaleChoice::Automatic),
            number => number
                .parse()
                .ok()
                .and_then(Scale::from_any_number)
                .map(ScaleChoice::Fixed)
                .ok_or(StateFileError::Value("scale")),
        })
        .transpose()?;
    let transform = stored
        .transform
        .map(|number| Transform::from_number(number).ok_or(StateFileError::Value("transform")))
        .transpose()?;
    Ok(Override {
        power,
        mode,
        placement,
        scale,
        transform,
    })
}

/// `3840x2160@60` or `3840x2160@59.94`, as `save` writes a mode.
fn parse_mode(text: &str) -> Option<Mode> {
    const MILLIHERTZ_PER_HERTZ: f64 = 1000.0;
    let (size, hertz) = text.split_once('@')?;
    let (width, height) = size.split_once('x')?;
    let millihertz = (hertz.parse::<f64>().ok()? * MILLIHERTZ_PER_HERTZ).round();
    (millihertz.is_finite() && millihertz >= 0.0 && millihertz <= f64::from(u32::MAX)).then_some(
        Mode {
            size: PixelSize::new(
                PixelWidth::new(width.parse().ok()?),
                PixelHeight::new(height.parse().ok()?),
            ),
            refresh: RefreshMillihertz::new(millihertz as u32),
        },
    )
}

/// `1920x0` or `-1920x0`.
fn parse_position(text: &str) -> Option<Placement> {
    let (x, y) = text.split_once('x')?;
    Some(Placement::At {
        x: LogicalX::new(x.parse().ok()?),
        y: LogicalY::new(y.parse().ok()?),
    })
}

/// An override from the CLI's or the plugin's text fields, read as
/// display.toml reads them.
pub(crate) fn override_from_text(
    power: Option<&str>,
    mode: Option<&str>,
    position: Option<&str>,
    scale: Option<&str>,
    transform: Option<u8>,
) -> Result<Override, StateFileError> {
    read_override(&FileOverride {
        monitor: FileMonitor {
            description: String::new(),
            connector: None,
        },
        power: power.map(str::to_owned),
        mode: mode.map(str::to_owned),
        position: position.map(str::to_owned),
        scale: scale.map(str::to_owned),
        transform,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::display::identity::ConnectedMonitor;

    const LAPTOP: &str = "BOE 0x0BCA";
    const DELL: &str = "Dell Inc. DELL U2720Q";
    const DELL_WITH_SERIAL: &str = "Dell Inc. DELL U2720Q 5KC0R83";
    const ONE_AND_A_HALF: f64 = 1.5;
    const LAPTOP_CONNECTOR: &str = "eDP-1";
    const DOCK_CONNECTOR: &str = "DP-1";
    const ULTRA_HD_60: Mode = Mode {
        size: PixelSize::new(PixelWidth::new(3840), PixelHeight::new(2160)),
        refresh: RefreshMillihertz::new(60_000),
    };
    const RIGHT_OF_LAPTOP: Placement = Placement::At {
        x: LogicalX::new(1920),
        y: LogicalY::new(0),
    };

    fn connected(description: &str, connector: &str) -> ConnectedMonitor {
        ConnectedMonitor {
            identity: MonitorIdentity::new(description).expect("fits"),
            connector: Connector::new(connector).expect("fits"),
        }
    }

    /// A desk profile: the laptop panel, and a serial-less Dell that a known
    /// serial-bearing twin forces onto its connector.
    fn desk() -> (ProfileKey, MonitorKey, MonitorKey) {
        let monitors = [
            connected(LAPTOP, LAPTOP_CONNECTOR),
            connected(DELL, DOCK_CONNECTOR),
        ];
        let known = [MonitorIdentity::new(DELL_WITH_SERIAL).expect("fits")];
        let laptop = crate::display::identity::key_for(&monitors[0], &monitors, &known);
        let dell = crate::display::identity::key_for(&monitors[1], &monitors, &known);
        assert!(matches!(dell.binding, ConnectorBinding::Bound(_)));
        (
            ProfileKey::for_connected(&monitors, &known).expect("fits"),
            laptop,
            dell,
        )
    }

    fn one_and_a_half() -> Scale {
        Scale::from_number(ONE_AND_A_HALF, ULTRA_HD_60.size).expect("valid")
    }

    fn store() -> ProfileStore {
        let (profile, laptop, dell) = desk();
        let mut store = ProfileStore::default();
        store
            .persist(
                &profile,
                dell,
                Override {
                    mode: Some(ModeChoice::Exact(ULTRA_HD_60)),
                    scale: Some(ScaleChoice::Fixed(one_and_a_half())),
                    placement: Some(RIGHT_OF_LAPTOP),
                    transform: Some(Transform::Rotated90),
                    ..Override::default()
                },
            )
            .expect("room");
        store
            .persist(
                &profile,
                laptop,
                Override {
                    power: Some(OutputPower::Disabled),
                    ..Override::default()
                },
            )
            .expect("room");
        store
    }

    #[test]
    fn a_store_round_trips_through_the_file() {
        let text = save(&store());
        assert!(text.starts_with("schema = 1\n"), "{text}");
        assert_eq!(load(&text), Ok(store()), "{text}");
    }

    #[test]
    fn an_unknown_schema_is_refused_whole() {
        let text = save(&store()).replacen("schema = 1", "schema = 2", 1);
        assert_eq!(load(&text), Err(StateFileError::Schema(2)));
    }

    #[test]
    fn a_value_that_does_not_fit_is_refused() {
        let text = save(&store()).replacen("transform = 1", "transform = 9", 1);
        assert_eq!(load(&text), Err(StateFileError::Value("transform")));
    }
}
