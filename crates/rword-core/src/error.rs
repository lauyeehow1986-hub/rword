use thiserror::Error;

#[derive(Debug, Error)]
pub enum CoreError {
    #[error("invalid heading level {0} (expected 1..=9)")]
    InvalidHeadingLevel(u8),

    #[error("invalid column count {0} (expected >= 1)")]
    InvalidColumnCount(usize),

    #[error("invalid binding id '{0}' (must be non-empty alphanumeric/underscore/hyphen)")]
    InvalidBindingId(String),
}

pub type CoreResult<T> = Result<T, CoreError>;
