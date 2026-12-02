//! Tests for theme_loader module

use super::*;
use std::io::Write;
use tempfile::NamedTempFile;

/// The Gate's derived levels (PE2k) are the design system's own levels of the
/// palette's roles: foreground[-5], foreground[-3] and warning[-4], as
/// vogix-design-system scripts/vogix.py `level` computes them.
fn assert_derived_levels(colors: &HashMap<String, String>, want: [&str; 3], scheme: &str) {
    for (key, hex) in DERIVED_SEMANTIC_KEYS[1..].iter().zip(want) {
        assert_eq!(
            colors.get(*key).map(String::as_str),
            Some(hex),
            "{key} on {scheme}"
        );
    }
}

/// A design-system v1 theme carries them too, through the real load path.
#[test]
fn a_design_system_v1_theme_carries_the_derived_levels() {
    let mut file = NamedTempFile::new().unwrap();
    write!(
        file,
        "{}",
        include_str!("../../../tests/fixtures/design-system-v1/yoga/night.toml")
    )
    .unwrap();
    let colors = load_theme_colors(file.path(), Scheme::Vogix16).unwrap();
    assert_derived_levels(&colors, ["#615a55", "#7d746c", "#926b37"], "yoga night");
}

#[test]
fn test_load_theme_file_not_found() {
    let result = load_theme_colors("/nonexistent/path.toml", Scheme::Vogix16);
    assert!(result.is_err());
}

#[test]
fn test_load_vogix16_theme() {
    let mut file = NamedTempFile::new().unwrap();
    write!(
        file,
        r##"polarity = "dark"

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
"##
    )
    .unwrap();

    let colors = load_theme_colors(file.path(), Scheme::Vogix16).unwrap();
    // Every scheme carries the one selection colour, its own active without design-system levels (SEL1).
    assert_eq!(
        colors.get("selection"),
        colors.get("active"),
        "selection on Vogix16"
    );
    assert_derived_levels(&colors, ["#605c58", "#7a746e", "#5c4232"], "Vogix16");

    // Check base colors
    assert_eq!(colors.get("base00"), Some(&"#262626".to_string()));
    assert_eq!(colors.get("base05"), Some(&"#a29990".to_string()));
    assert_eq!(colors.get("base0B"), Some(&"#d7503c".to_string()));

    // Check semantic mappings
    assert_eq!(colors.get("background"), Some(&"#262626".to_string()));
    assert_eq!(colors.get("foreground_text"), Some(&"#a29990".to_string()));
    assert_eq!(colors.get("danger"), Some(&"#d7503c".to_string()));
    assert_eq!(colors.get("success"), Some(&"#4d5645".to_string()));
}

#[test]
fn test_load_base16_theme() {
    let mut file = NamedTempFile::with_suffix(".yaml").unwrap();
    write!(
        file,
        r##"system: "base16"
name: "Test Theme"
variant: "dark"
palette:
  base00: "#1e1e2e"
  base01: "#181825"
  base02: "#313244"
  base03: "#45475a"
  base04: "#585b70"
  base05: "#cdd6f4"
  base06: "#f5e0dc"
  base07: "#b4befe"
  base08: "#f38ba8"
  base09: "#fab387"
  base0A: "#f9e2af"
  base0B: "#a6e3a1"
  base0C: "#94e2d5"
  base0D: "#89b4fa"
  base0E: "#cba6f7"
  base0F: "#f2cdcd"
"##
    )
    .unwrap();

    let colors = load_theme_colors(file.path(), Scheme::Base16).unwrap();
    // Every scheme carries the one selection colour, its own active without design-system levels (SEL1).
    assert_eq!(
        colors.get("selection"),
        colors.get("base0C"),
        "selection on Base16"
    );
    assert_derived_levels(&colors, ["#6f738a", "#9399b3", "#998d7a"], "Base16");

    assert_eq!(colors.get("base00"), Some(&"#1e1e2e".to_string()));
    assert_eq!(colors.get("base05"), Some(&"#cdd6f4".to_string()));
    assert_eq!(colors.get("base08"), Some(&"#f38ba8".to_string()));
    assert_eq!(colors.get("base0D"), Some(&"#89b4fa".to_string()));
}

