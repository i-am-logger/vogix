//! Tests for template module

use super::*;
use std::collections::HashMap;
use std::io::Write;
use tempfile::NamedTempFile;

fn sample_colors() -> HashMap<String, String> {
    let mut colors = HashMap::new();
    colors.insert("base00".to_string(), "#1e1e2e".to_string());
    colors.insert("base01".to_string(), "#181825".to_string());
    colors.insert("base02".to_string(), "#313244".to_string());
    colors.insert("base03".to_string(), "#45475a".to_string());
    colors.insert("base04".to_string(), "#585b70".to_string());
    colors.insert("base05".to_string(), "#cdd6f4".to_string());
    colors.insert("base06".to_string(), "#f5e0dc".to_string());
    colors.insert("base07".to_string(), "#b4befe".to_string());
    colors.insert("base08".to_string(), "#f38ba8".to_string());
    colors.insert("base09".to_string(), "#fab387".to_string());
    colors.insert("base0A".to_string(), "#f9e2af".to_string());
    colors.insert("base0B".to_string(), "#a6e3a1".to_string());
    colors.insert("base0C".to_string(), "#94e2d5".to_string());
    colors.insert("base0D".to_string(), "#89b4fa".to_string());
    colors.insert("base0E".to_string(), "#cba6f7".to_string());
    colors.insert("base0F".to_string(), "#f2cdcd".to_string());
    colors
}

#[test]
fn test_render_template_string_simple() {
    let colors = sample_colors();
    let template = r##"background = "{{ colors.base00 }}""##;

    let result = render_template_string(template, &colors, &HashMap::new()).unwrap();
    assert_eq!(result, "background = \"#1e1e2e\"");
}

#[test]
fn test_render_template_string_multiple_colors() {
    let colors = sample_colors();
    let template = r##"[colors.primary]
background = "{{ colors.base00 }}"
foreground = "{{ colors.base05 }}"

[colors.normal]
red = "{{ colors.base08 }}"
green = "{{ colors.base0B }}""##;

    let result = render_template_string(template, &colors, &HashMap::new()).unwrap();
    assert!(result.contains("background = \"#1e1e2e\""));
    assert!(result.contains("foreground = \"#cdd6f4\""));
    assert!(result.contains("red = \"#f38ba8\""));
    assert!(result.contains("green = \"#a6e3a1\""));
}

#[test]
fn test_render_template_string_preserves_non_template_content() {
    let colors = sample_colors();
    let template = r##"[font]
size = 12

[colors.primary]
background = "{{ colors.base00 }}""##;

    let result = render_template_string(template, &colors, &HashMap::new()).unwrap();
    assert!(result.contains("[font]"));
    assert!(result.contains("size = 12"));
    assert!(result.contains("background = \"#1e1e2e\""));
}

#[test]
fn test_render_template_string_missing_variable() {
    let colors = sample_colors();
    let template = r##"background = "{{ colors.nonexistent }}""##;

    let result = render_template_string(template, &colors, &HashMap::new());
    // Tera errors on missing variables by default (strict mode)
    assert!(result.is_err());
}

#[test]
fn test_render_template_string_invalid_syntax() {
    let colors = sample_colors();
    // Missing closing braces
    let template = r##"background = "{{ colors.base00 }""##;

    let result = render_template_string(template, &colors, &HashMap::new());
    assert!(result.is_err());
}

#[test]
fn test_render_template_from_file() {
    let colors = sample_colors();

    let mut template_file = NamedTempFile::new().unwrap();
    write!(
        template_file,
        "[colors.primary]\nbackground = \"{{{{ colors.base00 }}}}\"\nforeground = \"{{{{ colors.base05 }}}}\""
    )
    .unwrap();

    let result = render_template(template_file.path(), &colors, &HashMap::new()).unwrap();
    assert!(result.contains("background = \"#1e1e2e\""));
    assert!(result.contains("foreground = \"#cdd6f4\""));
}

#[test]
fn test_render_template_file_not_found() {
    let colors = sample_colors();
    let result = render_template("/nonexistent/template.vogix", &colors, &HashMap::new());
    assert!(result.is_err());
}

