//! The window border's two colours from the current theme's roles (HB1, spec 17:
//! focus is drawn by Hyprland's border, coloured by vogix). The daemon's apply
//! path and the input engine both paint the border through this one rule, so a
//! theme apply and a mode change can never disagree.

use std::collections::HashMap;

/// The role every inactive window's border takes: the slot named for borders,
/// until design-system levels give `background` +2 (designer-myoslabs,
/// 2026-11-28; spec 17's "present, quiet").
pub(crate) const INACTIVE_ROLE: &str = "foreground_border";

/// The two border colours, each the theme's `#rrggbb` (or `rrggbb`) for a role.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct BorderColours<'theme> {
    pub(crate) active: &'theme str,
    pub(crate) inactive: &'theme str,
}

/// The borders for a mode whose role is `mode_role`: active is that role's
/// colour, inactive is [`INACTIVE_ROLE`]'s. A theme without either gives none,
/// and nothing is written: there is no silent fallback colour.
pub(crate) fn border_colours<'theme>(
    colors: &'theme HashMap<String, String>,
    mode_role: &str,
) -> Option<BorderColours<'theme>> {
    Some(BorderColours {
        active: colors.get(mode_role)?.as_str(),
        inactive: colors.get(INACTIVE_ROLE)?.as_str(),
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
            border_colours(&first, "active"),
            Some(BorderColours {
                active: "#89b4fa",
                inactive: "#585b70"
            })
        );
        assert_eq!(
            border_colours(&second, "active"),
            Some(BorderColours {
                active: "#f38ba8",
                inactive: "#6c7086"
            })
        );
    }

    #[test]
    fn a_theme_missing_a_role_paints_nothing() {
        let mut partial = theme("#89b4fa", "#585b70");
        partial.remove(INACTIVE_ROLE);
        assert_eq!(border_colours(&partial, "active"), None);
        assert_eq!(border_colours(&theme("#89b4fa", "#585b70"), "link"), None);
    }

    #[test]
    fn hyprland_takes_rgb_without_the_hash() {
        assert_eq!(hypr_rgb("#89b4fa"), "rgb(89b4fa)");
        assert_eq!(hypr_rgb("89b4fa"), "rgb(89b4fa)");
    }
}
