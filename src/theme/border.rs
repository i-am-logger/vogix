//! The window border's two colours from the current theme's roles (HB1, spec 17:
//! focus is drawn by Hyprland's border, coloured by vogix). The daemon's apply
//! path and the input engine both paint the border through this one rule, so a
//! theme apply and a mode change can never disagree.

use std::collections::HashMap;

/// The role an inactive window's border takes, named once by the input schema
/// (`inactiveBorder`, written from the look): classic's foreground_border, or
/// liquid's background_border, the design system's background +3 (LFX21,
/// designer-myoslabs). A schema without one is classic.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BorderRole {
    /// The slot named for borders.
    #[default]
    ForegroundBorder,
    /// background +3: present, quiet.
    BackgroundBorder,
}

impl BorderRole {
    /// The semantic key this role reads from the theme.
    pub(crate) fn key(self) -> &'static str {
        match self {
            Self::ForegroundBorder => "foreground_border",
            Self::BackgroundBorder => "background_border",
        }
    }
}

/// The two border colours, each the theme's `#rrggbb` (or `rrggbb`) for a role.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct BorderColours<'theme> {
    pub(crate) active: &'theme str,
    pub(crate) inactive: &'theme str,
}

/// The borders for a mode whose role is `mode_role`: active is that role's
/// colour, inactive is the `inactive` role.s. A theme without either gives none,
/// and nothing is written: there is no silent fallback colour.
pub(crate) fn border_colours<'theme>(
    colors: &'theme HashMap<String, String>,
    mode_role: &str,
    inactive: BorderRole,
) -> Option<BorderColours<'theme>> {
    Some(BorderColours {
        active: colors.get(mode_role)?.as_str(),
        inactive: colors.get(inactive.key())?.as_str(),
    })
}

/// Hyprland's `rgb(rrggbb)` for a theme colour.
pub(crate) fn hypr_rgb(hex: &str) -> String {
    format!("rgb({})", hex.trim_start_matches('#'))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn theme(active: &str, border: &str) -> HashMap<String, String> {
        HashMap::from([
            ("active".to_owned(), active.to_owned()),
            ("foreground_border".to_owned(), border.to_owned()),
            ("background_selection".to_owned(), "#000000".to_owned()),
        ])
    }

    #[test]
    fn the_borders_follow_each_theme_applied() {
        let first = theme("#89b4fa", "#585b70");
        let second = theme("#f38ba8", "#6c7086");
        assert_eq!(
            border_colours(&first, "active", BorderRole::default()),
            Some(BorderColours {
                active: "#89b4fa",
                inactive: "#585b70"
            })
        );
        assert_eq!(
            border_colours(&second, "active", BorderRole::default()),
            Some(BorderColours {
                active: "#f38ba8",
                inactive: "#6c7086"
            })
        );
    }

    #[test]
    fn a_theme_missing_a_role_paints_nothing() {
        let mut partial = theme("#89b4fa", "#585b70");
        partial.remove(BorderRole::ForegroundBorder.key());
        assert_eq!(
            border_colours(&partial, "active", BorderRole::default()),
            None
        );
        assert_eq!(
            border_colours(&theme("#89b4fa", "#585b70"), "link", BorderRole::default()),
            None
        );
    }

    /// LFX21: under liquid the inactive border is background +3, its own key;
    /// the active border still follows the mode.
    #[test]
    fn the_inactive_border_takes_the_schema_role() {
        let mut colors = theme("#89b4fa", "#585b70");
        colors.insert("background_border".to_owned(), "#2a2b3c".to_owned());
        assert_eq!(
            border_colours(&colors, "active", BorderRole::BackgroundBorder),
            Some(BorderColours {
                active: "#89b4fa",
                inactive: "#2a2b3c"
            })
        );
        assert_eq!(
            border_colours(&colors, "active", BorderRole::ForegroundBorder),
            Some(BorderColours {
                active: "#89b4fa",
                inactive: "#585b70"
            })
        );
    }

    #[test]
    fn hyprland_takes_rgb_without_the_hash() {
        assert_eq!(hypr_rgb("#89b4fa"), "rgb(89b4fa)");
        assert_eq!(hypr_rgb("89b4fa"), "rgb(89b4fa)");
    }
}
