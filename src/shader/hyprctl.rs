//! Hyprland IPC for shader management.
//!
//! Applies and clears the `decoration:screen_shader` option over Hyprland's
//! control socket ([`crate::input::hypr::Hypr`]), which speaks the dialect of
//! whichever config engine the compositor runs — `keyword` under hyprlang,
//! `eval hl.config({…})` under the Lua engine (where `keyword` is rejected).
//! The `[[EMPTY]]` clear sentinel below is hyprlang's; the socket layer maps
//! it to `""` for Lua, which reads back as a cleanly empty option.

use crate::errors::{Result, VogixError};
use crate::input::hypr::Hypr;
use std::path::Path;

/// Check that Hyprland is running.
pub fn check_environment() -> Result<()> {
    check_signature(std::env::var("HYPRLAND_INSTANCE_SIGNATURE").ok().as_deref())
}

/// Hyprland runs when the session names its instance.
fn check_signature(signature: Option<&str>) -> Result<()> {
    signature.map(|_| ()).ok_or(VogixError::HyprlandNotRunning)
}

/// Apply a screen shader from the given file path.
pub fn set_shader(shader_path: &Path) -> Result<()> {
    log::info!("Applying shader: {}", shader_path.display());
    set_screen_shader(&shader_path.to_string_lossy())
}

/// Clear the active screen shader.
pub fn clear_shader() -> Result<()> {
    log::info!("Clearing screen shader");
    set_screen_shader("[[EMPTY]]")
}

fn set_screen_shader(value: &str) -> Result<()> {
    let hypr = Hypr::discover().ok_or(VogixError::HyprlandNotRunning)?;
    hypr.set_keyword("decoration:screen_shader", value)
        .map_err(|e| VogixError::HyprctlFailed {
            code: -1,
            detail: e.to_string(),
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    const INSTANCE: &str = "test_instance";

    #[test]
    fn no_signature_means_hyprland_is_not_running() {
        assert!(matches!(
            check_signature(None),
            Err(VogixError::HyprlandNotRunning)
        ));
    }

    #[test]
    fn a_signature_means_hyprland_runs() {
        assert!(check_signature(Some(INSTANCE)).is_ok());
    }
}
