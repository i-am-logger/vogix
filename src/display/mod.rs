//! The display runtime (row D1): monitors, modes and scales as domain types,
//! and the pure decisions over them.
//!
//! Sans-IO: the daemon's adapter reads Hyprland and the clock and hands this
//! module events; this module only decides. Design:
//! .build/vogix-myoslabs/display-runtime.md (reviews R1-R5, C1-C10).

pub(crate) mod scale;

pub(crate) mod identity;
pub(crate) mod profiles;
pub(crate) mod report;
pub(crate) mod rule;
pub(crate) mod safe_apply;
pub(crate) mod state_file;
