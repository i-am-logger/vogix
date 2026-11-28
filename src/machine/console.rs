//! The kernel's VT palette: the 16 colours every virtual console draws its
//! text with.
//!
//! The vt module's `default_{red,grn,blu}` parameters hold the default
//! palette, the one `GIO_CMAP` reads and `PIO_CMAP` writes. `PIO_CMAP` then
//! repaints every allocated console (torvalds/linux drivers/tty/vt/vt.c,
//! `con_set_cmap`). vogix does the same without the ioctls (research/vu1.md,
//! C3): it writes the three parameter files, then sends `ESC ] R` (reset to the
//! default palette) to each allocated console, those with a `vcsN` entry under
//! /sys/class/vc. It never opens a console that isn't allocated, since an open
//! would allocate it. A console in text mode on screen is repainted at once; one
//! in graphics mode (a compositor) shows the new colours at its next switch to
//! text.
//!
//! The local owner reads the parameters for each reconcile, compares, and
//! writes only when the kernel holds other colours. It never switches VTs.

use super::types::Rgb;
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

/// Where the VT palette is read and written.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ConsolePaths {
    /// The vt module's parameters: `default_red`, `default_grn`, `default_blu`.
    parameters: PathBuf,
    /// One `vcsN` entry per allocated console N.
    consoles: PathBuf,
    /// The consoles' devices, `ttyN`.
    devices: PathBuf,
}

impl ConsolePaths {
    /// The running kernel's.
    pub fn system() -> Self {
        Self {
            parameters: PathBuf::from("/sys/module/vt/parameters"),
            consoles: PathBuf::from("/sys/class/vc"),
            devices: PathBuf::from("/dev"),
        }
    }

    /// A stand-in tree under `root`, for tests: `parameters/`, `vc/`, `dev/`.
    #[cfg(test)]
    pub fn under(root: &Path) -> Self {
        Self {
            parameters: root.join("parameters"),
            consoles: root.join("vc"),
            devices: root.join("dev"),
        }
    }
}

/// The parameter files, in the order of a colour triplet.
const CHANNELS: [&str; 3] = ["default_red", "default_grn", "default_blu"];
/// How many colours the palette holds.
const COLOURS: usize = 16;
/// `ESC ] R`: reset the console's palette to the default (console_codes(4)).
const RESET_PALETTE: &[u8] = b"\x1b]R";

/// A console colour map as the kernel exchanges it: 16 `r, g, b` byte
/// triplets in ANSI colour order (black, red, green, yellow, blue, magenta,
/// cyan, white, then the bright eight).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ColourMap([u8; 48]);

impl ColourMap {
    pub fn from_colours(colours: &[Rgb; 16]) -> Self {
        let mut bytes = [0u8; 48];
        for (triplet, colour) in bytes.as_chunks_mut::<3>().0.iter_mut().zip(colours) {
            let (r, g, b) = colour.channels();
            *triplet = [r, g, b];
        }
        Self(bytes)
    }

    /// The colour at ANSI index `index` (0..16).
    #[cfg(test)]
    pub fn colour(&self, index: usize) -> Rgb {
        let t = &self.0[index * 3..index * 3 + 3];
        Rgb::new(t[0], t[1], t[2])
    }

    #[cfg(test)]
    pub fn as_bytes(&self) -> &[u8; 48] {
        &self.0
    }
}

/// What a reconcile did.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Reconciled {
    /// The kernel already held these colours; nothing was written.
    AlreadyCurrent,
    /// The default palette was written and every allocated console reset to it.
    Written,
}

#[derive(Debug, thiserror::Error)]
pub enum ConsoleError {
    #[error("cannot read the VT palette from {path}: {source}")]
    Read { path: PathBuf, source: io::Error },
    #[error("cannot write the VT palette to {path}: {source}")]
    Write { path: PathBuf, source: io::Error },
    #[error("cannot reset the palette of {path}: {source}")]
    Repaint { path: PathBuf, source: io::Error },
}

