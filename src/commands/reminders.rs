//! `vogix desktop remind watch --file <reminders.json>` (QG4b, research/QG4b.md,
//! research/qg4b-timerfd-resume.md): the desktop's reminder clock.
//!
//! It wakes only at the earliest reminder's time, when the wall clock moves (a
//! resume, a clock set or an NTP step) or when the shell saves the file. Then it
//! prints one closed line, `due`, and the shell runs its own compare. It never
//! notifies and never writes the file.

use std::ffi::OsStr;
use std::io::Write;
use std::os::fd::OwnedFd;
use std::path::Path;
use std::time::{Duration, SystemTime};

use inotify::{Inotify, WatchMask};
use rustix::event::{PollFd, PollFlags, poll};
use rustix::io::Errno;
use rustix::time::{
    Itimerspec, TimerfdClockId, TimerfdFlags, TimerfdTimerFlags, Timespec, timerfd_create,
    timerfd_settime,
};

const MILLISECONDS_PER_SECOND: f64 = 1000.0;
/// A disarmed timerfd's value; an armed one is never this.
const ZERO: Timespec = Timespec {
    tv_sec: 0,
    tv_nsec: 0,
};
/// The earliest absolute time that still arms the timer.
const EPOCH_ARMED: Timespec = Timespec {
    tv_sec: 0,
    tv_nsec: 1,
};
/// One timerfd read: its expiry count.
const TICKS_BYTES: usize = 8;
/// One inotify read's buffer.
const EVENTS_BYTES: usize = 4096;

/// A reminder's wall-clock time, read from its `at` (epoch milliseconds).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) struct Deadline(SystemTime);

impl Deadline {
    fn from_epoch_milliseconds(milliseconds: f64) -> Option<Self> {
        let since = Duration::try_from_secs_f64(milliseconds / MILLISECONDS_PER_SECOND).ok()?;
        SystemTime::UNIX_EPOCH.checked_add(since).map(Self)
    }

    fn timespec(self) -> Timespec {
        let since = self
            .0
            .duration_since(SystemTime::UNIX_EPOCH)
            .unwrap_or_default();
        let spec = Timespec {
            tv_sec: i64::try_from(since.as_secs()).unwrap_or(i64::MAX),
            tv_nsec: i64::from(since.subsec_nanos()),
        };
        if spec == ZERO { EPOCH_ARMED } else { spec }
    }
}

/// The one line the watch prints.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Line {
    /// A reminder's time passed or the clock moved: the shell compares.
    Due,
}

impl Line {
    fn write(self, out: &mut impl Write) -> std::io::Result<()> {
        let text = match self {
            Self::Due => "due\n",
        };
        out.write_all(text.as_bytes())?;
        out.flush()
    }
}

/// What woke the watch.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Wake {
    /// It just started: anything missed while it wasn't running is due.
    Started,
    /// The timer's time passed.
    Expired,
    /// The wall clock moved: a resume, a clock set or an NTP step (ECANCELED).
    ClockMoved,
    /// The shell saved the file.
    Saved,
}

/// Where the timer goes next.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Arming {
    At(Deadline),
    Off,
}

/// One wake's decision. At most one `due` (the shell owns the compare), and the
/// timer at the earliest reminder still ahead: one already passed is covered by
/// that `due`, and arming at it would fire again before the shell saves.
pub(crate) fn decide(
    wake: Wake,
    deadlines: &[Deadline],
    now: SystemTime,
) -> (Option<Line>, Arming) {
    let passed = deadlines.iter().any(|deadline| deadline.0 <= now);
    let line = match wake {
        Wake::Started | Wake::ClockMoved => Some(Line::Due),
        Wake::Expired | Wake::Saved => passed.then_some(Line::Due),
    };
    let ahead = deadlines.iter().filter(|deadline| deadline.0 > now).min();
    (line, ahead.copied().map_or(Arming::Off, Arming::At))
}

#[derive(serde::Deserialize)]
struct StateFile {
    #[serde(default)]
    reminders: Vec<Entry>,
}

#[derive(serde::Deserialize)]
struct Entry {
    at: f64,
}

fn parse(text: &str) -> Result<Vec<Deadline>, serde_json::Error> {
    let state: StateFile = serde_json::from_str(text)?;
    Ok(state
        .reminders
        .iter()
        .filter_map(|entry| Deadline::from_epoch_milliseconds(entry.at))
        .collect())
}

/// The file's deadlines; none while it is missing or unreadable (the shell is
/// its only writer, and a save wakes the watch again).
fn read_deadlines(path: &Path) -> Vec<Deadline> {
    let Ok(text) = std::fs::read_to_string(path) else {
        return Vec::new();
    };
    parse(&text).unwrap_or_else(|error| {
        log::warn!("remind watch: {}: {error}", path.display());
        Vec::new()
    })
}

fn arm(timer: &OwnedFd, arming: Arming) -> std::io::Result<()> {
    let it_value = match arming {
        Arming::At(deadline) => deadline.timespec(),
        Arming::Off => ZERO,
    };
    let value = Itimerspec {
        it_interval: ZERO,
        it_value,
    };
    timerfd_settime(
        timer,
        TimerfdTimerFlags::ABSTIME | TimerfdTimerFlags::CANCEL_ON_SET,
        &value,
    )?;
    Ok(())
}

fn realtime_timer() -> std::io::Result<OwnedFd> {
    Ok(timerfd_create(
        TimerfdClockId::Realtime,
        TimerfdFlags::CLOEXEC | TimerfdFlags::NONBLOCK,
    )?)
}

