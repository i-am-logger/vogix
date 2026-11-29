//! vogix16 theme color loader
//!
//! Loads colors from vogix16 TOML files and generates semantic color mappings.
//!
//! File format:
//! ```toml
//! polarity = "dark"
//! [colors]
//! base00 = "#262626"
//! base01 = "#333333"
//! ...
//! ```

use crate::errors::{Result, VogixError};
use serde::Deserialize;
use std::collections::HashMap;
use std::path::Path;

/// Internal struct for parsing vogix16 TOML files.
/// `colors` and the polarity; serde ignores other fields in the TOML.
#[derive(Deserialize)]
struct Vogix16Theme {
    colors: HashMap<String, String>,
    /// "dark" or "light": where a design-system v1 background sinks below 0 (DSY1V)
    polarity: Option<String>,
}

/// Load colors from a vogix16 theme file
///
/// The file's key set tells its format: the vogix16 slots base00..base0F are
/// read as they are; design-system v1's 16 role keys are translated into
/// those slots first (super::design_system_v1, V2A); anything else is an
/// error that names the file and the missing keys.
///
/// Returns base colors plus semantic aliases (e.g., "background", "foreground_text").
pub fn load(content: &str, path: &Path) -> Result<HashMap<String, String>> {
    use pr4xis::category::FinitelyGenerated;
    use pr4xis_domains::applied::hmi::theming::schemes::Vogix16Semantic;

    let theme: Vogix16Theme = toml::from_str(content).map_err(VogixError::TomlParse)?;

    let has_every_slot = Vogix16Semantic::variants()
        .iter()
        .all(|semantic| theme.colors.contains_key(semantic.to_slot().key()));
    let missing_roles = super::design_system_v1::missing_roles(&theme.colors);

    // The base16-shaped colors (base00..0F), read or translated.
    let slots = if has_every_slot {
        theme.colors.clone()
    } else if missing_roles.is_empty() {
        super::design_system_v1::to_vogix16(
            &theme.colors,
            theme
                .polarity
                .as_deref()
                .and_then(super::design_system_v1::Polarity::parse),
        )
        .map_err(|reason| VogixError::InvalidTheme(format!("{}: {reason}", path.display())))?
    } else {
        return Err(VogixError::InvalidTheme(format!(
            "{}: neither the vogix16 slots base00..base0F nor design-system v1's roles (missing: {})",
            path.display(),
            missing_roles.join(", ")
        )));
    };
    let mut colors = slots.clone();
    // A v1 file also carries every scale's levels, at its declared polarity
    // (dark when none, as the Nix import reads it; decisions/0247 A).
    if !has_every_slot && missing_roles.is_empty() {
        let polarity = theme
            .polarity
            .as_deref()
            .and_then(super::design_system_v1::Polarity::parse)
            .or(Some(super::design_system_v1::Polarity::Dark));
        colors.extend(
            super::design_system_v1::level_keys(&theme.colors, polarity).unwrap_or_default(),
        );
    }

    // Add vogix16 semantic aliases sourced from the praxis ontology — the single
    // definition of the slot↔role mapping (base08=success, base0B=danger, …) and
    // the snake_case key names — instead of a table duplicated here.
    for semantic in Vogix16Semantic::variants() {
        if let Some(v) = slots.get(semantic.to_slot().key()) {
            colors.insert(semantic.key().to_string(), v.clone());
        }
    }

    Ok(colors)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_load_vogix16_colors() {
        let content = r##"polarity = "dark"

[colors]
base00 = "#262626"
base01 = "#333333"
base02 = "#3b3028"
base03 = "#54433a"
base04 = "#6c5d53"
base05 = "#a29990"
base06 = "#cbc3bc"
base07 = "#f6f5f0"
base08 = "#4d5645"
base09 = "#835538"
base0A = "#bfa46f"
base0B = "#d7503c"
base0C = "#8694a8"
base0D = "#658fbd"
base0E = "#896ea4"
base0F = "#7a5c42"
"##;

        let colors = load(content, Path::new("test.toml")).unwrap();

        // Check base colors exist
        assert_eq!(colors.get("base00"), Some(&"#262626".to_string()));
        assert_eq!(colors.get("base0F"), Some(&"#7a5c42".to_string()));

        // Check semantic mappings
        assert_eq!(colors.get("background"), Some(&"#262626".to_string()));
        assert_eq!(colors.get("foreground_text"), Some(&"#a29990".to_string()));
        assert_eq!(colors.get("danger"), Some(&"#d7503c".to_string()));
    }

    /// design-system v1 files (16 role keys) load as the base slots that the
    /// design system's reference computes through vogix's v1 table (V2A).
    #[test]
    fn design_system_v1_files_load_as_the_reference_base_slots() {
        let fixtures = [
            (
                "yoga-night",
                include_str!("../../../tests/fixtures/design-system-v1/yoga/night.toml"),
            ),
            (
                "yoga-day",
                include_str!("../../../tests/fixtures/design-system-v1/yoga/day.toml"),
            ),
            (
                "cyber-night",
                include_str!("../../../tests/fixtures/design-system-v1/cyber/night.toml"),
            ),
            (
                "cyber-day",
                include_str!("../../../tests/fixtures/design-system-v1/cyber/day.toml"),
            ),
        ];
        let expected: HashMap<String, HashMap<String, String>> = toml::from_str(include_str!(
            "../../../tests/fixtures/design-system-v1/expected.toml"
        ))
        .unwrap();
        for (name, content) in fixtures {
            let colors = load(content, Path::new(name)).unwrap();
            for (slot, hex) in &expected[name] {
                assert_eq!(colors.get(slot), Some(hex), "{name}: {slot}");
            }
            // and the semantic aliases follow the slots
            assert_eq!(
                colors.get("background_surface"),
                expected[name].get("base01"),
                "{name}"
            );
        }
    }

    /// A file with neither key set is an error naming what is missing.
    #[test]
    fn a_file_with_neither_key_set_names_the_missing_keys() {
        let content = "polarity = \"dark\"\n[colors]\nbackground = \"#000000\"\n";
        let error = load(content, Path::new("partial.toml"))
            .unwrap_err()
            .to_string();
        assert!(
            error.contains("partial.toml") && error.contains("foreground"),
            "{error}"
        );
    }

    #[test]
    fn test_load_invalid_toml() {
        let result = load("not valid toml {{", Path::new("test.toml"));
        assert!(result.is_err());
    }

    #[test]
    fn test_derives_all_16_aliases_from_praxis() {
        use pr4xis::category::FinitelyGenerated;
        use pr4xis_domains::applied::hmi::theming::base16::ColorSlot;
        use pr4xis_domains::applied::hmi::theming::schemes::Vogix16Semantic;
        let body: String = ColorSlot::variants()
            .iter()
            .filter(|s| s.is_base16())
            .map(|s| format!("{} = \"#101010\"\n", s.key()))
            .collect();
        let colors = load(&format!("[colors]\n{body}"), Path::new("t.toml")).unwrap();
        for s in Vogix16Semantic::variants() {
            assert!(colors.contains_key(s.key()), "missing alias {}", s.key());
        }
    }
}
