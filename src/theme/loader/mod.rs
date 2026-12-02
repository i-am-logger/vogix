//! Theme color loading from different scheme formats
//!
//! Each scheme has its own loader module:
//! - vogix16: TOML files with `polarity` and `[colors]` section + semantic mappings
//! - base16_24: YAML files with `palette` section (handles both base16 and base24)
//! - ansi16: TOML files in Alacritty format with nested color sections

mod ansi16;
mod base16_24;
mod design_system_v1;
#[cfg(test)]
mod tests;
mod vogix16;

use crate::errors::{Result, VogixError};
use crate::scheme::Scheme;
use design_system_v1::Scale;
use std::collections::HashMap;
use std::fs;
use std::path::Path;

/// Load colors from a theme file based on the scheme type
///
/// Returns a HashMap of color names to hex values (e.g., "base00" -> "#1e1e2e")
/// vogix's derived semantic keys, beside praxis's 16 (SEL1, PE2k;
/// nix/modules/lib/vogix16.nix `derivedSemanticKeys` mirrors it).
pub const DERIVED_SEMANTIC_KEYS: [&str; 5] = [
    design_system_v1::SELECTION_KEY,
    design_system_v1::DERIVED_LEVELS[0].0,
    design_system_v1::DERIVED_LEVELS[1].0,
    design_system_v1::DERIVED_LEVELS[2].0,
    design_system_v1::DERIVED_LEVELS[3].0,
];

pub fn load_theme_colors<P: AsRef<Path>>(
    path: P,
    scheme: Scheme,
) -> Result<HashMap<String, String>> {
    let path = path.as_ref();
    let content =
        fs::read_to_string(path).map_err(|_| VogixError::ConfigNotFound(path.to_path_buf()))?;

    let mut colors = match scheme {
        Scheme::Vogix16 => vogix16::load(&content, path),
        Scheme::Base16 | Scheme::Base24 => base16_24::load(&content, path),
        Scheme::Ansi16 => ansi16::load(&content, path),
    }?;
    add_derived_keys(&mut colors, scheme);
    Ok(colors)
}

/// vogix's derived keys (DERIVED_SEMANTIC_KEYS) for a scheme's colour map.
pub(crate) fn add_derived_keys(colors: &mut HashMap<String, String>, scheme: Scheme) {
    add_level_keys(colors, scheme);
    // Every theme has the one selection colour (SEL1); without design-system
    // levels it is the scheme's own active slot.
    let active_slot = match scheme {
        Scheme::Vogix16 => "active",
        Scheme::Base16 | Scheme::Base24 => "base0C",
        Scheme::Ansi16 => "color06",
    };
    if !colors.contains_key(design_system_v1::SELECTION_KEY)
        && let Some(active) = colors.get(active_slot).cloned()
    {
        colors.insert(design_system_v1::SELECTION_KEY.to_owned(), active);
    }
    // The derived levels (PE2k) in every scheme, from the slots that hold the
    // design system's roles: the same mix as a v1 theme's levels.
    let role_slot = |scale: Scale| match (scheme, scale) {
        (Scheme::Vogix16, Scale::Foreground) => Some("foreground_text"),
        (Scheme::Vogix16, Scale::Warning) => Some("warning"),
        (Scheme::Vogix16, Scale::Background) => Some("background"),
        (Scheme::Base16 | Scheme::Base24, Scale::Foreground) => Some("base05"),
        (Scheme::Base16 | Scheme::Base24, Scale::Warning) => Some("base0A"),
        (Scheme::Base16 | Scheme::Base24, Scale::Background) => Some("base00"),
        (Scheme::Ansi16, Scale::Foreground) => Some("color07"),
        (Scheme::Ansi16, Scale::Warning) => Some("color03"),
        (Scheme::Ansi16, Scale::Background) => Some("color00"),
        _ => None,
    };
    let background = role_slot(Scale::Background).and_then(|slot| colors.get(slot).cloned());
    for (key, scale, level) in design_system_v1::DERIVED_LEVELS {
        // A level above 0 (background +3, LFX21) is the level theme.json holds.
        if level.steps() > 0 {
            if let Some(hex) = colors
                .get(&design_system_v1::level_key(scale, level.steps()))
                .cloned()
            {
                colors.insert(key.to_owned(), hex);
            }
            continue;
        }
        let from = role_slot(scale).and_then(|slot| colors.get(slot).cloned());
        if let (Some(from), Some(background)) = (from.as_deref(), background.as_deref())
            && let Some(hex) = design_system_v1::below(from, background, level)
        {
            colors.insert(key.to_owned(), hex);
        }
    }
}

