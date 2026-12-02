//! mynixos's sensors manifest (schema 1), read typed (SENS1v, decision 0189).
//! mynixos names each machine's hardware sensors in sensors.json; the option
//! `programs.vogix.desktop.sensors.manifest` points desktop.json at it. vogix
//! never guesses the file: with no option set there is no manifest, and a
//! reader is told so (the architect's seam rule: never a hard-coded path).

// The typed fields SENS1w's rail cells read (quantity, channel, label,
// limits); the check reads kind, hwmon and the sensor count.
#![allow(dead_code, reason = "read by SENS1w's rail cells")]

use std::borrow::Cow;
use std::num::NonZeroU32;
use std::path::Path;

use serde::Deserialize;
use serde::de::{Deserializer, Error as _};

use crate::errors::{Result, VogixError};

/// The manifest schema vogix reads.
pub(crate) const SCHEMA: u32 = 1;

/// One machine's sensors, as mynixos writes them.
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Manifest<'m> {
    #[serde(rename = "schema")]
    _schema: Schema,
    #[serde(borrow)]
    pub(crate) parts: Vec<Part<'m>>,
}

/// The schema number, accepted only when it is [`SCHEMA`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(try_from = "u32")]
struct Schema;

impl TryFrom<u32> for Schema {
    type Error = String;
    fn try_from(number: u32) -> std::result::Result<Self, String> {
        if number == SCHEMA {
            Ok(Schema)
        } else {
            Err(format!(
                "schema {number} is not supported (vogix reads sensors schema {SCHEMA})"
            ))
        }
    }
}

/// Every hwmon device of one name, as one part of the machine.
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Part<'m> {
    pub(crate) kind: Kind,
    #[serde(borrow)]
    pub(crate) hwmon: Hwmon<'m>,
    #[serde(borrow)]
    pub(crate) sensors: Vec<Sensor<'m>>,
    #[serde(default)]
    pub(crate) limits: Limits,
}

/// What the part is, for the rail cell that shows it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize, clap::ValueEnum)]
#[serde(rename_all = "kebab-case")]
pub(crate) enum Kind {
    Processor,
    Graphics,
    Memory,
    PowerSupply,
    Storage,
}

/// One hwmon reading of a part, keyed by its channel.
#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Sensor<'m> {
    pub(crate) quantity: Quantity,
    #[serde(borrow)]
    pub(crate) channel: Channel<'m>,
    /// Display text only; the channel is the key.
    #[serde(borrow)]
    pub(crate) label: Option<Cow<'m, str>>,
}

/// What a channel measures.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(crate) enum Quantity {
    Temperature,
    Power,
    Voltage,
    Fan,
    Current,
    Energy,
}

/// The part's rated limits, where mynixos knows them.
#[derive(Debug, Default, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Limits {
    #[serde(rename = "ratedPowerWatts", default)]
    pub(crate) rated_power: Option<Watts>,
}

/// A power in watts, never zero.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(transparent)]
pub(crate) struct Watts(NonZeroU32);

/// A hwmon device name (`amdgpu`, `k10temp`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Hwmon<'m>(&'m str);

/// A hwmon channel name (`temp1`, `in0`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Channel<'m>(&'m str);

impl<'m> Hwmon<'m> {
    pub(crate) fn name(self) -> &'m str {
        self.0
    }
}

impl<'m> Channel<'m> {
    pub(crate) fn name(self) -> &'m str {
        self.0
    }
}

fn is_hwmon(name: &str) -> bool {
    !name.is_empty()
        && name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_' || b == b'-')
}

/// hwmon's own channel names: `in` counts from 0, the others from 1.
fn is_channel(name: &str) -> bool {
    const FROM_ONE: [&str; 5] = ["temp", "power", "fan", "curr", "energy"];
    let digits = |number: &str| !number.is_empty() && number.bytes().all(|b| b.is_ascii_digit());
    if let Some(number) = name.strip_prefix("in") {
        return digits(number);
    }
    FROM_ONE.iter().any(|prefix| {
        name.strip_prefix(prefix)
            .is_some_and(|number| digits(number) && !number.starts_with('0'))
    })
}

impl<'de: 'm, 'm> Deserialize<'de> for Hwmon<'m> {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> std::result::Result<Self, D::Error> {
        let name = <&'de str>::deserialize(deserializer)?;
        if is_hwmon(name) {
            Ok(Hwmon(name))
        } else {
            Err(D::Error::custom(format!(
                "`{name}` is not a hwmon device name"
            )))
        }
    }
}

impl<'de: 'm, 'm> Deserialize<'de> for Channel<'m> {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> std::result::Result<Self, D::Error> {
        let name = <&'de str>::deserialize(deserializer)?;
        if is_channel(name) {
            Ok(Channel(name))
        } else {
            Err(D::Error::custom(format!(
                "`{name}` is not a hwmon channel (temp1, in0, …)"
            )))
        }
    }
}

