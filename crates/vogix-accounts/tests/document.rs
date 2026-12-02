//! The document the accounts app reads, built from a fixture folder with example.com ids only.

use std::path::Path;
use vogix_accounts::document::{AccountsDocument, SchemaVersion};
use vogix_accounts::id::{AccountId, AccountName, DomainName};
use vogix_accounts::reading::{PercentUsed, UnixSeconds};
use vogix_accounts::source::ClaudeRoot;

fn fixture() -> ClaudeRoot {
    ClaudeRoot::at(Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fixtures"))
}

#[test]
fn the_document_lists_each_read_account_with_its_week() {
    let document = AccountsDocument::read(&fixture(), UnixSeconds::new(1_764_000_100));
    let json = serde_json::to_value(&document).expect("the document serialises");
    assert_eq!(
        json,
        serde_json::json!({
            "schema": 1,
            "at": 1_764_000_100_u64,
            "accounts": [{
                "id": "alice@example.com",
                "saved_at": 1_764_000_000_u64,
                "week": { "used": 12.0, "resets_at": 1_764_086_400_u64 }
            }]
        })
    );
    assert_eq!(document.schema(), SchemaVersion::CURRENT);
}

#[test]
fn ids_follow_the_account_folder_grammar() {
    assert!(AccountName::parse("alice").is_ok());
    assert!(AccountName::parse("al.ice").is_err());
    assert!(AccountName::parse("").is_err());
    assert!(DomainName::parse("example.com").is_ok());
    assert!(DomainName::parse("example").is_err());
    assert!(DomainName::parse("example..com").is_err());
    let id = AccountId::new(
        AccountName::parse("alice").expect("name"),
        DomainName::parse("example.com").expect("domain"),
    );
    assert_eq!(id.to_string(), "alice@example.com");
}

#[test]
fn a_percent_outside_zero_to_a_hundred_is_refused_not_clamped() {
    assert!(PercentUsed::new(100.0).is_ok());
    assert!(PercentUsed::new(100.5).is_err());
    assert!(PercentUsed::new(-0.1).is_err());
    assert!(PercentUsed::new(f64::NAN).is_err());
}
