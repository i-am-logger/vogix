//! vogix-accountsd: the one writer of `$XDG_RUNTIME_DIR/vogix/accounts.json`.
//! Woken by inotify on the account folders (a rename of usage-latest.json, a
//! folder appearing); one thread, no poll, no timer. Its log names no account.

use inotify::{Inotify, WatchMask};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use vogix_accounts::document::AccountsDocument;
use vogix_accounts::reading::UnixSeconds;
use vogix_accounts::source::{ClaudeRoot, account_folders};

fn now() -> UnixSeconds {
    UnixSeconds::new(
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.as_secs()),
    )
}

fn write(out: &Path, document: &AccountsDocument) -> std::io::Result<()> {
    let tmp = out.with_extension("json.tmp");
    let mut file = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&tmp)?;
    file.write_all(&serde_json::to_vec(document).map_err(std::io::Error::other)?)?;
    file.sync_all()?;
    fs::rename(&tmp, out)
}

fn main() -> std::io::Result<()> {
    let root = ClaudeRoot::from_environment().map_err(|_| std::io::Error::other("no HOME"))?;
    let runtime = std::env::var_os("XDG_RUNTIME_DIR")
        .ok_or_else(|| std::io::Error::other("no XDG_RUNTIME_DIR"))?;
    let dir = PathBuf::from(runtime).join("vogix");
    fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&dir)?;
    let out = dir.join("accounts.json");
    let mut inotify = Inotify::init()?;
    let mask = WatchMask::CREATE
        | WatchMask::MOVED_TO
        | WatchMask::CLOSE_WRITE
        | WatchMask::DELETE
        | WatchMask::MOVED_FROM;
    let mut buffer = [0_u8; 4096];
    loop {
        // Re-armed on every wake, so a folder that appeared since is watched too;
        // adding a watched path again is a no-op in the kernel.
        let parents = [
            root.path().parent().map(Path::to_path_buf),
            Some(root.path().to_path_buf()),
            Some(root.accounts()),
        ];
        let domains = fs::read_dir(root.accounts())
            .map(|e| e.filter_map(Result::ok).map(|e| Some(e.path())).collect())
            .unwrap_or_else(|_| Vec::new());
        let folders = account_folders(&root)
            .into_iter()
            .map(|f| Some(f.path().to_path_buf()));
        for path in parents
            .into_iter()
            .chain(domains)
            .chain(folders)
            .flatten()
            .filter(|p| p.is_dir())
        {
            if let Err(error) = inotify.watches().add(&path, mask) {
                eprintln!(
                    "vogix-accountsd: a folder could not be watched: {}",
                    error.kind()
                );
            }
        }
        let document = AccountsDocument::read(&root, now());
        write(&out, &document)?;
        let events = inotify.read_events_blocking(&mut buffer)?;
        drop(events);
    }
}
