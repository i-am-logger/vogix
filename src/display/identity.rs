//! Which monitor is which, and the key a profile is stored under (C9, R3).
//!
//! A monitor is keyed by Hyprland's description (`make model serial`), because
//! a rule selects it by `desc:`, a prefix match (Hyprland output/Monitor.cpp:
//! 1149-1155 at v0.57.2). When that selector would also catch another monitor,
//! or two monitors share a description (twins), the key adds the connector.
//! A profile is keyed by the exact set of keys connected, in any order.

/// Room for a description: the longest make in hwdata 0.412's pnp.ids is 77
/// bytes; an EDID model name and serial are 13 bytes each; two spaces join them.
const IDENTITY_CAPACITY: usize = 128;
/// Room for a connector name such as `HDMI-A-1` or `DP-10`.
const CONNECTOR_CAPACITY: usize = 32;
/// The most monitors a profile holds; a larger set gets Nix only.
pub(crate) const PROFILE_CAPACITY: usize = 8;

/// A bounded inline text, so keys never allocate.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct InlineText<const CAPACITY: usize> {
    length: usize,
    bytes: [u8; CAPACITY],
}

impl<const CAPACITY: usize> InlineText<CAPACITY> {
    fn new(text: &str) -> Option<Self> {
        let source = text.as_bytes();
        let mut bytes = [0; CAPACITY];
        bytes.get_mut(..source.len())?.copy_from_slice(source);
        Some(Self {
            length: source.len(),
            bytes,
        })
    }

    fn as_str(&self) -> &str {
        core::str::from_utf8(&self.bytes[..self.length]).unwrap_or_default()
    }
}

/// A monitor's identity: Hyprland's full description of it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub(crate) struct MonitorIdentity(InlineText<IDENTITY_CAPACITY>);

/// The text was longer than its key can hold.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct TooLong;

impl MonitorIdentity {
    pub(crate) fn new(description: &str) -> Result<Self, TooLong> {
        InlineText::new(description).map(Self).ok_or(TooLong)
    }

    pub(crate) fn as_str(&self) -> &str {
        self.0.as_str()
    }

    /// Whether a `desc:` selector for `self` would also select `other`.
    fn selects(&self, other: &Self) -> bool {
        other.as_str().starts_with(self.as_str())
    }
}

/// The connector a monitor is plugged into, such as `DP-1`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub(crate) struct Connector(InlineText<CONNECTOR_CAPACITY>);

impl Connector {
    pub(crate) fn new(name: &str) -> Result<Self, TooLong> {
        InlineText::new(name).map(Self).ok_or(TooLong)
    }

    pub(crate) fn as_str(&self) -> &str {
        self.0.as_str()
    }
}

/// Whether a key needs the connector to tell its monitor apart.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub(crate) enum ConnectorBinding {
    /// The description alone selects this monitor and no other.
    Unbound,
    /// A twin or a prefix collision: the key, and the rule, use the connector.
    Bound(Connector),
}

/// The key a monitor's override is stored under.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub(crate) struct MonitorKey {
    pub(crate) identity: MonitorIdentity,
    pub(crate) binding: ConnectorBinding,
}

/// A monitor as Hyprland reports it connected.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct ConnectedMonitor {
    pub(crate) identity: MonitorIdentity,
    pub(crate) connector: Connector,
}

/// The key for `monitor`, among the `connected` set and the identities stored
/// profiles know of (C9): bound to its connector when its selector would also
/// select another monitor.
pub(crate) fn key_for(
    monitor: &ConnectedMonitor,
    connected: &[ConnectedMonitor],
    known: &[MonitorIdentity],
) -> MonitorKey {
    let is_this_monitor = |other: &ConnectedMonitor| other.connector == monitor.connector;
    let catches_another = connected
        .iter()
        .filter(|other| !is_this_monitor(other))
        .map(|other| &other.identity)
        .chain(known.iter().filter(|other| **other != monitor.identity))
        .any(|other| monitor.identity.selects(other));
    MonitorKey {
        identity: monitor.identity,
        binding: if catches_another {
            ConnectorBinding::Bound(monitor.connector)
        } else {
            ConnectorBinding::Unbound
        },
    }
}

/// The key of a profile: the exact set of monitor keys connected, in any order.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub(crate) struct ProfileKey {
    count: usize,
    keys: [Option<MonitorKey>; PROFILE_CAPACITY],
}

/// More monitors are connected than a profile holds.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct TooManyMonitors;