/// Which palette a theme's levels are computed from (decisions/0247 A).
#[derive(Clone, Copy, Debug, PartialEq, Eq, clap::ValueEnum)]
pub enum LevelsPalette {
    /// A design-system v1 file's own roles, at the theme's declared polarity.
    DesignSystem,
    /// The scheme's colours through the design system's import (DS §8).
    Imported,
}

/// A theme.json with its `levels` and derived levels (PE2k) filled in: the
/// build step that computes them once per theme, cached in the store, so Nix
/// evaluation never runs the design system's maths (MT1b3, decisions/0247).
/// The output is compact with sorted keys, byte-equal to `builtins.toJSON`.
pub fn theme_json_with_levels(
    theme_json: &str,
    colors: &HashMap<String, String>,
    palette: LevelsPalette,
) -> Result<String> {
    use serde_json::{Map, Value};
    let invalid = |what: &str| VogixError::InvalidTheme(format!("theme.json: {what}"));
    let mut document: Map<String, Value> = serde_json::from_str(theme_json)?;
    let text = |name: &str| {
        document
            .get(name)
            .and_then(Value::as_str)
            .map(str::to_owned)
    };
    let scheme: Scheme = text("scheme")
        .ok_or_else(|| invalid("no scheme"))?
        .parse()
        .map_err(|_| invalid("an unknown scheme"))?;
    let polarity = text("polarity");
    let mut keys = colors.clone();
    match palette {
        LevelsPalette::DesignSystem => keys.extend(
            design_system_v1::level_keys(
                colors,
                polarity
                    .as_deref()
                    .and_then(design_system_v1::Polarity::parse),
            )
            .ok_or_else(|| invalid("a design-system palette missing a role"))?,
        ),
        LevelsPalette::Imported => add_level_keys(&mut keys, scheme),
    }
    let levels = design_system_v1::levels_document(&keys)
        .ok_or_else(|| invalid("colours that give no levels"))?;
    let derived =
        design_system_v1::derived_levels(&keys).ok_or_else(|| invalid("no derived levels"))?;
    let semantic = document
        .entry("semantic")
        .or_insert_with(|| Value::Object(Map::new()))
        .as_object_mut()
        .ok_or_else(|| invalid("a semantic that is not an object"))?;
    for (key, hex) in derived {
        semantic.insert(key.to_owned(), Value::String(hex));
    }
    document.insert("levels".to_owned(), Value::Object(levels));
    Ok(serde_json::to_string(&document)?)
}

/// Every scale's levels (decisions/0247 A) for a theme that does not carry
/// them yet: its v1 palette through the design system's §8 import, at the
/// design system's own polarity rule, as the Nix generator computes them.
fn add_level_keys(colors: &mut HashMap<String, String>, scheme: Scheme) {
    use design_system_v1::import;
    if colors.contains_key(&design_system_v1::level_key(Scale::Active, 0)) {
        return;
    }
    let palette = match scheme {
        Scheme::Vogix16 => import::from_vogix16_roles(colors),
        Scheme::Base16 => import::import_base16(colors).map(|imported| imported.palette),
        Scheme::Base24 => import::from_base24(colors),
        Scheme::Ansi16 => import::from_ansi16(colors),
    };
    if let Some(palette) = palette
        && let Some(keys) = design_system_v1::level_keys(&palette, import::polarity_of(&palette))
    {
        colors.extend(keys);
    }
}
