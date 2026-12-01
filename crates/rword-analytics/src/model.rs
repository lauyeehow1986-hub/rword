use rword_core::{BindingKind, RedlineKind};
use serde::{Deserialize, Serialize};

/// Matched substring and surrounding `UTF-8` character window for a regex hit.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RegexMatchContext {
    pub matched_text: String,
    pub context: String,
}

/// Compact per-table metadata extracted from a document.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TableExtractSummary {
    pub table_index: usize,
    pub binding_id: Option<String>,
    pub rows: usize,
    pub cols: usize,
    pub headers: Vec<String>,
}

/// Aggregated redline and comment counts for a single document.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct RedlineTally {
    pub insertions: usize,
    pub deletions: usize,
    pub format_changes: usize,
    pub comments: usize,
    pub unresolved_comments: usize,
}

/// `Arrow`-compatible column schema descriptor for `R` / Feather / Parquet interop.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ColumnSchema {
    pub name: String,
    pub arrow_type: String,
    pub nullable: bool,
}

/// Per-document summary row returned by `scan_corpus_parallel` and `scan_corpus_columnar`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CorpusScanRow {
    pub path: String,
    pub ok: bool,
    pub error: Option<String>,
    pub paragraphs: usize,
    pub tables: usize,
    pub bindings: usize,
    pub words: usize,
    pub insertions: usize,
    pub deletions: usize,
    pub comments: usize,
    pub regex_hits: usize,
    pub document_sha256: Option<String>,
    #[serde(default)]
    pub format_changes: usize,
    #[serde(default)]
    pub unresolved_comments: usize,
    #[serde(default)]
    pub binding_ids: Vec<String>,
    #[serde(default)]
    pub regex_contexts: Vec<RegexMatchContext>,
    #[serde(default)]
    pub table_summaries: Vec<TableExtractSummary>,
    #[serde(default)]
    pub redline_summary: RedlineTally,
}

/// Column-oriented summary table ready for zero-copy-style conversion into `R` data frames or `Arrow` tables.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct CorpusColumnarTable {
    pub n_rows: usize,
    pub schema: Vec<ColumnSchema>,
    pub path: Vec<String>,
    pub ok: Vec<bool>,
    pub error: Vec<Option<String>>,
    pub paragraphs: Vec<usize>,
    pub tables: Vec<usize>,
    pub bindings: Vec<usize>,
    pub words: Vec<usize>,
    pub insertions: Vec<usize>,
    pub deletions: Vec<usize>,
    pub format_changes: Vec<usize>,
    pub comments: Vec<usize>,
    pub unresolved_comments: Vec<usize>,
    pub regex_hits: Vec<usize>,
    pub document_sha256: Vec<Option<String>>,
    pub binding_ids: Vec<Vec<String>>,
}

impl CorpusColumnarTable {
    /// Return the default `Arrow` schema describing all columns of `CorpusColumnarTable`.
    #[must_use]
    pub fn default_schema() -> Vec<ColumnSchema> {
        vec![
            col("path", "utf8", false),
            col("ok", "bool", false),
            col("error", "utf8", true),
            col("paragraphs", "uint64", false),
            col("tables", "uint64", false),
            col("bindings", "uint64", false),
            col("words", "uint64", false),
            col("insertions", "uint64", false),
            col("deletions", "uint64", false),
            col("format_changes", "uint64", false),
            col("comments", "uint64", false),
            col("unresolved_comments", "uint64", false),
            col("regex_hits", "uint64", false),
            col("document_sha256", "utf8", true),
            col("binding_ids", "list<utf8>", false),
        ]
    }

