//! The four views of a vogix app (FV2; the architect's fvw1 note, §2): one
//! closed type, defined here once, mirrored by desktop/AppKind/Place.js and
//! pinned to it by the shared golden desktop/AppKind/fixtures/placements.json.
//! The user picks the view (`vogix desktop place`); the app never places
//! itself. No sizes: the shell decides every rect.

/// A view's wire name, as `placement` in a place file.
#[derive(Clone, Copy, Debug, PartialEq, Eq, clap::ValueEnum)]
pub enum View {
    /// The app's own toplevel, tiled by the compositor: no edge.
    Window,
    /// Docked in the sidebar beside the rail.
    DockedSide,
    /// Docked in the bar's slot for an edge.
    DockedBar,
    /// Opened over its bar form, anchored on the bar's edge.
    Popup,
}

/// A screen edge a view may take.
#[derive(Clone, Copy, Debug, PartialEq, Eq, clap::ValueEnum)]
pub enum Edge {
    Bottom,
    Left,
    Right,
}

impl View {
    /// The edges this view may take, the one table (the golden pins it).
    pub fn edges(self) -> &'static [Edge] {
        match self {
            Self::Window => &[],
            Self::DockedSide => &[Edge::Left, Edge::Right],
            Self::DockedBar | Self::Popup => &[Edge::Bottom, Edge::Left, Edge::Right],
        }
    }

    /// Its name on the wire.
    pub fn wire_name(self) -> &'static str {
        match self {
            Self::Window => "window",
            Self::DockedSide => "docked-side",
            Self::DockedBar => "docked-bar",
            Self::Popup => "popup",
        }
    }
}

impl Edge {
    /// Its name on the wire.
    pub fn wire_name(self) -> &'static str {
        match self {
            Self::Bottom => "bottom",
            Self::Left => "left",
            Self::Right => "right",
        }
    }
}

/// A view with the edge it takes: only the pairs [`View::edges`] allows exist.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Placement {
    view: View,
    edge: Option<Edge>,
}

impl Placement {
    /// The placement the user asked for, or why it is not one: a window takes
    /// no edge, and every other view takes one of its own.
    pub fn new(view: View, edge: Option<Edge>) -> Result<Self, String> {
        let allowed = view.edges();
        match edge {
            None if allowed.is_empty() => Ok(Self { view, edge }),
            None => Err(format!("{} needs an edge", view.wire_name())),
            Some(edge) if allowed.contains(&edge) => Ok(Self {
                view,
                edge: Some(edge),
            }),
            Some(edge) => Err(format!(
                "{} cannot take the {} edge",
                view.wire_name(),
                edge.wire_name()
            )),
        }
    }

    pub fn view(self) -> View {
        self.view
    }

    pub fn edge(self) -> Option<Edge> {
        self.edge
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use clap::ValueEnum;

    /// The Rust table and Place.js's are one contract: the shared golden.
    #[test]
    fn the_views_match_the_contract_golden() {
        let golden: serde_json::Value = serde_json::from_str(include_str!(
            "../../desktop/AppKind/fixtures/placements.json"
        ))
        .unwrap();
        let golden = golden["placements"].as_object().unwrap();
        assert_eq!(golden.len(), View::value_variants().len());
        for view in View::value_variants() {
            let edges: Vec<&str> = view.edges().iter().map(|e| e.wire_name()).collect();
            let want: Vec<&str> = golden[view.wire_name()]
                .as_array()
                .unwrap()
                .iter()
                .map(|e| e.as_str().unwrap())
                .collect();
            assert_eq!(edges, want, "{}", view.wire_name());
        }
    }

    #[test]
    fn only_a_view_s_own_edges_place_it() {
        assert!(Placement::new(View::Window, None).is_ok());
        assert!(Placement::new(View::Window, Some(Edge::Left)).is_err());
        assert!(Placement::new(View::DockedSide, Some(Edge::Left)).is_ok());
        assert!(Placement::new(View::DockedSide, Some(Edge::Bottom)).is_err());
        assert!(Placement::new(View::DockedBar, None).is_err());
        assert!(Placement::new(View::Popup, Some(Edge::Bottom)).is_ok());
    }
}
