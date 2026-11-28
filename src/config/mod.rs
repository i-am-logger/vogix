//! Configuration module - config manifest loading and path resolution.
//!
//! This module provides:
//! - `Config` struct for loading the vogix config manifest from
//!   `~/.local/state/vogix/config.toml`
//! - `AppMetadata` for application-specific settings
//! - `TemplatesConfig` and `ThemeSourcesConfig` for template-based rendering
//!
//! Path architecture:
//! - `~/.local/state/vogix/config.toml` - Config manifest (home-manager-generated)
//! - `~/.local/share/vogix/themes/` - Theme packages (home-manager, read-only)
//! - `~/.local/state/vogix/` - Per-user state (CLI managed, mutable)
//! - `~/.cache/vogix/` - Per-user cache (rendered templates)

#[cfg(test)]
mod tests;
mod types;

use crate::errors::{Result, VogixError};
use crate::scheme::Scheme;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::PathBuf;

// Re-export types
pub use types::{
    AppMetadata, ApplyHook, ReloadMethod, ShaderConfig, TemplatesConfig, ThemeSourcesConfig,
};

/// Main configuration loaded from runtime manifest
#[derive(Debug, Serialize, Deserialize, Clone)]
pub struct Config {
    /// `[default].theme`: the theme a user without state starts from.
    pub default_theme: String,
    /// `[default].variant`, resolved to a variant name.
    pub default_variant: String,
    /// The default theme's scheme, from its `[themes."<name>"]` entry.
    pub default_scheme: Scheme,
    pub apps: HashMap<String, AppMetadata>,
    /// User apply hooks from `[hooks]`, by name.
    pub hooks: BTreeMap<String, ApplyHook>,
    pub templates: Option<TemplatesConfig>,
    pub theme_sources: Option<ThemeSourcesConfig>,
    pub shader: Option<ShaderConfig>,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            default_theme: "yoga".to_string(),
            default_variant: "dark".to_string(),
            default_scheme: Scheme::default(),
            apps: HashMap::new(),
            hooks: BTreeMap::new(),
            templates: None,
            theme_sources: None,
            shader: None,
        }
    }
}

impl Config {
    /// Load configuration from the user manifest (~/.local/state/vogix/config.toml)
    pub fn load() -> Result<Self> {
        let manifest_path = Self::manifest_path()?;

        if !manifest_path.exists() {
            // Return default config if manifest doesn't exist
            return Ok(Config::default());
        }

        Self::from_manifest(&fs::read_to_string(&manifest_path)?)
    }

    /// The configuration a manifest's text describes.
    pub fn from_manifest(contents: &str) -> Result<Self> {
        let manifest: toml::Value = toml::from_str(contents).map_err(VogixError::TomlParse)?;

        // Extract config from manifest structure
        let default_theme = manifest
            .get("default")
            .and_then(|d| d.get("theme"))
            .and_then(|t| t.as_str())
            .unwrap_or("yoga")
            .to_string();

        let default_variant = manifest
            .get("default")
            .and_then(|d| d.get("variant"))
            .and_then(|v| v.as_str())
            .unwrap_or("dark")
            .to_string();

        let default_scheme = crate::theme::themes_from_manifest(&manifest)
            .into_iter()
            .find(|theme| theme.name == default_theme)
            .map(|theme| theme.scheme)
            .unwrap_or_else(|| {
                log::warn!(
                    "config.toml: the default theme '{default_theme}' has no [themes] entry; \
                     taking its scheme as {}",
                    Scheme::default()
                );
                Scheme::default()
            });

        // Parse app metadata from [apps] section
        let apps = Self::parse_apps(&manifest)?;

        // Parse user apply hooks from the [hooks] section
        let hooks = Self::parse_hooks(&manifest);

        // Parse templates config
        let templates = Self::parse_templates(&manifest);

        // Parse theme sources config
        let theme_sources = Self::parse_theme_sources(&manifest);

        // Parse shader config
        let shader = Self::parse_shader(&manifest);

        Ok(Config {
            default_theme,
            default_variant,
            default_scheme,
            apps,
            hooks,
            templates,
            theme_sources,
            shader,
        })
    }

    /// Parse the [apps] section from manifest. An entry without a
    /// `config_path` or `reload_method` string is skipped, as before; an
    /// unknown `reload_method` fails the load, naming the app (OSC1a).
    fn parse_apps(manifest: &toml::Value) -> Result<HashMap<String, AppMetadata>> {
        let Some(apps_table) = manifest.get("apps").and_then(|a| a.as_table()) else {
            return Ok(HashMap::new());
        };
        apps_table
            .iter()
            .filter_map(|(app_name, app_data)| {
                let config_path = app_data.get("config_path")?.as_str()?.to_string();
                let method = app_data.get("reload_method")?.as_str()?;
                Some((app_name, app_data, config_path, method))
            })
            .map(|(app_name, app_data, config_path, method)| {
                let reload_method = method
                    .parse::<ReloadMethod>()
                    .map_err(|e| VogixError::Config(format!("[apps.{app_name}] {e}")))?;
                let reload_signal = app_data
                    .get("reload_signal")
                    .and_then(|v| v.as_str())
                    .map(String::from);
                let process_name = app_data
                    .get("process_name")
                    .and_then(|v| v.as_str())
                    .map(String::from);
                let reload_command = app_data
                    .get("reload_command")
                    .and_then(|v| v.as_str())
                    .map(String::from);
                let theme_file_path = app_data
                    .get("theme_file_path")
                    .and_then(|v| v.as_str())
                    .map(String::from);

                Ok((
                    app_name.clone(),
                    AppMetadata {
                        config_path,
                        reload_method,
                        reload_signal,
                        process_name,
                        reload_command,
                        theme_file_path,
                    },
                ))
            })
            .collect()
    }

