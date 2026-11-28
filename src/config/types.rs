//! Configuration types for application metadata and template settings.

use serde::{Deserialize, Serialize};
use std::path::PathBuf;

/// How vogix tells a running app that its theme changed (config.toml's
/// `reload_method`). Parsed when config.toml loads, so an unknown method
/// fails there, naming the app, not at the first theme switch (OSC1a).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum ReloadMethod {
    /// Send `reload_signal` to every `process_name`.
    Signal,
    /// Run `reload_command` through `sh -c`.
    Command,
    /// Touch the config file, for apps that watch it.
    Touch,
    /// Nothing to do: the app reads the theme when it starts.
    None,
    /// Push the palette to this user's open terminals (src/terminal_palette).
    TerminalPalette,
}

impl ReloadMethod {
    /// Every method, in the order nix/modules/lib/reload-methods.nix lists them.
    pub const ALL: [Self; 5] = [
        Self::Signal,
        Self::Command,
        Self::Touch,
        Self::None,
        Self::TerminalPalette,
    ];

    /// The method's name in config.toml (serde's kebab-case).
    pub const fn name(self) -> &'static str {
        match self {
            Self::Signal => "signal",
            Self::Command => "command",
            Self::Touch => "touch",
            Self::None => "none",
            Self::TerminalPalette => "terminal-palette",
        }
    }
}

impl std::str::FromStr for ReloadMethod {
    type Err = String;
    fn from_str(method: &str) -> Result<Self, String> {
        Self::ALL
            .into_iter()
            .find(|known| known.name() == method)
            .ok_or_else(|| {
                let names: Vec<&str> = Self::ALL.into_iter().map(Self::name).collect();
                format!(
                    "unknown reload_method {method:?}: expected one of {}",
                    names.join(", ")
                )
            })
    }
}

/// Configuration for template-based rendering
#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct TemplatesConfig {
    /// Path to templates directory in /nix/store
    pub path: PathBuf,
    /// Hash of templates for cache invalidation
    pub hash: String,
}

/// Paths to theme source directories for each scheme
#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct ThemeSourcesConfig {
    pub vogix16: PathBuf,
    pub base16: PathBuf,
    pub base24: PathBuf,
    pub ansi16: PathBuf,
}

/// Configuration for the monochromatic screen shader
#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct ShaderConfig {
    /// Whether shader is enabled (set by Nix option)
    #[serde(default)]
    pub enabled: bool,
    /// Blend intensity between original and monochrome [0.0..1.0]
    #[serde(default = "default_intensity")]
    pub intensity: f32,
    /// Output brightness multiplier [0.1..2.0]
    #[serde(default = "default_one")]
    pub brightness: f32,
    /// Color saturation adjustment [0.0..2.0]
    #[serde(default = "default_one")]
    pub saturation: f32,
}

fn default_one() -> f32 {
    1.0
}

fn default_intensity() -> f32 {
    0.5
}

impl Default for ShaderConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            intensity: 0.5,
            brightness: 1.0,
            saturation: 1.0,
        }
    }
}

/// A user apply hook: a shell command the CLI runs on every theme apply,
/// with each `{{slot}}` placeholder (e.g. `{{active}}`, `{{base0C}}`)
/// replaced by that slot's colour as `rrggbb`.
#[derive(Debug, Serialize, Deserialize, Clone, PartialEq, Eq)]
pub struct ApplyHook {
    pub command: String,
}

/// Metadata for an application that can be themed
#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct AppMetadata {
    pub config_path: String,
    pub reload_method: ReloadMethod,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reload_signal: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub process_name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reload_command: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub theme_file_path: Option<String>,
}
