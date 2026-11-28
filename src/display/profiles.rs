//! Confirmed overrides, stored per profile, and what a profile switch sends (C3).
//!
//! Hyprland has no way to remove a rule; vogix's rules live until a config
//! reload (Hyprland config/lua/ConfigManager.cpp:677 at v0.57.2). So on a switch
//! vogix re-sends the baseline for every monitor the old profile overrode,
//! connected or not: a monitor that comes back later must not still carry the
//! old profile's override. Then it applies the new profile's overrides.

use super::identity::{MonitorIdentity, MonitorKey, PROFILE_CAPACITY, ProfileKey};
use super::rule::Override;

/// How many profiles vogix keeps; a new one past this is refused.
const STORE_CAPACITY: usize = 16;

/// One profile's confirmed overrides.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct StoredProfile {
    key: ProfileKey,
    overrides: [Option<(MonitorKey, Override)>; PROFILE_CAPACITY],
}

/// The store is full: no room for another profile, or another monitor in one.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct StoreFull;

/// Every profile's confirmed overrides.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub(crate) struct ProfileStore {
    profiles: [Option<StoredProfile>; STORE_CAPACITY],
}

/// The rules a switch sends, in order: each key with the override to merge
/// over its baseline (`Override::default()` sends the baseline itself).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct SwitchPlan {
    count: usize,
    rules: [Option<(MonitorKey, Override)>; 2 * PROFILE_CAPACITY],
}

impl SwitchPlan {
    pub(crate) fn rules(&self) -> impl Iterator<Item = (MonitorKey, Override)> + '_ {
        self.rules[..self.count].iter().flatten().copied()
    }
}

impl StoredProfile {
    fn new(key: ProfileKey) -> Self {
        Self {
            key,
            overrides: [None; PROFILE_CAPACITY],
        }
    }

    fn overrides(&self) -> impl Iterator<Item = (MonitorKey, Override)> + '_ {
        self.overrides.iter().flatten().copied()
    }

    fn slot_of(&mut self, monitor: &MonitorKey) -> Option<&mut Option<(MonitorKey, Override)>> {
        self.overrides
            .iter_mut()
            .find(|slot| slot.is_some_and(|(stored, _)| stored == *monitor))
    }
}

impl SwitchPlan {
    fn push(&mut self, rule: (MonitorKey, Override)) {
        self.rules[self.count] = Some(rule);
        self.count += 1;
    }
}