/// The manifest desktop.json names in `sensors.manifest`. No option set is
/// [`VogixError::SensorsNotConfigured`], never a default path.
pub(crate) fn manifest_path(desktop: &serde_json::Value) -> Result<&Path> {
    match desktop
        .pointer("/sensors/manifest")
        .and_then(serde_json::Value::as_str)
    {
        Some(path) => Ok(Path::new(path)),
        None => Err(VogixError::SensorsNotConfigured),
    }
}

/// The manifest at `path`, read and parsed; the errors name the path.
pub(crate) fn parse<'m>(path: &Path, text: &'m str) -> Result<Manifest<'m>> {
    serde_json::from_str(text).map_err(|parse| VogixError::SensorsManifest {
        path: path.to_owned(),
        line: parse.line(),
        column: parse.column(),
        reason: parse.to_string(),
    })
}

/// A power supply's live inputs (row 6b): the sysfs files its total power (microwatts) and its
/// temperature (millidegrees) are read from.
#[derive(Debug, PartialEq, Eq, serde::Serialize)]
pub(crate) struct PowerSupplyInputs {
    pub(crate) power: std::path::PathBuf,
    pub(crate) temperature: Option<std::path::PathBuf>,
}

/// The manifest's power-supply part, found under `hwmon_root` by its hwmon name: its first power
/// channel's input and its first temperature channel's. `None` when the manifest has no power-supply
/// part with a power channel, or no hwmon device carries its name: absent, never a guess.
pub(crate) fn power_supply_inputs(
    manifest: &Manifest<'_>,
    hwmon_root: &Path,
) -> Option<PowerSupplyInputs> {
    let inputs = part_inputs(manifest, Kind::PowerSupply, hwmon_root)?;
    Some(PowerSupplyInputs {
        power: inputs.power?,
        temperature: inputs.temperature,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const ADS_DEV1: &str = include_str!("ads-dev1.json");
    const FIXTURE: &str = "ads-dev1.json";
    const PSU_RATING: u32 = 1200;

    fn manifest(text: &str) -> Result<Manifest<'_>> {
        parse(Path::new(FIXTURE), text)
    }

    #[test]
    fn mynixos_sample_reads_typed() {
        let read = manifest(ADS_DEV1).expect("the ads-dev1 sample is schema 1");
        let kinds: Vec<Kind> = read.parts.iter().map(|part| part.kind).collect();
        assert_eq!(
            kinds,
            [
                Kind::Graphics,
                Kind::PowerSupply,
                Kind::Processor,
                Kind::Storage
            ]
        );
        let psu = &read.parts[1];
        assert_eq!(psu.hwmon.name(), "corsairpsu");
        assert_eq!(
            psu.limits.rated_power,
            NonZeroU32::new(PSU_RATING).map(Watts)
        );
        assert_eq!(read.parts[2].sensors[0].channel.name(), "temp1");
    }

    #[test]
    fn no_manifest_option_is_an_error_not_a_guess() {
        let unset = serde_json::json!({ "schema": 3, "sensors": { "manifest": null } });
        let absent = serde_json::json!({ "schema": 3 });
        for desktop in [unset, absent] {
            assert!(
                matches!(
                    manifest_path(&desktop),
                    Err(VogixError::SensorsNotConfigured)
                ),
                "with no option set vogix must not guess a path"
            );
        }
    }

    #[test]
    fn another_schema_is_refused_by_number() {
        let next = ADS_DEV1.replacen("\"schema\": 1", "\"schema\": 2", 1);
        assert_ne!(next, ADS_DEV1, "the plant must change the schema");
        let refused = manifest(&next).expect_err("schema 2 must be refused");
        assert!(
            refused.to_string().contains("schema 2 is not supported"),
            "{refused}"
        );
    }

    #[test]
    fn a_channel_hwmon_never_names_is_refused() {
        for bad in ["temp0", "tempx", "speed1", "in"] {
            let planted = ADS_DEV1.replacen("\"temp1\"", &format!("\"{bad}\""), 1);
            let refused = manifest(&planted).expect_err("a bad channel must be refused");
            assert!(
                refused.to_string().contains("is not a hwmon channel"),
                "{bad}: {refused}"
            );
        }
    }

    #[test]
    fn an_unknown_kind_or_field_is_refused() {
        let kind = ADS_DEV1.replacen("\"graphics\"", "\"gpu\"", 1);
        assert!(manifest(&kind).is_err(), "kind gpu is not schema 1");
        let field = ADS_DEV1.replacen("\"limits\"", "\"limitz\"", 1);
        assert!(
            manifest(&field).is_err(),
            "an unknown field is not schema 1"
        );
    }
}

#[cfg(test)]
mod power_supply_tests {
    use super::*;

    /// A manifest naming a power supply by a made-up hwmon name, with power and temperature channels.
    const WITH_SUPPLY: &str = r#"{ "schema": 1, "parts": [
        { "kind": "processor", "hwmon": "examplesensor", "sensors": [ { "quantity": "power", "channel": "power1" } ] },
        { "kind": "power-supply", "hwmon": "examplepsu", "sensors": [
            { "quantity": "temperature", "channel": "temp1" }, { "quantity": "power", "channel": "power1" },
            { "quantity": "power", "channel": "power2" } ] } ] }"#;
    /// A manifest with no power supply.
    const WITHOUT_SUPPLY: &str = r#"{ "schema": 1, "parts": [
        { "kind": "processor", "hwmon": "examplesensor", "sensors": [ { "quantity": "power", "channel": "power1" } ] } ] }"#;

    fn hwmon_root() -> std::path::PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR")).join("src/sensors/fixtures/hwmon")
    }

    #[test]
    fn the_power_supply_resolves_to_its_devices_inputs() {
        let read = parse(Path::new("with-supply.json"), WITH_SUPPLY).expect("a schema 1 manifest");
        let device = hwmon_root().join("hwmon1");
        let expected = PowerSupplyInputs {
            power: device.join("power1_input"),
            temperature: Some(device.join("temp1_input")),
        };
        assert_eq!(
            power_supply_inputs(&read, &hwmon_root()),
            Some(expected),
            "PSU-RESOLVE: not the part's device"
        );
    }

    #[test]
    fn no_power_supply_is_absent() {
        let read =
            parse(Path::new("without-supply.json"), WITHOUT_SUPPLY).expect("a schema 1 manifest");
        assert_eq!(
            power_supply_inputs(&read, &hwmon_root()),
            None,
            "PSU-ABSENT: a supply was invented"
        );
        let with = parse(Path::new("with-supply.json"), WITH_SUPPLY).expect("a schema 1 manifest");
        assert_eq!(
            power_supply_inputs(&with, Path::new("/nonexistent")),
            None,
            "PSU-ABSENT: no device, still found"
        );
    }
}