/// Blocks until the timer, a clock move or a save of `name` wakes it.
fn next_wake(timer: &OwnedFd, inotify: &mut Inotify, name: &OsStr) -> std::io::Result<Wake> {
    let mut events = [0_u8; EVENTS_BYTES];
    loop {
        let (timer_ready, file_ready) = {
            let mut fds = [
                PollFd::new(timer, PollFlags::IN),
                PollFd::new(&*inotify, PollFlags::IN),
            ];
            poll(&mut fds, None)?;
            (!fds[0].revents().is_empty(), !fds[1].revents().is_empty())
        };
        if timer_ready {
            let mut ticks = [0_u8; TICKS_BYTES];
            match rustix::io::read(timer, &mut ticks) {
                Ok(_) => return Ok(Wake::Expired),
                Err(Errno::CANCELED) => return Ok(Wake::ClockMoved),
                Err(Errno::AGAIN) => {}
                Err(error) => return Err(error.into()),
            }
        }
        if file_ready {
            match inotify.read_events(&mut events) {
                Ok(mut read) => {
                    if read.any(|event| event.name == Some(name)) {
                        return Ok(Wake::Saved);
                    }
                }
                Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(error) => return Err(error),
            }
        }
    }
}

/// Runs the watch until stdout closes or an error ends it.
pub fn watch(file: &Path) -> crate::errors::Result<()> {
    let missing = || {
        crate::errors::VogixError::Config(format!(
            "remind watch: {} has no directory and name",
            file.display()
        ))
    };
    let directory = file
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .ok_or_else(missing)?;
    let name = file.file_name().ok_or_else(missing)?;
    let mut inotify = Inotify::init()?;
    inotify
        .watches()
        .add(directory, WatchMask::CLOSE_WRITE | WatchMask::MOVED_TO)?;
    let timer = realtime_timer()?;
    let mut out = std::io::stdout().lock();
    let mut wake = Wake::Started;
    loop {
        let (line, arming) = decide(wake, &read_deadlines(file), SystemTime::now());
        if let Some(line) = line {
            line.write(&mut out)?;
        }
        arm(&timer, arming)?;
        wake = next_wake(&timer, &mut inotify, name)?;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MINUTE: Duration = Duration::from_secs(60);

    fn at(offset_from_now: i32, now: SystemTime) -> Deadline {
        let minutes = MINUTE * offset_from_now.unsigned_abs();
        Deadline(if offset_from_now < 0 {
            now - minutes
        } else {
            now + minutes
        })
    }

    #[test]
    fn a_start_and_a_clock_move_are_always_due_and_arm_the_next_ahead() {
        let now = SystemTime::now();
        let deadlines = [at(5, now), at(-1, now), at(2, now)];
        for wake in [Wake::Started, Wake::ClockMoved] {
            assert_eq!(
                decide(wake, &deadlines, now),
                (Some(Line::Due), Arming::At(at(2, now)))
            );
        }
    }

    #[test]
    fn an_expiry_or_a_save_is_due_only_with_a_passed_reminder() {
        let now = SystemTime::now();
        let ahead = [at(3, now)];
        let passed = [at(-3, now), at(3, now)];
        for wake in [Wake::Expired, Wake::Saved] {
            assert_eq!(decide(wake, &ahead, now), (None, Arming::At(at(3, now))));
            assert_eq!(
                decide(wake, &passed, now),
                (Some(Line::Due), Arming::At(at(3, now)))
            );
        }
    }

    #[test]
    fn no_reminder_ahead_turns_the_timer_off() {
        let now = SystemTime::now();
        assert_eq!(decide(Wake::Saved, &[], now), (None, Arming::Off));
        assert_eq!(
            decide(Wake::Expired, &[at(-1, now)], now),
            (Some(Line::Due), Arming::Off)
        );
    }

    #[test]
    fn the_shells_file_parses_to_deadlines() {
        const TEA: f64 = 1_700_000_000_000.0;
        let deadlines =
            parse(r#"{"reminders":[{"text":"tea","at":1700000000000}]}"#).expect("parses");
        assert_eq!(
            deadlines,
            [Deadline::from_epoch_milliseconds(TEA).expect("valid")]
        );
        assert!(parse("{}").expect("an empty state parses").is_empty());
        assert!(
            parse(r#"{"reminders":[{"text":"x","at":-5}]}"#)
                .expect("parses")
                .is_empty()
        );
    }

    #[test]
    fn the_line_is_one_word() {
        let mut out = Vec::new();
        Line::Due.write(&mut out).expect("writes");
        assert_eq!(out, b"due\n");
    }

    #[test]
    fn a_realtime_timer_armed_in_the_past_expires_at_once() {
        let timer = realtime_timer().expect("a timerfd");
        arm(&timer, Arming::At(at(-1, SystemTime::now()))).expect("arms");
        let mut inotify = Inotify::init().expect("inotify");
        assert_eq!(
            next_wake(&timer, &mut inotify, OsStr::new("reminders.json")).expect("wakes"),
            Wake::Expired
        );
    }

    #[test]
    fn a_save_of_the_file_wakes_it() {
        let directory = tempfile::tempdir().expect("a directory");
        let timer = realtime_timer().expect("a timerfd");
        arm(&timer, Arming::Off).expect("disarms");
        let mut inotify = Inotify::init().expect("inotify");
        inotify
            .watches()
            .add(
                directory.path(),
                WatchMask::CLOSE_WRITE | WatchMask::MOVED_TO,
            )
            .expect("watches");
        std::fs::write(directory.path().join("other.json"), "{}").expect("writes");
        std::fs::write(directory.path().join("reminders.json"), "{}").expect("writes");
        assert_eq!(
            next_wake(&timer, &mut inotify, OsStr::new("reminders.json")).expect("wakes"),
            Wake::Saved
        );
    }
}