impl ProfileKey {
    /// The monitor keys in the set, sorted.
    pub(crate) fn keys(&self) -> impl Iterator<Item = MonitorKey> + '_ {
        self.keys[..].iter().flatten().copied()
    }

    /// A profile key from stored monitor keys, as display.toml holds them.
    pub(crate) fn from_keys(stored: &[MonitorKey]) -> Result<Self, TooManyMonitors> {
        if stored.len() > PROFILE_CAPACITY {
            return Err(TooManyMonitors);
        }
        let mut keys = [None; PROFILE_CAPACITY];
        for (slot, key) in keys.iter_mut().zip(stored) {
            *slot = Some(*key);
        }
        keys.sort_unstable();
        Ok(Self {
            count: stored.len(),
            keys,
        })
    }

    /// The profile key for the `connected` set.
    pub(crate) fn for_connected(
        connected: &[ConnectedMonitor],
        known: &[MonitorIdentity],
    ) -> Result<Self, TooManyMonitors> {
        if connected.len() > PROFILE_CAPACITY {
            return Err(TooManyMonitors);
        }
        let mut keys = [None; PROFILE_CAPACITY];
        for (slot, monitor) in keys.iter_mut().zip(connected) {
            *slot = Some(key_for(monitor, connected, known));
        }
        // A set, not a list: the order Hyprland reports monitors in is not
        // part of the key. `None` sorts first, so the empty slots stay together.
        keys.sort_unstable();
        Ok(Self {
            count: connected.len(),
            keys,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const DELL_WITH_SERIAL: &str = "Dell Inc. DELL U2720Q 5KC0R83";
    const DELL_WITHOUT_SERIAL: &str = "Dell Inc. DELL U2720Q";
    const LAPTOP_PANEL: &str = "BOE 0x0BCA";
    const DISPLAY_PORT_ONE: &str = "DP-1";
    const DISPLAY_PORT_TWO: &str = "DP-2";
    const LAPTOP_CONNECTOR: &str = "eDP-1";

    fn monitor(description: &str, connector: &str) -> ConnectedMonitor {
        ConnectedMonitor {
            identity: MonitorIdentity::new(description).expect("fits"),
            connector: Connector::new(connector).expect("fits"),
        }
    }

    #[test]
    fn identity_keeps_the_whole_description() {
        let identity = MonitorIdentity::new(DELL_WITH_SERIAL).expect("fits");
        assert_eq!(identity.as_str(), DELL_WITH_SERIAL);
    }

    #[test]
    fn a_description_over_capacity_is_refused() {
        let long = "x".repeat(IDENTITY_CAPACITY + 1);
        assert_eq!(MonitorIdentity::new(&long), Err(TooLong));
    }

    #[test]
    fn twins_are_bound_to_their_connectors() {
        let connected = [
            monitor(DELL_WITHOUT_SERIAL, DISPLAY_PORT_ONE),
            monitor(DELL_WITHOUT_SERIAL, DISPLAY_PORT_TWO),
        ];
        for twin in &connected {
            assert_eq!(
                key_for(twin, &connected, &[]).binding,
                ConnectorBinding::Bound(twin.connector)
            );
        }
    }

    /// A serial-less description is a prefix of the same model with a serial,
    /// so its `desc:` selector would catch both; the one with a serial is safe.
    #[test]
    fn a_prefix_of_another_known_monitor_is_bound() {
        let connected = [monitor(DELL_WITHOUT_SERIAL, DISPLAY_PORT_ONE)];
        let known = [MonitorIdentity::new(DELL_WITH_SERIAL).expect("fits")];
        assert_eq!(
            key_for(&connected[0], &connected, &known).binding,
            ConnectorBinding::Bound(connected[0].connector)
        );
        let with_serial = [monitor(DELL_WITH_SERIAL, DISPLAY_PORT_ONE)];
        let known = [MonitorIdentity::new(DELL_WITHOUT_SERIAL).expect("fits")];
        assert_eq!(
            key_for(&with_serial[0], &with_serial, &known).binding,
            ConnectorBinding::Unbound
        );
    }

    /// Docks swap connectors: a unique monitor keeps its profile on any port,
    /// and the set's order doesn't matter.
    #[test]
    fn a_profile_key_ignores_ports_and_order_for_unique_monitors() {
        let docked = [
            monitor(LAPTOP_PANEL, LAPTOP_CONNECTOR),
            monitor(DELL_WITH_SERIAL, DISPLAY_PORT_ONE),
        ];
        let swapped = [
            monitor(DELL_WITH_SERIAL, DISPLAY_PORT_TWO),
            monitor(LAPTOP_PANEL, LAPTOP_CONNECTOR),
        ];
        assert_eq!(
            ProfileKey::for_connected(&docked, &[]),
            ProfileKey::for_connected(&swapped, &[])
        );
    }

    #[test]
    fn a_subset_is_another_profile() {
        let docked = [
            monitor(LAPTOP_PANEL, LAPTOP_CONNECTOR),
            monitor(DELL_WITH_SERIAL, DISPLAY_PORT_ONE),
        ];
        assert_ne!(
            ProfileKey::for_connected(&docked, &[]),
            ProfileKey::for_connected(&docked[..1], &[])
        );
    }
}
