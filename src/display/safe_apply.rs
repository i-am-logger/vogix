//! Safe-apply: a risky change is held for 15 s and reverts unless confirmed
//! (design "Safe-apply"; R2, C4, C5, C7).
//!
//! Sans-IO: the daemon hands this machine events, the clock among them as a
//! monotonic instant, and carries out the effects it queues. The deadline is
//! held here, in the daemon, so a CLI that exits doesn't stop the revert.

use super::identity::MonitorKey;
use super::rule::{OutputPower, Override};

/// Milliseconds on the daemon's monotonic clock, from any fixed start.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) struct MonotonicInstant(u64);

/// A span of time in milliseconds.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) struct Milliseconds(u64);

impl MonotonicInstant {
    pub(crate) const fn from_milliseconds(milliseconds: u64) -> Self {
        Self(milliseconds)
    }

    const fn after(self, span: Milliseconds) -> Self {
        Self(self.0.saturating_add(span.0))
    }
}

/// How long a risky change waits for `confirm` (KDE's 15 s; research/d1.md §2).
const CONFIRM_WINDOW: Milliseconds = Milliseconds(15_000);
/// When the readback queries `monitors all -j` after an apply, counted from
/// the apply: Hyprland posts no event for a modeset (C5).
const READBACK_DEADLINES: [Milliseconds; 6] = [
    Milliseconds(50),
    Milliseconds(100),
    Milliseconds(250),
    Milliseconds(500),
    Milliseconds(1000),
    Milliseconds(2000),
];

/// Whether any monitor other than the one being changed stays enabled.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum OtherMonitors {
    SomeEnabled,
    NoneEnabled,
}

/// Whether the readback found what was applied.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Readback {
    Matched,
    NotYet,
}

/// What the safe-apply machine is told.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Event {
    /// The user asked for `changes` on `key`, whose confirmed override is `confirmed`.
    Set {
        key: MonitorKey,
        confirmed: Override,
        changes: Override,
        others: OtherMonitors,
        at: MonotonicInstant,
    },
    /// `vogix display confirm`, or Keep in the dialog.
    Confirm,
    /// `vogix display revert`, or Esc in the dialog.
    Revert,
    /// The session locked: Keep can't be reached (C7b).
    Locked,
    /// The connected set changed: a real hotplug, not vogix's own enable or disable (C4).
    Hotplugged,
    /// The readback's query at a deadline came back.
    ReadbackDone { readback: Readback },
    /// The clock reached `at`.
    Tick { at: MonotonicInstant },
    /// The daemon started and found a pending marker: a change it never saw confirmed (C7a).
    StartedWithPending {
        key: MonitorKey,
        confirmed: Override,
    },
}

/// Why a request was refused.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Refusal {
    /// Confirm or revert the pending change first.
    ChangePending,
    /// No monitor would stay on (R2).
    LastEnabledMonitor,
    /// There is nothing to confirm or revert.
    NothingPending,
}

/// What the daemon must do.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Effect {
    /// Write the pending marker, naming the state to revert to (C7a).
    WritePending {
        key: MonitorKey,
        confirmed: Override,
    },
    /// Send `key`'s complete rule: its baseline with `changes` merged over it.
    Apply { key: MonitorKey, changes: Override },
    /// Query `monitors all -j` at `at`, and report `ReadbackDone`.
    ReadbackAt { at: MonotonicInstant },
    /// Store `changes` as `key`'s confirmed override in display.toml.
    Persist { key: MonitorKey, changes: Override },
    /// Remove the pending marker.
    RemovePending,
    /// Tell the asker the request was refused.
    Refuse(Refusal),
}

/// The effects of one event, in order; at most four.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub(crate) struct Effects {
    count: usize,
    items: [Option<Effect>; 4],
}

impl Effects {
    fn push(&mut self, effect: Effect) {
        self.items[self.count] = Some(effect);
        self.count += 1;
    }

    pub(crate) fn as_slice(&self) -> impl Iterator<Item = Effect> + '_ {
        self.items[..self.count].iter().flatten().copied()
    }
}