#[test]
fn test_full_alacritty_template() {
    let colors = sample_colors();
    let template = r##"[colors.primary]
background = "{{ colors.base00 }}"
foreground = "{{ colors.base05 }}"

[colors.cursor]
cursor = "{{ colors.base05 }}"
text = "{{ colors.base00 }}"

[colors.normal]
black = "{{ colors.base00 }}"
red = "{{ colors.base08 }}"
green = "{{ colors.base0B }}"
yellow = "{{ colors.base0A }}"
blue = "{{ colors.base0D }}"
magenta = "{{ colors.base0E }}"
cyan = "{{ colors.base0C }}"
white = "{{ colors.base05 }}"

[colors.bright]
black = "{{ colors.base03 }}"
red = "{{ colors.base08 }}"
green = "{{ colors.base0B }}"
yellow = "{{ colors.base0A }}"
blue = "{{ colors.base0D }}"
magenta = "{{ colors.base0E }}"
cyan = "{{ colors.base0C }}"
white = "{{ colors.base07 }}""##;

    let result = render_template_string(template, &colors, &HashMap::new()).unwrap();

    // Verify key color mappings
    assert!(result.contains("background = \"#1e1e2e\""));
    assert!(result.contains("foreground = \"#cdd6f4\""));
    assert!(result.contains("red = \"#f38ba8\""));
    assert!(result.contains("green = \"#a6e3a1\""));
    assert!(result.contains("blue = \"#89b4fa\""));
}

// Integration tests for actual template files
#[test]
fn test_render_base16_alacritty_template_file() {
    let template_path = std::path::Path::new("templates/base16/alacritty.toml.vogix");
    if !template_path.exists() {
        // Skip if templates not present (e.g., in CI without full checkout)
        return;
    }

    let colors = sample_colors();
    let result = render_template(template_path, &colors, &HashMap::new()).unwrap();

    // Verify the template renders correctly
    assert!(result.contains("background = \"#1e1e2e\""));
    assert!(result.contains("foreground = \"#cdd6f4\""));
    assert!(result.contains("[colors.primary]"));
    assert!(result.contains("[colors.normal]"));
    assert!(result.contains("[colors.bright]"));
}

fn sample_vogix16_colors() -> HashMap<String, String> {
    let mut colors = HashMap::new();
    // Monochromatic
    colors.insert("background".to_string(), "#262626".to_string());
    colors.insert("background_surface".to_string(), "#333333".to_string());
    colors.insert("background_selection".to_string(), "#4d4d4d".to_string());
    colors.insert("foreground_comment".to_string(), "#666666".to_string());
    colors.insert("foreground_border".to_string(), "#808080".to_string());
    colors.insert("foreground_text".to_string(), "#cccccc".to_string());
    colors.insert("foreground_heading".to_string(), "#e6e6e6".to_string());
    colors.insert("foreground_bright".to_string(), "#ffffff".to_string());
    // Functional
    colors.insert("danger".to_string(), "#e06c75".to_string());
    colors.insert("warning".to_string(), "#e5c07b".to_string());
    colors.insert("notice".to_string(), "#d19a66".to_string());
    colors.insert("success".to_string(), "#98c379".to_string());
    colors.insert("active".to_string(), "#56b6c2".to_string());
    colors.insert("link".to_string(), "#61afef".to_string());
    colors.insert("highlight".to_string(), "#c678dd".to_string());
    colors.insert("special".to_string(), "#be5046".to_string());
    colors
}

#[test]
fn test_render_vogix16_alacritty_template_file() {
    let template_path = std::path::Path::new("templates/vogix16/alacritty.toml.vogix");
    if !template_path.exists() {
        return;
    }

    let colors = sample_vogix16_colors();
    let result = render_template(template_path, &colors, &HashMap::new()).unwrap();

    // Verify semantic color mappings
    assert!(result.contains("background = \"#262626\""));
    assert!(result.contains("foreground = \"#cccccc\""));
    assert!(result.contains("red = \"#e06c75\"")); // danger
    assert!(result.contains("green = \"#98c379\"")); // success
}