/// Make the kernel's VT palette `wanted`: read the default palette, and
/// write it and repaint the consoles only when it differs.
pub fn reconcile(paths: &ConsolePaths, wanted: &ColourMap) -> Result<Reconciled, ConsoleError> {
    if read_map(&paths.parameters)? == *wanted {
        return Ok(Reconciled::AlreadyCurrent);
    }
    write_map(&paths.parameters, wanted)?;
    repaint(paths)?;
    Ok(Reconciled::Written)
}

/// The default palette, from the three parameter files (`r1,r2,…,r16`).
fn read_map(parameters: &Path) -> Result<ColourMap, ConsoleError> {
    let mut map = [0u8; 48];
    for (channel, name) in CHANNELS.iter().enumerate() {
        let path = parameters.join(name);
        let invalid = |what: String| io::Error::new(io::ErrorKind::InvalidData, what);
        let text = fs::read_to_string(&path).map_err(|source| ConsoleError::Read {
            path: path.clone(),
            source,
        })?;
        let values = text
            .trim()
            .split(',')
            .map(|value| value.trim().parse::<u8>())
            .collect::<Result<Vec<u8>, _>>()
            .map_err(|e| ConsoleError::Read {
                path: path.clone(),
                source: invalid(e.to_string()),
            })?;
        if values.len() != COLOURS {
            return Err(ConsoleError::Read {
                path,
                source: invalid(format!("{} values, not {COLOURS}", values.len())),
            });
        }
        for (index, value) in values.into_iter().enumerate() {
            map[index * CHANNELS.len() + channel] = value;
        }
    }
    Ok(ColourMap(map))
}

/// Writes the default palette to the three parameter files.
fn write_map(parameters: &Path, map: &ColourMap) -> Result<(), ConsoleError> {
    for (channel, name) in CHANNELS.iter().enumerate() {
        let path = parameters.join(name);
        let text = (0..COLOURS)
            .map(|index| map.0[index * CHANNELS.len() + channel].to_string())
            .collect::<Vec<_>>()
            .join(",");
        fs::write(&path, text).map_err(|source| ConsoleError::Write { path, source })?;
    }
    Ok(())
}