#[test]
fn test_load_base24_theme() {
    // Base24 uses the same format as base16
    let mut file = NamedTempFile::with_suffix(".yaml").unwrap();
    write!(
        file,
        r##"system: "base24"
name: "Test Theme"
variant: "dark"
palette:
  base00: "#1e1e2e"
  base01: "#181825"
  base02: "#313244"
  base03: "#45475a"
  base04: "#585b70"
  base05: "#cdd6f4"
  base06: "#f5e0dc"
  base07: "#b4befe"
  base08: "#f38ba8"
  base09: "#fab387"
  base0A: "#f9e2af"
  base0B: "#a6e3a1"
  base0C: "#94e2d5"
  base0D: "#89b4fa"
  base0E: "#cba6f7"
  base0F: "#f2cdcd"
  base10: "#11111b"
  base11: "#1e1e2e"
  base12: "#f38ba8"
  base13: "#f9e2af"
  base14: "#a6e3a1"
  base15: "#94e2d5"
  base16: "#89b4fa"
  base17: "#cba6f7"
"##
    )
    .unwrap();

    let colors = load_theme_colors(file.path(), Scheme::Base24).unwrap();
    // Every scheme carries the one selection colour, its own active without design-system levels (SEL1).
    assert_eq!(
        colors.get("selection"),
        colors.get("base0C"),
        "selection on Base24"
    );
    assert_derived_levels(&colors, ["#6f738a", "#9399b3", "#998d7a"], "Base24");

    // Base24 has all base16 colors plus base10-base17
    assert_eq!(colors.get("base00"), Some(&"#1e1e2e".to_string()));
    assert_eq!(colors.get("base10"), Some(&"#11111b".to_string()));
    assert_eq!(colors.get("base17"), Some(&"#cba6f7".to_string()));
}

#[test]
fn test_load_ansi16_theme() {
    let mut file = NamedTempFile::new().unwrap();
    write!(
        file,
        r##"[colors.primary]
background = "#282a36"
foreground = "#f8f8f2"

[colors.cursor]
cursor = "#f8f8f2"
text = "#282a36"

[colors.selection]
background = "#44475a"
text = "#ffffff"

[colors.normal]
black = "#21222c"
red = "#ff5555"
green = "#50fa7b"
yellow = "#f1fa8c"
blue = "#bd93f9"
magenta = "#ff79c6"
cyan = "#8be9fd"
white = "#f8f8f2"

[colors.bright]
black = "#6272a4"
red = "#ff6e6e"
green = "#69ff94"
yellow = "#ffffa5"
blue = "#d6acff"
magenta = "#ff92df"
cyan = "#a4ffff"
white = "#ffffff"
"##
    )
    .unwrap();

    let colors = load_theme_colors(file.path(), Scheme::Ansi16).unwrap();
    // Every scheme carries the one selection colour, its own active without design-system levels (SEL1).
    assert_eq!(
        colors.get("selection"),
        colors.get("color06"),
        "selection on Ansi16"
    );
    assert_derived_levels(&colors, ["#848588", "#b1b1b1", "#969c67"], "Ansi16");

    // Primary colors
    assert_eq!(colors.get("background"), Some(&"#282a36".to_string()));
    assert_eq!(colors.get("foreground"), Some(&"#f8f8f2".to_string()));

    // Cursor
    assert_eq!(colors.get("cursor_bg"), Some(&"#f8f8f2".to_string()));
    assert_eq!(colors.get("cursor_fg"), Some(&"#282a36".to_string()));

    // Selection
    assert_eq!(colors.get("selection_bg"), Some(&"#44475a".to_string()));
    assert_eq!(colors.get("selection_fg"), Some(&"#ffffff".to_string()));

    // Normal colors
    assert_eq!(colors.get("color00"), Some(&"#21222c".to_string()));
    assert_eq!(colors.get("color01"), Some(&"#ff5555".to_string()));
    assert_eq!(colors.get("color02"), Some(&"#50fa7b".to_string()));
    assert_eq!(colors.get("color07"), Some(&"#f8f8f2".to_string()));

    // Bright colors
    assert_eq!(colors.get("color08"), Some(&"#6272a4".to_string()));
    assert_eq!(colors.get("color09"), Some(&"#ff6e6e".to_string()));
    assert_eq!(colors.get("color15"), Some(&"#ffffff".to_string()));
}

#[test]
fn test_load_invalid_vogix16_theme() {
    let mut file = NamedTempFile::new().unwrap();
    write!(file, "this is not valid toml {{{{").unwrap();

    let result = load_theme_colors(file.path(), Scheme::Vogix16);
    assert!(result.is_err());
}

#[test]
fn test_load_invalid_base16_theme() {
    let mut file = NamedTempFile::new().unwrap();
    write!(file, "this: is: not: valid: yaml: {{{{").unwrap();

    let result = load_theme_colors(file.path(), Scheme::Base16);
    assert!(result.is_err());
}