    /// Parse the [hooks] section from manifest: `[hooks."<name>"]` tables
    /// with a string `command`. An entry without one is skipped with a
    /// warning naming it.
    fn parse_hooks(manifest: &toml::Value) -> BTreeMap<String, ApplyHook> {
        let Some(table) = manifest.get("hooks").and_then(|h| h.as_table()) else {
            return BTreeMap::new();
        };
        table
            .iter()
            .filter_map(
                |(name, entry)| match entry.get("command").and_then(|c| c.as_str()) {
                    Some(command) => Some((
                        name.clone(),
                        ApplyHook {
                            command: command.to_string(),
                        },
                    )),
                    None => {
                        log::warn!("config.toml: hooks.{name} has no string `command`; skipped");
                        None
                    }
                },
            )
            .collect()
    }

    /// Parse the [templates] section from manifest
    fn parse_templates(manifest: &toml::Value) -> Option<TemplatesConfig> {
        manifest
            .get("templates")
            .and_then(|t| t.as_table())
            .and_then(|t| {
                let path = t.get("path")?.as_str()?;
                let hash = t.get("hash")?.as_str()?;
                Some(TemplatesConfig {
                    path: PathBuf::from(path),
                    hash: hash.to_string(),
                })
            })
    }

    /// Parse the [theme_sources] section from manifest
    fn parse_theme_sources(manifest: &toml::Value) -> Option<ThemeSourcesConfig> {
        manifest
            .get("theme_sources")
            .and_then(|t| t.as_table())
            .and_then(|t| {
                let vogix16 = t.get("vogix16")?.as_str()?;
                let base16 = t.get("base16")?.as_str()?;
                let base24 = t.get("base24")?.as_str()?;
                let ansi16 = t.get("ansi16")?.as_str()?;
                Some(ThemeSourcesConfig {
                    vogix16: PathBuf::from(vogix16),
                    base16: PathBuf::from(base16),
                    base24: PathBuf::from(base24),
                    ansi16: PathBuf::from(ansi16),
                })
            })
    }

    /// Parse the [shader] section from manifest
    fn parse_shader(manifest: &toml::Value) -> Option<ShaderConfig> {
        let table = manifest.get("shader")?.as_table()?;
        let enabled = table
            .get("enabled")
            .and_then(|v| v.as_bool())
            .unwrap_or(false);
        let intensity = table
            .get("intensity")
            .and_then(|v| v.as_float())
            .unwrap_or(0.5) as f32;
        let brightness = table
            .get("brightness")
            .and_then(|v| v.as_float())
            .unwrap_or(1.0) as f32;
        let saturation = table
            .get("saturation")
            .and_then(|v| v.as_float())
            .unwrap_or(1.0) as f32;

        Some(ShaderConfig {
            enabled,
            intensity,
            brightness,
            saturation,
        })
    }

    /// Get the config path (~/.local/state/vogix/config.toml)
    fn manifest_path() -> Result<PathBuf> {
        Ok(Self::state_dir().join("config.toml"))
    }

    /// Get the vogix state directory (~/.local/state/vogix/)
    ///
    /// This is where home-manager generates the user configuration.
    /// Contains config.toml with theme definitions, sources, and app reload methods.
    pub fn state_dir() -> PathBuf {
        dirs::state_dir()
            .unwrap_or_else(|| {
                dirs::home_dir()
                    .unwrap_or_else(|| PathBuf::from("/tmp"))
                    .join(".local/state")
            })
            .join("vogix")
    }

    /// Get the vogix data directory (~/.local/share/vogix/)
    ///
    /// This is where home-manager stores per-user theme packages.
    /// Contains themes/ with symlinks to /nix/store packages.
    pub fn data_dir() -> PathBuf {
        dirs::data_dir()
            .unwrap_or_else(|| {
                dirs::home_dir()
                    .unwrap_or_else(|| PathBuf::from("/tmp"))
                    .join(".local/share")
            })
            .join("vogix")
    }

    /// Get the themes directory (~/.local/share/vogix/themes/)
    ///
    /// Theme packages are stored here by home-manager.
    /// Each theme-variant is a symlink to a /nix/store package.
    pub fn themes_dir() -> PathBuf {
        Self::data_dir().join("themes")
    }
}