fn sample_ansi16_colors() -> HashMap<String, String> {
    let mut colors = HashMap::new();
    colors.insert("background".to_string(), "#1d1f21".to_string());
    colors.insert("foreground".to_string(), "#c5c8c6".to_string());
    colors.insert("cursor_bg".to_string(), "#c5c8c6".to_string());
    colors.insert("cursor_fg".to_string(), "#1d1f21".to_string());
    colors.insert("selection_bg".to_string(), "#373b41".to_string());
    colors.insert("selection_fg".to_string(), "#c5c8c6".to_string());
    // Normal colors
    colors.insert("color00".to_string(), "#1d1f21".to_string());
    colors.insert("color01".to_string(), "#cc6666".to_string());
    colors.insert("color02".to_string(), "#b5bd68".to_string());
    colors.insert("color03".to_string(), "#f0c674".to_string());
    colors.insert("color04".to_string(), "#81a2be".to_string());
    colors.insert("color05".to_string(), "#b294bb".to_string());
    colors.insert("color06".to_string(), "#8abeb7".to_string());
    colors.insert("color07".to_string(), "#c5c8c6".to_string());
    // Bright colors
    colors.insert("color08".to_string(), "#969896".to_string());
    colors.insert("color09".to_string(), "#cc6666".to_string());
    colors.insert("color10".to_string(), "#b5bd68".to_string());
    colors.insert("color11".to_string(), "#f0c674".to_string());
    colors.insert("color12".to_string(), "#81a2be".to_string());
    colors.insert("color13".to_string(), "#b294bb".to_string());
    colors.insert("color14".to_string(), "#8abeb7".to_string());
    colors.insert("color15".to_string(), "#ffffff".to_string());
    colors
}

#[test]
fn test_render_ansi16_alacritty_template_file() {
    let template_path = std::path::Path::new("templates/ansi16/alacritty.toml.vogix");
    if !template_path.exists() {
        return;
    }

    let colors = sample_ansi16_colors();
    let result = render_template(template_path, &colors, &HashMap::new()).unwrap();

    // Verify ANSI color mappings
    assert!(result.contains("background = \"#1d1f21\""));
    assert!(result.contains("foreground = \"#c5c8c6\""));
    assert!(result.contains("red = \"#cc6666\"")); // color01
    assert!(result.contains("green = \"#b5bd68\"")); // color02
}

#[test]
fn test_hex_to_rgb_filter() {
    let mut colors = HashMap::new();
    colors.insert("red".to_string(), "#FF5733".to_string());

    let template = "{{ colors.red | hex_to_rgb }}";
    let result = render_template_string(template, &colors, &HashMap::new()).unwrap();

    assert_eq!(result, "0xFF,0x57,0x33");
}

#[test]
fn test_strip_hash_filter() {
    let mut colors = HashMap::new();
    colors.insert("blue".to_string(), "#1e90ff".to_string());

    let template = "{{ colors.blue | strip_hash }}";
    let result = render_template_string(template, &colors, &HashMap::new()).unwrap();

    assert_eq!(result, "1e90ff");
}

#[test]
fn test_hex_to_rgb_filter_lowercase() {
    let mut colors = HashMap::new();
    colors.insert("color".to_string(), "#abcdef".to_string());

    let template = "{{ colors.color | hex_to_rgb }}";
    let result = render_template_string(template, &colors, &HashMap::new()).unwrap();

    assert_eq!(result, "0xab,0xcd,0xef");
}

