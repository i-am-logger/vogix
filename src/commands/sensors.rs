//! `vogix sensors`: the sensors manifest's live inputs, resolved for the desktop (row 6b). The desktop runs
//! it once at start, and again only when a read fails.

use std::path::Path;

use crate::cli::SensorsCommands;
use crate::errors::{Result, VogixError};

/// Where the kernel lists hwmon devices.
const HWMON_ROOT: &str = "/sys/class/hwmon";

/// Prints the power supply's input files as JSON, or `null` when the manifest has none.
pub fn handle_sensors(command: &SensorsCommands) -> Result<()> {
    let read_manifest = |manifest: &std::path::PathBuf| {
        std::fs::read_to_string(manifest).map_err(|source| VogixError::SensorsManifestRead {
            path: manifest.clone(),
            source,
        })
    };
    match command {
        SensorsCommands::PowerSupply { manifest } => {
            let text = read_manifest(manifest)?;
            let read = crate::sensors::parse(manifest, &text)?;
            let inputs = crate::sensors::power_supply_inputs(&read, Path::new(HWMON_ROOT));
            println!("{}", serde_json::to_string(&inputs)?);
            Ok(())
        }
        SensorsCommands::Part { kind, manifest } => {
            let text = read_manifest(manifest)?;
            let read = crate::sensors::parse(manifest, &text)?;
            let inputs = crate::sensors::part_inputs(&read, *kind, Path::new(HWMON_ROOT));
            println!("{}", serde_json::to_string(&inputs)?);
            Ok(())
        }
    }
}
