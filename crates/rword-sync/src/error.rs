use thiserror::Error;

#[derive(Debug, Error)]
pub enum SyncError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),

    #[error("tree-sitter-r parser initialization failed: {0}")]
    ParserInit(String),

    #[error("failed to parse R source file")]
    ParseFailed,

    #[error("binding '{0}' not found in R source AST")]
    BindingNotFound(String),

    #[error("JSON error: {0}")]
    Json(#[from] serde_json::Error),

    #[error("filesystem watcher error: {0}")]
    Watcher(String),
}

pub type SyncResult<T> = Result<T, SyncError>;