/// The vogix16 theme.json for base00..base0F = #101010..#1f1f1f (theme
/// goldtest, night, dark): the Nix generator's output for that fixture.
/// nix/modules/contract-tests.nix pins the Nix side to the identical string
/// (without the trailing newline the file layer adds on both sides).
const THEME_JSON_GOLDEN: &str = concat!(
    r##"{"backgrounds":[],"levels":{"active":["#101010","#111111","#121212","#141414","#151515","#161616","#171717","#181818","#1a1a1a","#1b1b1b","#1c1c1c","#222222","#282828","#2f2f2f","#353535","#3c3c3c","#434343","#4a4a4a","#515151","#585858","#5f5f5f"],"background":["#020202","#030303","#040404","#050505","#060606","#070707","#090909","#0a0a0a","#0c0c0c","#0e0e0e","#101010","#101010","#111111","#111111","#111111","#111111","#121212","#121212","#121212","#131313","#131313"],"danger":["#101010","#111111","#121212","#131313","#141414","#151515","#171717","#181818","#191919","#1a1a1a","#1b1b1b","#212121","#272727","#2e2e2e","#343434","#3b3b3b","#424242","#494949","#505050","#575757","#5e5e5e"],"foreground":["#101010","#101010","#111111","#111111","#121212","#121212","#131313","#131313","#141414","#141414","#151515","#151515","#151515","#161616","#161616","#161616","#161616","#161616","#171717","#171717","#171717"],"highlight":["#101010","#111111","#131313","#141414","#151515","#171717","#181818","#1a1a1a","#1b1b1b","#1d1d1d","#1e1e1e","#242424","#2a2a2a","#313131","#373737","#3e3e3e","#444444","#4b4b4b","#525252","#595959","#606060"],"link":["#101010","#111111","#131313","#141414","#151515","#161616","#181818","#191919","#1a1a1a","#1c1c1c","#1d1d1d","#232323","#292929","#2f2f2f","#363636","#3d3d3d","#434343","#4a4a4a","#515151","#585858","#5f5f5f"],"steps":10,"success":["#101010","#111111","#121212","#121212","#131313","#141414","#151515","#161616","#161616","#171717","#181818","#1e1e1e","#242424","#2b2b2b","#313131","#383838","#3f3f3f","#464646","#4d4d4d","#545454","#5b5b5b"],"warning":["#101010","#111111","#121212","#131313","#141414","#141414","#151515","#161616","#171717","#181818","#191919","#1f1f1f","#252525","#2c2c2c","#323232","#393939","#404040","#474747","#4e4e4e","#555555","#5c5c5c"]},"palette":{"base00":"#101010","base01":"#111111","base02":"#121212","base03":"#131313","base04":"#141414","base05":"#151515","base06":"#161616","base07":"#171717","base08":"#181818","base09":"#191919","base0A":"#1a1a1a","base0B":"#1b1b1b","base0C":"#1c1c1c","base0D":"#1d1d1d","base0E":"#1e1e1e","base0F":"#1f1f1f"},"polarity":"dark","schema":1,"scheme":"vogix16","semantic":{"active":"#1c1c1c","background":"#101010","background_border":"#111111","background_selection":"#121212","background_surface":"#111111","danger":"#1b1b1b","foreground_border":"#141414","foreground_bright":"#171717","foreground_comment":"#131313","foreground_heading":"#161616","foreground_minus_3":"#131313","foreground_minus_5":"#121212","foreground_text":"#151515","highlight":"#1e1e1e","link":"#1d1d1d","notice":"#1a1a1a","selection":"#1c1c1c","special":"#1f1f1f","success":"#181818","warning":"#191919","warning_minus_4":"#151515"},"theme":"goldtest","variant":"night"}"##,
    "\n"
);

const THEME_JSON_TEMPLATE: &str = include_str!("../../templates/vogix16/theme.json.vogix");

fn golden_meta() -> HashMap<String, String> {
    HashMap::from([
        ("theme".to_string(), "goldtest".to_string()),
        ("variant".to_string(), "night".to_string()),
        ("scheme".to_string(), "vogix16".to_string()),
        ("polarity".to_string(), "dark".to_string()),
    ])
}

