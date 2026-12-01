use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

/// Monotonic `sync_epoch` + SHA-256 echo-guard preventing infinite ping-pong loops between
/// the Forward Loop (R script watcher -> `WordCraft` viewer) and Reverse Loop (`WordCraft` -> R AST patch).
#[derive(Debug, Default)]
pub struct SyncEpochGuard {
    epoch: u64,
    suppressed_hashes: HashMap<PathBuf, (String, u64)>,
}

impl SyncEpochGuard {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    #[must_use]
    pub const fn current_epoch(&self) -> u64 {
        self.epoch
    }

    pub fn next_epoch(&mut self) -> u64 {
        self.epoch += 1;
        self.epoch
    }

    /// Record a reverse-sync write so the file watcher ignores the exact resulting disk state once.
    pub fn record_reverse_write(&mut self, path: impl AsRef<Path>, content: &str) -> (u64, String) {
        let ep = self.next_epoch();
        let hash = sha256_str(content);
        self.suppressed_hashes
            .insert(path.as_ref().to_path_buf(), (hash.clone(), ep));
        (ep, hash)
    }

    /// Returns `true` if a filesystem modification matches our own recent reverse-sync write
    /// (and consumes the suppression entry so subsequent user edits proceed normally).
    pub fn should_ignore_disk_event(&mut self, path: &Path, current_content: &str) -> bool {
        let current_hash = sha256_str(current_content);
        if let Some((expected_hash, _)) = self.suppressed_hashes.get(path)
            && expected_hash == &current_hash
        {
            self.suppressed_hashes.remove(path);
            return true;
        }
        false
    }
}

#[must_use]
pub fn sha256_str(s: &str) -> String {
    let digest = Sha256::digest(s.as_bytes());
    let mut out = String::with_capacity(digest.len() * 2);
    for b in digest {
        use std::fmt::Write as _;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}
