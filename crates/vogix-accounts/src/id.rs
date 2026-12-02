//! Account ids, `account@domain`, with account-dir's grammar.

use serde::{Serialize, Serializer};
use std::fmt;

/// Why a name was refused.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IdError {
    /// The name was empty, or a domain label was.
    Empty,
    /// A character outside `[a-z0-9_-]` (and the dots of a domain).
    Character,
    /// A domain with no dot.
    NoDot,
}

fn is_name_char(c: char) -> bool {
    c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_' || c == '-'
}

fn label(text: &str) -> Result<(), IdError> {
    if text.is_empty() {
        Err(IdError::Empty)
    } else if text.chars().all(is_name_char) {
        Ok(())
    } else {
        Err(IdError::Character)
    }
}

/// The account part: `[a-z0-9_-]+`, no dot.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct AccountName(String);

impl AccountName {
    /// Parses an account name.
    pub fn parse(text: &str) -> Result<Self, IdError> {
        label(text).map(|()| Self(text.to_owned()))
    }
}

/// The domain part: labels of `[a-z0-9_-]` joined by single dots, at least one dot.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct DomainName(String);

impl DomainName {
    /// Parses a domain name.
    pub fn parse(text: &str) -> Result<Self, IdError> {
        if !text.contains('.') {
            return Err(IdError::NoDot);
        }
        text.split('.')
            .try_for_each(label)
            .map(|()| Self(text.to_owned()))
    }
}

/// One account, shown `account@domain`.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct AccountId {
    domain: DomainName,
    account: AccountName,
}

impl AccountId {
    /// The id of `account` at `domain`.
    pub fn new(account: AccountName, domain: DomainName) -> Self {
        Self { domain, account }
    }
    /// The account part.
    pub fn account(&self) -> &AccountName {
        &self.account
    }
    /// The domain part.
    pub fn domain(&self) -> &DomainName {
        &self.domain
    }
}

impl fmt::Display for AccountId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}@{}", self.account.0, self.domain.0)
    }
}

impl Serialize for AccountId {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.collect_str(self)
    }
}

impl AsRef<str> for AccountName {
    fn as_ref(&self) -> &str {
        &self.0
    }
}

impl AsRef<str> for DomainName {
    fn as_ref(&self) -> &str {
        &self.0
    }
}