/// The theme.json contract template must render BYTE-IDENTICAL to the Nix
/// generator's `builtins.toJSON` output — the desktop shell reads whichever
/// render layer produced the file (Nix-built theme package or the on-demand
/// cache), so the two may never drift.
#[test]
fn theme_json_template_matches_nix_generator_bytes() {
    // base00..base0F = #101010..#1f1f1f, keyed by the SNAKE semantic names
    // the runtime colors map carries for vogix16.
    let semantic_by_slot = [
        "background",
        "background_surface",
        "background_selection",
        "foreground_comment",
        "foreground_border",
        "foreground_text",
        "foreground_heading",
        "foreground_bright",
        "success",
        "warning",
        "notice",
        "danger",
        "active",
        "link",
        "highlight",
        "special",
    ];
    let colors: HashMap<String, String> = semantic_by_slot
        .iter()
        .enumerate()
        .map(|(i, key)| {
            let b = format!("{:02x}", 0x10 + i);
            (key.to_string(), format!("#{b}{b}{b}"))
        })
        .collect();
    // The runtime map carries vogix's derived keys too, as load_theme_colors
    // adds them: plain active for selection without design-system levels (SEL1),
    // and the Gate's levels (PE2k).
    let mut colors = colors;
    crate::theme::loader::add_derived_keys(&mut colors, crate::scheme::Scheme::Vogix16);
    let rendered = render_template_string(THEME_JSON_TEMPLATE, &colors, &golden_meta()).unwrap();
    assert_eq!(rendered, THEME_JSON_GOLDEN);
}

/// The build step (`vogix theme levels`) completes what Nix evaluation now
/// emits, the golden without its levels and derived levels, into the golden
/// itself: the shipped theme.json is the one the contract pins (MT1b3).
#[test]
fn the_levels_build_step_completes_the_nix_golden() {
    use crate::theme::loader::{DERIVED_SEMANTIC_KEYS, LevelsPalette, theme_json_with_levels};
    use serde_json::{Map, Value};
    let mut evaluated: Map<String, Value> = serde_json::from_str(THEME_JSON_GOLDEN).unwrap();
    evaluated.remove("levels");
    let mut semantic = evaluated["semantic"].as_object().unwrap().clone();
    let colors: HashMap<String, String> = semantic
        .iter()
        .map(|(key, hex)| (key.clone(), hex.as_str().unwrap().to_owned()))
        .collect();
    for key in &DERIVED_SEMANTIC_KEYS[1..] {
        semantic.remove(*key);
    }
    evaluated.insert("semantic".to_owned(), Value::Object(semantic));
    let completed = theme_json_with_levels(
        &serde_json::to_string(&evaluated).unwrap(),
        &colors,
        LevelsPalette::Imported,
    )
    .unwrap();
    assert_eq!(completed, THEME_JSON_GOLDEN.trim_end());
}

/// The cache layer from a vogix16 theme FILE, as it renders a real theme:
/// the runtime loader derives the semantic keys and their slots from
/// praxis's Vogix16Semantic, and the result is the golden line the Nix
/// tables (nix/modules/lib/vogix16.nix) render in contract-tests.nix. So
/// praxis and the Nix tables agree on every key and every slot, and the
/// golden line carries exactly praxis's keys.
#[test]
fn praxis_semantics_render_the_nix_golden_line() {
    use pr4xis::category::FinitelyGenerated;
    use pr4xis_domains::applied::hmi::theming::schemes::Vogix16Semantic;

    let mut file = NamedTempFile::new().unwrap();
    writeln!(file, "polarity = \"dark\"\n[colors]").unwrap();
    for i in 0..16 {
        let b = format!("{:02x}", 0x10 + i);
        writeln!(file, "base{i:02X} = \"#{b}{b}{b}\"").unwrap();
    }
    let colors =
        crate::theme::load_theme_colors(file.path(), crate::scheme::Scheme::Vogix16).unwrap();
    let rendered = render_template_string(THEME_JSON_TEMPLATE, &colors, &golden_meta()).unwrap();
    assert_eq!(rendered, THEME_JSON_GOLDEN);

    let golden: serde_json::Value = serde_json::from_str(THEME_JSON_GOLDEN).unwrap();
    let golden_keys: std::collections::BTreeSet<&str> = golden["semantic"]
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    let praxis_keys: std::collections::BTreeSet<&str> = Vogix16Semantic::variants()
        .iter()
        .map(|s| s.key())
        .chain(crate::theme::loader::DERIVED_SEMANTIC_KEYS)
        .collect();
    assert_eq!(golden_keys, praxis_keys);
}
