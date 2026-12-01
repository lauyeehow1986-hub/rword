use notify::RecursiveMode;
use notify_debouncer_mini::{DebounceEventResult, Debouncer, new_debouncer};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, Receiver};
use std::time::Duration;

use crate::error::{SyncError, SyncResult};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileChangeEvent {
    pub path: String,
    pub kind: String,
}

/// Non-blocking debounced filesystem watcher (`notify-debouncer-mini`) for `.R` / `.qmd` / `.Rmd`
/// scripts, designed to be polled cleanly from R's `later` event loop without blocking the REPL.
pub struct ScriptWatcher {
    _debouncer: Debouncer<notify::RecommendedWatcher>,
    rx: Receiver<FileChangeEvent>,
}

impl ScriptWatcher {
    pub fn watch_path(path: impl AsRef<Path>, debounce_ms: u64) -> SyncResult<Self> {
        let (tx, rx) = mpsc::channel::<FileChangeEvent>();
        let target: PathBuf = path.as_ref().to_path_buf();

        let mut debouncer = new_debouncer(
            Duration::from_millis(debounce_ms.max(50)),
            move |res: DebounceEventResult| {
                if let Ok(events) = res {
                    for ev in events {
                        let _ = tx.send(FileChangeEvent {
                            path: ev.path.to_string_lossy().to_string(),
                            kind: format!("{:?}", ev.kind),
                        });
                    }
                }
            },
        )
        .map_err(|e| SyncError::Watcher(e.to_string()))?;

        debouncer
            .watcher()
            .watch(&target, RecursiveMode::NonRecursive)
            .map_err(|e| SyncError::Watcher(e.to_string()))?;

        Ok(Self {
            _debouncer: debouncer,
            rx,
        })
    }

    #[must_use]
    pub fn drain_events(&self) -> Vec<FileChangeEvent> {
        let mut out = Vec::new();
        while let Ok(ev) = self.rx.try_recv() {
            out.push(ev);
        }
        out
    }
}