impl ProfileStore {
    /// Every monitor identity a stored profile names. A `desc:` selector
    /// must not catch one of them, connected or not (C9).
    pub(crate) fn known_identities(&self) -> impl Iterator<Item = MonitorIdentity> + '_ {
        self.profiles
            .iter()
            .flatten()
            .flat_map(|stored| stored.key.keys())
            .map(|key| key.identity)
    }

    /// Every stored profile and its confirmed overrides, for saving.
    pub(crate) fn profiles(
        &self,
    ) -> impl Iterator<
        Item = (
            ProfileKey,
            impl Iterator<Item = (MonitorKey, Override)> + '_,
        ),
    > + '_ {
        self.profiles
            .iter()
            .flatten()
            .map(|stored| (stored.key, stored.overrides()))
    }

    fn profile(&self, key: &ProfileKey) -> Option<&StoredProfile> {
        self.profiles
            .iter()
            .flatten()
            .find(|stored| stored.key == *key)
    }

    fn profile_mut(&mut self, key: &ProfileKey) -> Option<&mut StoredProfile> {
        self.profiles
            .iter_mut()
            .flatten()
            .find(|stored| stored.key == *key)
    }

    /// `monitor`'s confirmed override in `profile`; none means the baseline.
    pub(crate) fn confirmed(&self, profile: &ProfileKey, monitor: &MonitorKey) -> Override {
        self.profile(profile)
            .and_then(|stored| stored.overrides().find(|(key, _)| key == monitor))
            .map_or_else(Override::default, |(_, changes)| changes)
    }

    /// Stores `changes` as `monitor`'s confirmed override in `profile`.
    pub(crate) fn persist(
        &mut self,
        profile: &ProfileKey,
        monitor: MonitorKey,
        changes: Override,
    ) -> Result<(), StoreFull> {
        if self.profile(profile).is_none() {
            let free = self
                .profiles
                .iter_mut()
                .find(|slot| slot.is_none())
                .ok_or(StoreFull)?;
            *free = Some(StoredProfile::new(*profile));
        }
        let stored = self.profile_mut(profile).ok_or(StoreFull)?;
        if let Some(slot) = stored.slot_of(&monitor) {
            *slot = Some((monitor, changes));
            return Ok(());
        }
        let free = stored
            .overrides
            .iter_mut()
            .find(|slot| slot.is_none())
            .ok_or(StoreFull)?;
        *free = Some((monitor, changes));
        Ok(())
    }

    /// `reset`: drops `monitor`'s override in `profile`, or the whole profile.
    pub(crate) fn reset(&mut self, profile: &ProfileKey, monitor: Option<&MonitorKey>) {
        match monitor {
            Some(monitor) => {
                if let Some(slot) = self
                    .profile_mut(profile)
                    .and_then(|stored| stored.slot_of(monitor))
                {
                    *slot = None;
                }
            }
            None => {
                for slot in &mut self.profiles {
                    if slot.is_some_and(|stored| stored.key == *profile) {
                        *slot = None;
                    }
                }
            }
        }
    }

    /// The rules to send when the connected set goes from `from` to `to`:
    /// the baseline for each monitor `from` overrode that `to` doesn't, then
    /// `to`'s overrides.
    pub(crate) fn switch(&self, from: Option<&ProfileKey>, to: &ProfileKey) -> SwitchPlan {
        let mut plan = SwitchPlan {
            count: 0,
            rules: [None; 2 * PROFILE_CAPACITY],
        };
        let incoming = self.profile(to);
        let overridden_in_new = |monitor: &MonitorKey| {
            incoming.is_some_and(|stored| stored.overrides().any(|(key, _)| key == *monitor))
        };
        if let Some(outgoing) = from.and_then(|key| self.profile(key)) {
            for (monitor, _) in outgoing.overrides() {
                if !overridden_in_new(&monitor) {
                    plan.push((monitor, Override::default()));
                }
            }
        }
        for rule in incoming.into_iter().flat_map(StoredProfile::overrides) {
            plan.push(rule);
        }
        plan
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::display::identity::{ConnectedMonitor, Connector, MonitorIdentity};
    use crate::display::rule::{LogicalX, LogicalY, Placement, ScaleChoice};
    use crate::display::scale::Scale;

    const LAPTOP: &str = "BOE 0x0BCA";
    const DELL: &str = "Dell Inc. DELL U2720Q 5KC0R83";
    const LAPTOP_CONNECTOR: &str = "eDP-1";
    const DOCK_CONNECTOR: &str = "DP-1";

    fn connected(description: &str, connector: &str) -> ConnectedMonitor {
        ConnectedMonitor {
            identity: MonitorIdentity::new(description).expect("fits"),
            connector: Connector::new(connector).expect("fits"),
        }
    }

    fn docked() -> [ConnectedMonitor; 2] {
        [
            connected(LAPTOP, LAPTOP_CONNECTOR),
            connected(DELL, DOCK_CONNECTOR),
        ]
    }

    fn profile(monitors: &[ConnectedMonitor]) -> ProfileKey {
        ProfileKey::for_connected(monitors, &[]).expect("fits")
    }

    fn key(monitor: &ConnectedMonitor) -> MonitorKey {
        crate::display::identity::key_for(monitor, &[*monitor], &[])
    }

    fn scaled() -> Override {
        Override {
            scale: Some(ScaleChoice::Fixed(Scale::ONE)),
            ..Override::default()
        }
    }

    fn moved() -> Override {
        Override {
            placement: Some(Placement::At {
                x: LogicalX::new(0),
                y: LogicalY::new(0),
            }),
            ..Override::default()
        }
    }

    #[test]
    fn a_persisted_override_is_confirmed_and_reset_drops_it() {
        let [laptop, _] = docked();
        let at_desk = profile(&docked());
        let mut store = ProfileStore::default();
        store
            .persist(&at_desk, key(&laptop), moved())
            .expect("room");
        assert_eq!(store.confirmed(&at_desk, &key(&laptop)), moved());
        store.reset(&at_desk, Some(&key(&laptop)));
        assert_eq!(
            store.confirmed(&at_desk, &key(&laptop)),
            Override::default()
        );
    }

    /// C3: undocking re-sends the baseline for every monitor the desk profile
    /// overrode, the unplugged Dell too, so it comes back clean.
    #[test]
    fn a_switch_neutralises_every_override_of_the_old_profile() {
        let [laptop, dell] = docked();
        let at_desk = profile(&docked());
        let alone = profile(&[laptop]);
        let mut store = ProfileStore::default();
        store
            .persist(&at_desk, key(&laptop), moved())
            .expect("room");
        store.persist(&at_desk, key(&dell), scaled()).expect("room");
        let plan: Vec<_> = store.switch(Some(&at_desk), &alone).rules().collect();
        assert_eq!(plan.len(), 2, "{plan:?}");
        assert!(
            plan.contains(&(key(&laptop), Override::default())),
            "{plan:?}"
        );
        assert!(
            plan.contains(&(key(&dell), Override::default())),
            "{plan:?}"
        );
    }

    /// The new profile's override is sent, and the baseline for the same
    /// monitor is not sent after it.
    #[test]
    fn the_new_profiles_override_wins_over_neutralising() {
        let [laptop, _] = docked();
        let at_desk = profile(&docked());
        let alone = profile(&[laptop]);
        let mut store = ProfileStore::default();
        store
            .persist(&at_desk, key(&laptop), scaled())
            .expect("room");
        store.persist(&alone, key(&laptop), moved()).expect("room");
        let plan: Vec<_> = store.switch(Some(&at_desk), &alone).rules().collect();
        assert_eq!(plan, vec![(key(&laptop), moved())]);
    }

    #[test]
    fn a_full_store_refuses_another_profile() {
        let mut store = ProfileStore::default();
        let description = |index: usize| format!("Acme Panel {index}");
        for index in 0..STORE_CAPACITY {
            let monitor = connected(&description(index), DOCK_CONNECTOR);
            store
                .persist(&profile(&[monitor]), key(&monitor), moved())
                .expect("room");
        }
        let one_more = connected(&description(STORE_CAPACITY), DOCK_CONNECTOR);
        assert_eq!(
            store.persist(&profile(&[one_more]), key(&one_more), moved()),
            Err(StoreFull)
        );
    }
}