#[test]
fn test_load_ansi16_partial_colors() {
    // Test that missing optional sections don't cause errors
    let mut file = NamedTempFile::new().unwrap();
    write!(
        file,
        r##"[colors.primary]
background = "#282a36"
foreground = "#f8f8f2"

[colors.normal]
black = "#21222c"
red = "#ff5555"
"##
    )
    .unwrap();

    let colors = load_theme_colors(file.path(), Scheme::Ansi16).unwrap();
    // Every scheme carries the one selection colour, its own active without design-system levels (SEL1).
    assert_eq!(
        colors.get("selection"),
        colors.get("color06"),
        "selection on Ansi16"
    );

    assert_eq!(colors.get("background"), Some(&"#282a36".to_string()));
    assert_eq!(colors.get("color00"), Some(&"#21222c".to_string()));
    assert_eq!(colors.get("color01"), Some(&"#ff5555".to_string()));
    // Missing colors should not be in the map
    assert!(!colors.contains_key("color02"));
    assert!(!colors.contains_key("cursor_bg"));
}

/// The background below 0 sinks toward the palette's near extreme, half way at
/// -steps (DSY1V): every background scale vector of the design system's
/// conformance vectors (tests/fixtures/design-system-v1/background-levels.json),
/// hex for hex, at -steps..+steps.
#[test]
fn background_levels_are_the_design_system_vectors() {
    let fixture: serde_json::Value = serde_json::from_str(include_str!(
        "../../../tests/fixtures/design-system-v1/background-levels.json"
    ))
    .unwrap();
    let vectors = fixture["vectors"].as_array().unwrap();
    assert_eq!(vectors.len(), 12);
    for vector in vectors {
        let colors: HashMap<String, String> =
            serde_json::from_value(vector["colors"].clone()).unwrap();
        let polarity = design_system_v1::Polarity::parse(vector["polarity"].as_str().unwrap());
        let steps = u8::try_from(vector["steps"].as_u64().unwrap()).unwrap();
        let top = i8::try_from(steps).unwrap();
        let got: Vec<String> = (top.checked_neg().unwrap()..=top)
            .map(|j| {
                design_system_v1::level(
                    &colors,
                    design_system_v1::Scale::Background,
                    j,
                    steps,
                    polarity,
                )
                .unwrap()
            })
            .collect();
        let want: Vec<String> = serde_json::from_value(vector["levels"].clone()).unwrap();
        assert_eq!(got, want, "{} ±{steps}", vector["palette"]);
    }
}

/// The design system's §8 import (MT1b2): every derive_bright and every
/// import_base16 vector of its conformance vectors
/// (tests/fixtures/design-system-v1/import-vectors.json), hex for hex, with
/// each role's placed level.
#[test]
fn imports_are_the_design_system_vectors() {
    let fixture: serde_json::Value = serde_json::from_str(include_str!(
        "../../../tests/fixtures/design-system-v1/import-vectors.json"
    ))
    .unwrap();
    let brights = fixture["derive_bright"].as_array().unwrap();
    assert_eq!(brights.len(), 4);
    for vector in brights {
        let normal = vector["normal"].as_str().unwrap();
        let polarity =
            design_system_v1::Polarity::parse(vector["polarity"].as_str().unwrap()).unwrap();
        assert_eq!(
            design_system_v1::import::derive_bright(normal, polarity).as_deref(),
            vector["bright"].as_str(),
            "derive_bright {normal}"
        );
    }
    let imports = fixture["import_base16"].as_array().unwrap();
    assert_eq!(imports.len(), 4);
    for vector in imports {
        let input: HashMap<String, String> =
            serde_json::from_value(vector["input"].clone()).unwrap();
        let want: HashMap<String, String> =
            serde_json::from_value(vector["output"].clone()).unwrap();
        let levels: HashMap<String, u8> = serde_json::from_value(vector["levels"].clone()).unwrap();
        let got = design_system_v1::import::import_base16(&input).unwrap();
        assert_eq!(got.palette, want, "import_base16 {}", input["base00"]);
        assert_eq!(
            got.levels, levels,
            "import_base16 {} levels",
            input["base00"]
        );
    }
}