    /// Transpose a slice of `CorpusScanRow` records into columnar vectors.
    #[must_use]
    pub fn from_rows(rows: &[CorpusScanRow]) -> Self {
        let n_rows = rows.len();
        let mut table = Self {
            n_rows,
            schema: Self::default_schema(),
            path: Vec::with_capacity(n_rows),
            ok: Vec::with_capacity(n_rows),
            error: Vec::with_capacity(n_rows),
            paragraphs: Vec::with_capacity(n_rows),
            tables: Vec::with_capacity(n_rows),
            bindings: Vec::with_capacity(n_rows),
            words: Vec::with_capacity(n_rows),
            insertions: Vec::with_capacity(n_rows),
            deletions: Vec::with_capacity(n_rows),
            format_changes: Vec::with_capacity(n_rows),
            comments: Vec::with_capacity(n_rows),
            unresolved_comments: Vec::with_capacity(n_rows),
            regex_hits: Vec::with_capacity(n_rows),
            document_sha256: Vec::with_capacity(n_rows),
            binding_ids: Vec::with_capacity(n_rows),
        };

        for row in rows {
            table.path.push(row.path.clone());
            table.ok.push(row.ok);
            table.error.push(row.error.clone());
            table.paragraphs.push(row.paragraphs);
            table.tables.push(row.tables);
            table.bindings.push(row.bindings);
            table.words.push(row.words);
            table.insertions.push(row.insertions);
            table.deletions.push(row.deletions);
            table.format_changes.push(row.format_changes);
            table.comments.push(row.comments);
            table.unresolved_comments.push(row.unresolved_comments);
            table.regex_hits.push(row.regex_hits);
            table.document_sha256.push(row.document_sha256.clone());
            table.binding_ids.push(row.binding_ids.clone());
        }

        table
    }
}

fn col(name: &str, arrow_type: &str, nullable: bool) -> ColumnSchema {
    ColumnSchema {
        name: name.to_string(),
        arrow_type: arrow_type.to_string(),
        nullable,
    }
}

/// Relational table-row record extracted across a corpus of `.docx` files.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CorpusTableRow {
    pub path: String,
    pub table_index: usize,
    pub binding_id: Option<String>,
    pub row_index: usize,
    pub is_header: bool,
    pub cells: Vec<String>,
}

/// Relational redline or threaded comment record extracted across a corpus of `.docx` files.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CorpusRedlineRow {
    pub path: String,
    pub kind: RedlineKind,
    pub id: String,
    pub author: String,
    pub date: String,
    pub text: String,
    pub para_id: Option<String>,
    pub parent_id: Option<String>,
    pub resolved: Option<bool>,
    pub context_before: Option<String>,
    pub context_after: Option<String>,
}

/// Bound `<w:sdt>` metadata and text preview extracted from a `.docx` file.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BindingValueSummary {
    pub path: String,
    pub binding_id: String,
    pub alias: String,
    pub kind: BindingKind,
    pub preview_text: String,
}

/// Relational regex match record with document path and UTF-8 context window.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CorpusRegexMatchRow {
    pub path: String,
    pub match_index: usize,
    pub matched_text: String,
    pub context: String,
}

/// Configuration options for `scan_corpus_columnar`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CorpusScanOptions {
    pub pattern: Option<String>,
    pub context_chars: usize,
    pub max_contexts_per_doc: usize,
    pub extract_tables: bool,
    pub extract_redlines: bool,
    pub extract_bindings: bool,
}

impl Default for CorpusScanOptions {
    fn default() -> Self {
        Self {
            pattern: None,
            context_chars: 48,
            max_contexts_per_doc: 20,
            extract_tables: true,
            extract_redlines: true,
            extract_bindings: true,
        }
    }
}

/// Complete relational and columnar output bundle from `scan_corpus_columnar`.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct CorpusScanBundle {
    pub rows: Vec<CorpusScanRow>,
    pub summary_table: CorpusColumnarTable,
    pub tables: Vec<CorpusTableRow>,
    pub redlines: Vec<CorpusRedlineRow>,
    pub bindings: Vec<BindingValueSummary>,
    pub regex_matches: Vec<CorpusRegexMatchRow>,
}