/// A risky change applied and waiting for `confirm`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Pending {
    key: MonitorKey,
    confirmed: Override,
    applied: Override,
    applied_at: MonotonicInstant,
    deadline: MonotonicInstant,
    /// The next readback deadline's index, or none once the readback is done.
    next_readback: Option<usize>,
}

/// The safe-apply machine. At most one change is pending at a time.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub(crate) struct SafeApply {
    pending: Option<Pending>,
}

impl SafeApply {
    /// Handles one event and returns what the daemon must do.
    pub(crate) fn on(&mut self, event: Event) -> Effects {
        let mut effects = Effects::default();
        match event {
            Event::Set {
                key,
                confirmed,
                changes,
                others,
                at,
            } => self.set(key, confirmed, &changes, others, at, &mut effects),
            Event::Confirm => match self.pending.take() {
                Some(pending) => {
                    effects.push(Effect::Persist {
                        key: pending.key,
                        changes: pending.applied,
                    });
                    effects.push(Effect::RemovePending);
                }
                None => effects.push(Effect::Refuse(Refusal::NothingPending)),
            },
            Event::Revert => {
                if self.pending.is_none() {
                    effects.push(Effect::Refuse(Refusal::NothingPending));
                }
                self.revert(&mut effects);
            }
            Event::Locked | Event::Hotplugged => self.revert(&mut effects),
            Event::ReadbackDone { readback } => self.readback_done(readback, &mut effects),
            Event::Tick { at } => {
                if self.pending.is_some_and(|pending| at >= pending.deadline) {
                    self.revert(&mut effects);
                }
            }
            Event::StartedWithPending { key, confirmed } => {
                effects.push(Effect::Apply {
                    key,
                    changes: confirmed,
                });
                effects.push(Effect::RemovePending);
            }
        }
        effects
    }

    fn set(
        &mut self,
        key: MonitorKey,
        confirmed: Override,
        changes: &Override,
        others: OtherMonitors,
        at: MonotonicInstant,
        effects: &mut Effects,
    ) {
        if self.pending.is_some() {
            return effects.push(Effect::Refuse(Refusal::ChangePending));
        }
        if disables(changes) && others == OtherMonitors::NoneEnabled {
            return effects.push(Effect::Refuse(Refusal::LastEnabledMonitor));
        }
        let applied = confirmed.then(changes);
        if !is_risky(changes) {
            effects.push(Effect::Apply {
                key,
                changes: applied,
            });
            return effects.push(Effect::Persist {
                key,
                changes: applied,
            });
        }
        // The marker goes to disk before the apply, so a crash in between
        // still reverts on the next start (C7a).
        effects.push(Effect::WritePending { key, confirmed });
        effects.push(Effect::Apply {
            key,
            changes: applied,
        });
        effects.push(Effect::ReadbackAt {
            at: at.after(READBACK_DEADLINES[0]),
        });
        self.pending = Some(Pending {
            key,
            confirmed,
            applied,
            applied_at: at,
            deadline: at.after(CONFIRM_WINDOW),
            next_readback: Some(1),
        });
    }

    /// A readback came back: stop on a match; query again at the next
    /// deadline; with none left, Hyprland set something else, so revert (C5).
    fn readback_done(&mut self, readback: Readback, effects: &mut Effects) {
        let Some(pending) = self.pending.as_mut() else {
            return;
        };
        let Some(next) = pending.next_readback else {
            return;
        };
        if readback == Readback::Matched {
            pending.next_readback = None;
            return;
        }
        match READBACK_DEADLINES.get(next) {
            Some(&span) => {
                pending.next_readback = Some(next + 1);
                effects.push(Effect::ReadbackAt {
                    at: pending.applied_at.after(span),
                });
            }
            None => self.revert(effects),
        }
    }