/// An old-format vogix16 file imports through base16 by its roles (decisions/0247
/// Changes): each role's colour sits on its imported scale at the level it was
/// placed at, within one 8-bit code per channel, so the import placed it from
/// the role's own slot, not by hue.
#[test]
fn an_old_format_vogix16_theme_imports_by_its_roles() {
    let file: HashMap<String, String> = [
        ("background", "#282c34"),
        ("background_surface", "#3f4451"),
        ("background_selection", "#4f5666"),
        ("foreground_comment", "#545862"),
        ("foreground_border", "#9196a1"),
        ("foreground_text", "#abb2bf"),
        ("foreground_heading", "#e6e6e6"),
        ("foreground_bright", "#ffffff"),
        ("danger", "#e06c75"),
        ("notice", "#d19a66"),
        ("warning", "#e5c07b"),
        ("success", "#98c379"),
        ("active", "#56b6c2"),
        ("link", "#61afef"),
        ("highlight", "#c678dd"),
        ("special", "#be5046"),
    ]
    .map(|(key, value)| (key.to_owned(), value.to_owned()))
    .into();
    let palette = design_system_v1::import::from_vogix16_roles(&file).unwrap();
    let base16: HashMap<String, String> = [
        ("base00", "background"),
        ("base03", "foreground_comment"),
        ("base05", "foreground_text"),
        ("base07", "foreground_bright"),
        ("base08", "danger"),
        ("base0a", "warning"),
        ("base0b", "success"),
        ("base0c", "active"),
        ("base0d", "link"),
        ("base0e", "highlight"),
    ]
    .map(|(slot, key)| (slot.to_owned(), file[key].clone()))
    .into();
    let placed = design_system_v1::import::import_base16(&base16)
        .unwrap()
        .levels;
    let channels = |hex: &str| {
        [1, 3, 5].map(|at| i16::from(u8::from_str_radix(&hex[at..at + 2], 16).unwrap()))
    };
    for (scale, role) in [
        (design_system_v1::Scale::Danger, "danger"),
        (design_system_v1::Scale::Success, "success"),
        (design_system_v1::Scale::Warning, "warning"),
        (design_system_v1::Scale::Link, "link"),
        (design_system_v1::Scale::Highlight, "highlight"),
        (design_system_v1::Scale::Active, "active"),
    ] {
        let level = i8::try_from(placed[role]).unwrap();
        let got = design_system_v1::level(&palette, scale, level, 10, None).unwrap();
        let near = channels(&got)
            .iter()
            .zip(channels(&file[role]))
            .all(|(a, b)| (a - b).abs() <= 1);
        assert!(
            near,
            "{role} at level {level}: {got}, the file's {}",
            file[role]
        );
    }
}

/// LFX21: every scheme carries `background_border`, the design system's
/// background +3 — the same entry theme.json's levels hold — and it is not
/// the background itself.
#[test]
fn every_scheme_carries_the_background_border() {
    let ramp = |prefix: &str, upper: bool| -> HashMap<String, String> {
        (0..16)
            .map(|i: u8| {
                let b = format!("{:02x}", 0x20 + i * 0x0c);
                let slot = if upper {
                    format!("{prefix}{i:02X}")
                } else {
                    format!("{prefix}{i:02}")
                };
                (slot, format!("#{b}{b}{b}"))
            })
            .collect()
    };
    for (scheme, mut colors, background) in [
        (Scheme::Base16, ramp("base", true), "base00"),
        (Scheme::Ansi16, ramp("color", false), "color00"),
    ] {
        add_derived_keys(&mut colors, scheme);
        let border = colors.get("background_border").map(String::as_str);
        let level = design_system_v1::level_key(Scale::Background, 3);
        assert_eq!(border, colors.get(&level).map(String::as_str), "{scheme:?}");
        assert_ne!(
            border,
            colors.get(background).map(String::as_str),
            "{scheme:?}"
        );
    }
}

/// OUT2: background_border pinned on one dark and one light base16 theme, so
/// a drift in the design system's background +3 shows here (catppuccin-latte
/// was where the two mirrors parted).
#[test]
fn background_border_is_pinned_dark_and_light() {
    let ramp = |light: bool| -> HashMap<String, String> {
        (0..16u8)
            .map(|i| {
                let step = if light {
                    0xf0 - i * 0x0c
                } else {
                    0x20 + i * 0x0c
                };
                (
                    format!("base{i:02X}"),
                    format!("#{step:02x}{step:02x}{step:02x}"),
                )
            })
            .collect()
    };
    for (light, want) in [(false, "#2a2a2a"), (true, "#e5e5e5")] {
        let mut colors = ramp(light);
        add_derived_keys(&mut colors, Scheme::Base16);
        assert_eq!(
            colors.get("background_border").map(String::as_str),
            Some(want),
            "light={light}"
        );
    }
}