/// One part's live inputs, for the rail cell that shows that part: the sysfs files its power (microwatts)
/// and its temperature (millidegrees) are read from. Each is `None` when the part has no such channel.
#[derive(Debug, PartialEq, Eq, serde::Serialize)]
pub(crate) struct PartInputs {
    pub(crate) power: Option<std::path::PathBuf>,
    pub(crate) temperature: Option<std::path::PathBuf>,
}

/// The manifest's part of `kind`, found under `hwmon_root` by its hwmon name. `None` when the manifest has
/// no such part or no hwmon device carries its name: absent, never a guess.
pub(crate) fn part_inputs(
    manifest: &Manifest<'_>,
    kind: Kind,
    hwmon_root: &Path,
) -> Option<PartInputs> {
    let part = manifest.parts.iter().find(|part| part.kind == kind)?;
    let first = |quantity: Quantity| {
        part.sensors
            .iter()
            .find(|sensor| sensor.quantity == quantity)
            .map(|sensor| sensor.channel.name())
    };
    let device = std::fs::read_dir(hwmon_root)
        .ok()?
        .filter_map(std::result::Result::ok)
        .map(|entry| entry.path())
        .find(|dir| {
            std::fs::read_to_string(dir.join("name"))
                .is_ok_and(|name| name.trim() == part.hwmon.name())
        })?;
    let input = |channel: &str| device.join(format!("{channel}_input"));
    Some(PartInputs {
        power: first(Quantity::Power).map(input),
        temperature: first(Quantity::Temperature).map(input),
    })
}

#[cfg(test)]
mod part_tests {
    use super::*;

    /// A graphics part with a temperature channel, and a memory part whose DIMM sensors aren't loaded.
    const PARTS: &str = r#"{ "schema": 1, "parts": [
        { "kind": "graphics", "hwmon": "examplegpu", "sensors": [ { "quantity": "temperature", "channel": "temp2" } ] },
        { "kind": "memory", "hwmon": "exampledimm", "sensors": [ { "quantity": "temperature", "channel": "temp1" } ] } ] }"#;

    fn hwmon_root() -> std::path::PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR")).join("src/sensors/fixtures/hwmon")
    }

    #[test]
    fn the_graphics_temperature_resolves_to_its_device() {
        let read = parse(Path::new("parts.json"), PARTS).expect("a schema 1 manifest");
        let expected = PartInputs {
            power: None,
            temperature: Some(hwmon_root().join("hwmon2/temp2_input")),
        };
        assert_eq!(
            part_inputs(&read, Kind::Graphics, &hwmon_root()),
            Some(expected),
            "PART-GRAPHICS: not the part's temperature input"
        );
    }

    #[test]
    fn memory_without_its_sensors_is_absent() {
        let read = parse(Path::new("parts.json"), PARTS).expect("a schema 1 manifest");
        assert_eq!(
            part_inputs(&read, Kind::Memory, &hwmon_root()),
            None,
            "PART-MEMORY-ABSENT: a temperature was invented"
        );
        assert_eq!(
            part_inputs(&read, Kind::PowerSupply, &hwmon_root()),
            None,
            "PART-MEMORY-ABSENT: a part the manifest lacks was found"
        );
    }
}
