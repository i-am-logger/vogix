//! The document the app reads: `$XDG_RUNTIME_DIR/vogix/accounts.json`.

use crate::id::AccountId;
use crate::reading::{SavedAt, UnixSeconds, WindowReading};
use crate::source::{ClaudeRoot, account_folders};
use serde::Serialize;

/// The document's format version.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(transparent)]
pub struct SchemaVersion(u32);

impl SchemaVersion {
    /// The version this crate writes.
    pub const CURRENT: Self = Self(1);
}

/// One account that has a reading.
#[derive(Debug, Clone, Serialize)]
pub struct AccountRow {
    id: AccountId,
    saved_at: SavedAt,
    week: WindowReading,
}

/// Every account with a reading, when the document was built.
#[derive(Debug, Clone, Serialize)]
pub struct AccountsDocument {
    schema: SchemaVersion,
    at: UnixSeconds,
    accounts: Vec<AccountRow>,
}

impl AccountsDocument {
    /// Reads every account folder under `root`. An account with no readable file
    /// is left out in this slice (its reasons are the next row's).
    pub fn read(root: &ClaudeRoot, at: UnixSeconds) -> Self {
        let accounts = account_folders(root)
            .into_iter()
            .filter_map(|folder| {
                let reading = folder.reading()?;
                Some(AccountRow {
                    id: folder.id().clone(),
                    saved_at: reading.saved_at(),
                    week: reading.week(),
                })
            })
            .collect();
        Self {
            schema: SchemaVersion::CURRENT,
            at,
            accounts,
        }
    }
    /// Its format version.
    pub fn schema(&self) -> SchemaVersion {
        self.schema
    }
}
