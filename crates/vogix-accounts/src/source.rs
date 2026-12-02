//! The account folders: `<root>/accounts/<domain>/<account>/usage-latest.json`.

use crate::id::{AccountId, AccountName, DomainName};
use crate::reading::Reading;
use std::path::{Path, PathBuf};

/// The status-line file's name in each account folder.
pub const READING_FILE: &str = "usage-latest.json";

/// The user's `~/.claude`.
#[derive(Debug, Clone)]
pub struct ClaudeRoot(PathBuf);

/// The environment has no `HOME`.
#[derive(Debug, Clone, Copy)]
pub struct NoHome;

impl ClaudeRoot {
    /// `$HOME/.claude`, read once.
    pub fn from_environment() -> Result<Self, NoHome> {
        std::env::var_os("HOME")
            .map(|home| Self(PathBuf::from(home).join(".claude")))
            .ok_or(NoHome)
    }
    /// A root at a given folder (tests, fixtures).
    pub fn at(root: PathBuf) -> Self {
        Self(root)
    }
    /// The root folder itself.
    pub fn path(&self) -> &Path {
        &self.0
    }
    /// `<root>/accounts`.
    pub fn accounts(&self) -> PathBuf {
        self.0.join("accounts")
    }
}

/// One named account's folder, built from its id, never from a string path.
#[derive(Debug, Clone)]
pub struct AccountFolder {
    id: AccountId,
    path: PathBuf,
}

impl AccountFolder {
    /// The folder of `id` under `root`.
    pub fn named(root: &ClaudeRoot, id: AccountId) -> Self {
        let path = root
            .accounts()
            .join(id.domain().as_ref())
            .join(id.account().as_ref());
        Self { id, path }
    }
    /// Its id.
    pub fn id(&self) -> &AccountId {
        &self.id
    }
    /// Its path, for watching.
    pub fn path(&self) -> &Path {
        &self.path
    }
    /// Its reading, if the file is there and well-formed.
    pub fn reading(&self) -> Option<Reading> {
        let bytes = std::fs::read(self.path.join(READING_FILE)).ok()?;
        serde_json::from_slice(&bytes).ok()
    }
}

fn names(folder: &Path) -> Vec<String> {
    let Ok(entries) = std::fs::read_dir(folder) else {
        return Vec::new();
    };
    entries
        .filter_map(Result::ok)
        .filter(|e| e.file_type().is_ok_and(|t| t.is_dir()))
        .filter_map(|e| e.file_name().into_string().ok())
        .collect()
}

/// Every named account folder under `root`, sorted by id; folders whose names
/// break the grammar (the old bare folders) are left out.
pub fn account_folders(root: &ClaudeRoot) -> Vec<AccountFolder> {
    let mut folders: Vec<AccountFolder> = names(&root.accounts())
        .iter()
        .filter_map(|d| DomainName::parse(d).ok())
        .flat_map(|domain| {
            names(&root.accounts().join(domain.as_ref()))
                .iter()
                .filter_map(|a| AccountName::parse(a).ok())
                .map(|account| AccountId::new(account, domain.clone()))
                .collect::<Vec<_>>()
        })
        .map(|id| AccountFolder::named(root, id))
        .collect();
    folders.sort_by(|a, b| a.id.cmp(&b.id));
    folders
}