/// Resets every allocated console to the default palette.
fn repaint(paths: &ConsolePaths) -> Result<(), ConsoleError> {
    let entries = fs::read_dir(&paths.consoles).map_err(|source| ConsoleError::Repaint {
        path: paths.consoles.clone(),
        source,
    })?;
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(number) = name
            .to_str()
            .and_then(|name| name.strip_prefix("vcs"))
            .filter(|number| !number.is_empty() && number.bytes().all(|b| b.is_ascii_digit()))
        else {
            continue;
        };
        let device = paths.devices.join(format!("tty{number}"));
        // Non-blocking: a stopped console (Scroll Lock, ^S) takes no output,
        // and a blocking write would hang the owner until it is started again.
        let reset = OpenOptions::new()
            .write(true)
            .custom_flags(libc::O_NOCTTY | libc::O_NONBLOCK)
            .open(&device)
            .and_then(|mut tty| tty.write_all(RESET_PALETTE));
        match reset {
            Ok(()) => {}
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                log::warn!(
                    "{} is stopped; it keeps its colours until its next reset",
                    device.display()
                );
            }
            Err(source) => {
                return Err(ConsoleError::Repaint {
                    path: device.clone(),
                    source,
                });
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn palette() -> [Rgb; 16] {
        std::array::from_fn(|i| {
            let i = i as u8;
            Rgb::new(i, 0x40 | i, 0x80 | i)
        })
    }

    #[test]
    fn the_map_is_sixteen_rgb_triplets_in_ansi_order() {
        let map = ColourMap::from_colours(&palette());
        let bytes = map.as_bytes();
        assert_eq!(bytes.len(), 48);
        assert_eq!(&bytes[..6], &[0x00, 0x40, 0x80, 0x01, 0x41, 0x81]);
        assert_eq!(&bytes[45..], &[0x0f, 0x4f, 0x8f]);
        for (i, colour) in palette().iter().enumerate() {
            assert_eq!(map.colour(i), *colour);
        }
    }

    /// A stand-in tree: parameters holding `current`, and consoles 1 and 3
    /// allocated (`vcs`, `vcsa` and `vcsu` entries that are not `vcsN` too).
    fn tree(current: &ColourMap) -> tempfile::TempDir {
        let root = tempfile::tempdir().unwrap();
        let paths = ConsolePaths::under(root.path());
        for dir in [&paths.parameters, &paths.consoles, &paths.devices] {
            fs::create_dir(dir).unwrap();
        }
        write_map(&paths.parameters, current).unwrap();
        for entry in ["vcs", "vcs1", "vcs3", "vcsa1", "vcsu3"] {
            fs::write(paths.consoles.join(entry), "").unwrap();
        }
        for tty in ["tty1", "tty2", "tty3"] {
            fs::write(paths.devices.join(tty), "").unwrap();
        }
        root
    }

    #[test]
    fn the_same_palette_is_left_alone() {
        let map = ColourMap::from_colours(&palette());
        let root = tree(&map);
        let paths = ConsolePaths::under(root.path());
        assert_eq!(reconcile(&paths, &map).unwrap(), Reconciled::AlreadyCurrent);
        assert_eq!(fs::read(paths.devices.join("tty1")).unwrap(), b"");
    }

    /// C3: the default palette is written, and only allocated consoles are reset.
    #[test]
    fn a_new_palette_is_written_and_each_allocated_console_reset() {
        let root = tree(&ColourMap([0; 48]));
        let paths = ConsolePaths::under(root.path());
        let wanted = ColourMap::from_colours(&palette());
        assert_eq!(reconcile(&paths, &wanted).unwrap(), Reconciled::Written);
        assert_eq!(read_map(&paths.parameters).unwrap(), wanted);
        assert_eq!(fs::read(paths.devices.join("tty1")).unwrap(), RESET_PALETTE);
        assert_eq!(fs::read(paths.devices.join("tty3")).unwrap(), RESET_PALETTE);
        assert_eq!(
            fs::read(paths.devices.join("tty2")).unwrap(),
            b"",
            "tty2 is not allocated"
        );
    }

    #[test]
    fn missing_parameters_are_a_read_error_naming_them() {
        let root = tempfile::tempdir().unwrap();
        let paths = ConsolePaths::under(root.path());
        let err = reconcile(&paths, &ColourMap::from_colours(&palette())).unwrap_err();
        assert!(matches!(err, ConsoleError::Read { .. }));
        assert!(err.to_string().contains("default_red"), "{err}");
    }

    /// A stopped console (Scroll Lock, ^S) takes no output. Its stand-in is a
    /// FIFO filled to capacity with its reader held open: a blocking write
    /// would wait forever, and the root unit with it. The reconcile must
    /// return, skip that console, and still reset the others.
    #[test]
    fn a_stopped_console_is_skipped_and_the_others_reset() {
        use std::io::Write as _;
        const NONBLOCKING: i32 = libc::O_NONBLOCK;
        const WAIT: std::time::Duration = std::time::Duration::from_secs(5);
        let root = tree(&ColourMap([0; 48]));
        let paths = ConsolePaths::under(root.path());
        let stopped = paths.devices.join("tty1");
        fs::remove_file(&stopped).unwrap();
        rustix::fs::mknodat(
            rustix::fs::CWD,
            &stopped,
            rustix::fs::FileType::Fifo,
            rustix::fs::Mode::from_raw_mode(0o600),
            0,
        )
        .unwrap();
        let _reader = OpenOptions::new()
            .read(true)
            .custom_flags(NONBLOCKING)
            .open(&stopped)
            .unwrap();
        let mut filler = OpenOptions::new()
            .write(true)
            .custom_flags(NONBLOCKING)
            .open(&stopped)
            .unwrap();
        let chunk = [0u8; 4096];
        while filler.write(&chunk).is_ok() {}
        drop(filler);

        let wanted = ColourMap::from_colours(&palette());
        let (done, outcome) = std::sync::mpsc::channel();
        let worker_paths = paths.clone();
        std::thread::spawn(move || {
            let _ = done.send(reconcile(&worker_paths, &wanted).map_err(|e| e.to_string()));
        });
        let result = outcome
            .recv_timeout(WAIT)
            .expect("the reconcile returns though tty1 is stopped");
        assert_eq!(result, Ok(Reconciled::Written));
        assert_eq!(fs::read(paths.devices.join("tty3")).unwrap(), RESET_PALETTE);
    }
}
