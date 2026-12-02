//! The vogix accounts app's source: each account folder's status-line reading
//! (`usage-latest.json`), gathered into one typed document that the app reads.
//! Every value is a domain type; constructors validate and fields are private.

pub mod document;
pub mod id;
pub mod reading;
pub mod source;