    /// Re-sends the confirmed state, the previous effective rule (C7e), and
    /// drops the marker. Nothing pending, nothing to do.
    fn revert(&mut self, effects: &mut Effects) {
        if let Some(pending) = self.pending.take() {
            effects.push(Effect::Apply {
                key: pending.key,
                changes: pending.confirmed,
            });
            effects.push(Effect::RemovePending);
        }
    }
}

/// Whether a change alters mode, scale or power, and so needs confirming.
fn is_risky(changes: &Override) -> bool {
    changes.mode.is_some() || changes.scale.is_some() || changes.power.is_some()
}

/// Whether a change would switch its monitor off.
fn disables(changes: &Override) -> bool {
    changes.power == Some(OutputPower::Disabled)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::display::identity::{ConnectorBinding, MonitorIdentity};
    use crate::display::rule::{LogicalX, LogicalY, ModeChoice, Placement};

    const DESCRIPTION: &str = "LG Electronics LG ULTRAGEAR 210NTAB4F123";
    const START: MonotonicInstant = MonotonicInstant::from_milliseconds(1_000);
    const JUST_BEFORE_DEADLINE: MonotonicInstant =
        MonotonicInstant::from_milliseconds(1_000 + 15_000 - 1);
    const AT_DEADLINE: MonotonicInstant = MonotonicInstant::from_milliseconds(1_000 + 15_000);
    const FIRST_READBACK: MonotonicInstant = MonotonicInstant::from_milliseconds(1_000 + 50);
    const SECOND_READBACK: MonotonicInstant = MonotonicInstant::from_milliseconds(1_000 + 100);
    const LAST_READBACK_INDEX: usize = READBACK_DEADLINES.len() - 1;

    fn key() -> MonitorKey {
        MonitorKey {
            identity: MonitorIdentity::new(DESCRIPTION).expect("fits"),
            binding: ConnectorBinding::Unbound,
        }
    }

    /// The confirmed state: placed to the right of a 1920-wide monitor.
    fn confirmed() -> Override {
        Override {
            placement: Some(Placement::At {
                x: LogicalX::new(1920),
                y: LogicalY::new(0),
            }),
            ..Override::default()
        }
    }

    fn mode_change() -> Override {
        Override {
            mode: Some(ModeChoice::Preferred),
            ..Override::default()
        }
    }

    fn set(changes: Override, others: OtherMonitors) -> Event {
        Event::Set {
            key: key(),
            confirmed: confirmed(),
            changes,
            others,
            at: START,
        }
    }

    fn effects(machine: &mut SafeApply, event: Event) -> Vec<Effect> {
        machine.on(event).as_slice().collect()
    }

    fn applied() -> Override {
        confirmed().then(&mode_change())
    }

    fn revert() -> Vec<Effect> {
        vec![
            Effect::Apply {
                key: key(),
                changes: confirmed(),
            },
            Effect::RemovePending,
        ]
    }

    fn pending_mode_change() -> SafeApply {
        let mut machine = SafeApply::default();
        machine.on(set(mode_change(), OtherMonitors::SomeEnabled));
        machine
    }

    /// R2, R5: the deadline is the daemon's; nothing but the clock is needed to revert.
    #[test]
    fn an_unconfirmed_mode_change_reverts_at_its_deadline() {
        let mut machine = SafeApply::default();
        assert_eq!(
            effects(&mut machine, set(mode_change(), OtherMonitors::SomeEnabled)),
            vec![
                Effect::WritePending {
                    key: key(),
                    confirmed: confirmed()
                },
                Effect::Apply {
                    key: key(),
                    changes: applied()
                },
                Effect::ReadbackAt { at: FIRST_READBACK },
            ]
        );
        assert_eq!(
            effects(
                &mut machine,
                Event::Tick {
                    at: JUST_BEFORE_DEADLINE
                }
            ),
            vec![]
        );
        assert_eq!(
            effects(&mut machine, Event::Tick { at: AT_DEADLINE }),
            revert()
        );
        assert_eq!(
            effects(&mut machine, Event::Tick { at: AT_DEADLINE }),
            vec![]
        );
    }

    #[test]
    fn a_confirmed_change_is_persisted_and_never_reverted() {
        let mut machine = pending_mode_change();
        assert_eq!(
            effects(&mut machine, Event::Confirm),
            vec![
                Effect::Persist {
                    key: key(),
                    changes: applied()
                },
                Effect::RemovePending
            ]
        );
        assert_eq!(
            effects(&mut machine, Event::Tick { at: AT_DEADLINE }),
            vec![]
        );
    }

    /// C7b, C4, Esc: each reverts at once, without waiting for the deadline.
    #[test]
    fn a_lock_a_hotplug_or_a_revert_reverts_at_once() {
        for event in [Event::Locked, Event::Hotplugged, Event::Revert] {
            let mut machine = pending_mode_change();
            assert_eq!(effects(&mut machine, event), revert(), "{event:?}");
        }
    }

    /// Wayland's rider: no match by the last readback means Hyprland fell back; revert now.
    #[test]
    fn a_readback_without_a_match_by_the_last_deadline_reverts_at_once() {
        let mut machine = pending_mode_change();
        assert_eq!(
            effects(
                &mut machine,
                Event::ReadbackDone {
                    readback: Readback::NotYet
                }
            ),
            vec![Effect::ReadbackAt {
                at: SECOND_READBACK
            }]
        );
        for _ in 1..LAST_READBACK_INDEX {
            effects(
                &mut machine,
                Event::ReadbackDone {
                    readback: Readback::NotYet,
                },
            );
        }
        assert_eq!(
            effects(
                &mut machine,
                Event::ReadbackDone {
                    readback: Readback::NotYet
                }
            ),
            revert()
        );
    }

    #[test]
    fn a_matched_readback_stops_querying_and_waits_for_confirm() {
        let mut machine = pending_mode_change();
        assert_eq!(
            effects(
                &mut machine,
                Event::ReadbackDone {
                    readback: Readback::Matched
                }
            ),
            vec![]
        );
        assert_eq!(
            effects(&mut machine, Event::Tick { at: AT_DEADLINE }),
            revert()
        );
    }

    /// C7a: a restart that finds the marker reverts to the confirmed state.
    #[test]
    fn a_restart_with_a_pending_marker_reverts() {
        let mut machine = SafeApply::default();
        assert_eq!(
            effects(
                &mut machine,
                Event::StartedWithPending {
                    key: key(),
                    confirmed: confirmed()
                }
            ),
            revert()
        );
    }

    #[test]
    fn a_position_change_applies_and_persists_without_confirming() {
        let moved = Override {
            placement: Some(Placement::At {
                x: LogicalX::new(0),
                y: LogicalY::new(0),
            }),
            ..Override::default()
        };
        let mut machine = SafeApply::default();
        let merged = confirmed().then(&moved);
        assert_eq!(
            effects(&mut machine, set(moved, OtherMonitors::SomeEnabled)),
            vec![
                Effect::Apply {
                    key: key(),
                    changes: merged
                },
                Effect::Persist {
                    key: key(),
                    changes: merged
                },
            ]
        );
    }

    #[test]
    fn disabling_the_last_enabled_monitor_is_refused() {
        let off = Override {
            power: Some(OutputPower::Disabled),
            ..Override::default()
        };
        let mut machine = SafeApply::default();
        assert_eq!(
            effects(&mut machine, set(off, OtherMonitors::NoneEnabled)),
            vec![Effect::Refuse(Refusal::LastEnabledMonitor)]
        );
    }

    #[test]
    fn a_second_change_while_one_is_pending_is_refused() {
        let mut machine = pending_mode_change();
        assert_eq!(
            effects(&mut machine, set(mode_change(), OtherMonitors::SomeEnabled)),
            vec![Effect::Refuse(Refusal::ChangePending)]
        );
        let mut idle = SafeApply::default();
        assert_eq!(
            effects(&mut idle, Event::Confirm),
            vec![Effect::Refuse(Refusal::NothingPending)]
        );
    }
}
