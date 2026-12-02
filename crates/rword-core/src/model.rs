use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use uuid::Uuid;

use crate::units::{Emu, HalfPoints, Twips};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DocumentMetadata {
    pub title: String,
    pub creator: String,
    pub subject: String,
    pub created_at: DateTime<Utc>,
    pub modified_at: DateTime<Utc>,
}

impl Default for DocumentMetadata {
    fn default() -> Self {
        let now = Utc::now();
        Self {
            title: String::new(),
            creator: "rword".to_string(),
            subject: String::new(),
            created_at: now,
            modified_at: now,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub enum Alignment {
    #[default]
    Left,
    Center,
    Right,
    Justify,
}

#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct RunProperties {
    pub font_family: Option<String>,
    pub font_size: Option<HalfPoints>,
    pub bold: bool,
    pub italic: bool,
    pub underline: bool,
    pub strikethrough: bool,
    pub color_hex: Option<String>,
}

/// Supported image formats for `DrawingML` embedding (`word/media/*`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MediaFormat {
    Png,
    Jpeg,
    Svg,
}

impl MediaFormat {
    #[must_use]
    pub const fn extension(self) -> &'static str {
        match self {
            Self::Png => "png",
            Self::Jpeg => "jpg",
            Self::Svg => "svg",
        }
    }

    #[must_use]
    pub const fn content_type(self) -> &'static str {
        match self {
            Self::Png => "image/png",
            Self::Jpeg => "image/jpeg",
            Self::Svg => "image/svg+xml",
        }
    }

    #[must_use]
    pub fn from_extension(ext: &str) -> Option<Self> {
        match ext
            .trim()
            .trim_start_matches('.')
            .to_ascii_lowercase()
            .as_str()
        {
            "png" => Some(Self::Png),
            "jpg" | "jpeg" => Some(Self::Jpeg),
            "svg" => Some(Self::Svg),
            _ => None,
        }
    }
}

/// Binary media payload stored alongside `Document` for `word/media/*` serialization.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EmbeddedMedia {
    pub rel_id: String,
    pub media_part: String,
    pub format: MediaFormat,
    pub bytes: Vec<u8>,
}

/// Bound figure payload passed to surgical `<w:sdt>` `DrawingML` image refresh (`rword_refresh_plot`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BoundImage {
    pub binding_id: String,
    pub alias: String,
    pub format: MediaFormat,
    pub bytes: Vec<u8>,
    pub width: Emu,
    pub height: Emu,
    pub alt_text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum InlineContent {
    Text(String),
    Tab,
    LineBreak,
    PageBreak,
    InlineImage {
        rel_id: String,
        width: Emu,
        height: Emu,
        alt_text: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Run {
    pub props: RunProperties,
    pub content: InlineContent,
}

impl Run {
    #[must_use]
    pub fn text(text: impl Into<String>) -> Self {
        Self {
            props: RunProperties::default(),
            content: InlineContent::Text(text.into()),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct ParagraphProperties {
    pub style_id: Option<String>,
    pub alignment: Alignment,
    pub space_before: Twips,
    pub space_after: Twips,
    pub keep_next: bool,
    pub widow_control: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Paragraph {
    pub id: Uuid,
    pub props: ParagraphProperties,
    pub runs: Vec<Run>,
}

impl Paragraph {
    #[must_use]
    pub fn from_text(text: impl Into<String>) -> Self {
        Self {
            id: Uuid::new_v4(),
            props: ParagraphProperties {
                widow_control: true,
                space_after: Twips(160),
                ..ParagraphProperties::default()
            },
            runs: vec![Run::text(text)],
        }
    }

    #[must_use]
    pub fn plain_text(&self) -> String {
        let mut out = String::new();
        for r in &self.runs {
            match &r.content {
                InlineContent::Text(t) => out.push_str(t),
                InlineContent::Tab => out.push('\t'),
                InlineContent::LineBreak => out.push('\n'),
                InlineContent::PageBreak => out.push('\x0c'),
                InlineContent::InlineImage { .. } => {}
            }
        }
        out
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TableCell {
    pub blocks: Vec<Block>,
    pub grid_span: u16,
    pub shading_hex: Option<String>,
}

impl TableCell {
    #[must_use]
    pub fn from_text(text: impl Into<String>) -> Self {
        Self {
            blocks: vec![Block::Paragraph(Paragraph::from_text(text))],
            grid_span: 1,
            shading_hex: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TableRow {
    pub cells: Vec<TableCell>,
    pub is_header: bool,
    pub cant_split: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Table {
    pub id: Uuid,
    pub style_id: Option<String>,
    pub column_widths: Vec<Twips>,
    pub rows: Vec<TableRow>,
}

/// Kind of reproducible R object bound to an OOXML Structured Document Tag (`<w:sdt>`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BindingKind {
    InlineStat,
    Table,
    Plot,
}

/// Live-linked OOXML Content Control (`<w:sdt>`) wrapping R-generated output so
/// `rword_refresh()` updates only statistical regions without touching reviewer prose.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SdtBlock {
    pub binding_id: String,
    pub alias: String,
    pub kind: BindingKind,
    pub content: Vec<Block>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum Block {
    Paragraph(Paragraph),
    Table(Table),
    Sdt(SdtBlock),
}

/// Track Changes / Comment event extracted by `rword_pull_redlines()`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RedlineKind {
    Insertion,
    Deletion,
    Comment,
    RunFormatChange,
    ParagraphFormatChange,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RedlineEvent {
    pub kind: RedlineKind,
    pub id: String,
    pub author: String,
    pub date: String,
    pub text: String,
    #[serde(default)]
    pub para_id: Option<String>,
    #[serde(default)]
    pub parent_id: Option<String>,
    #[serde(default)]
    pub resolved: Option<bool>,
    #[serde(default)]
    pub context_before: Option<String>,
    #[serde(default)]
    pub context_after: Option<String>,
}

/// Unified diff patch generated from reviewer Track Changes targeting `.qmd`/`.Rmd` source files.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RedlinePatch {
    pub source_path: String,
    pub unified_diff: String,
    pub hunks_applied: usize,
    pub unresolved_notes: Vec<String>,
}

/// Tamper-evident `GxP` / 21 CFR Part 11 provenance seal stored in `customXml/rword-provenance.xml`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ProvenanceSeal {
    #[serde(default = "default_seal_schema_version")]
    pub schema_version: u32,
    pub sealed_at_utc: String,
    pub document_xml_sha256: String,
    pub bindings_xml_sha256: Option<String>,
    #[serde(default)]
    pub part_digests: BTreeMap<String, String>,
    pub r_version: String,
    pub source_note: String,
    #[serde(default)]
    pub renv_lock_sha256: Option<String>,
    #[serde(default)]
    pub session_info_sha256: Option<String>,
}

const fn default_seal_schema_version() -> u32 {
    2
}

/// Controls which revision/PII elements `sanitize_package_with_options()` strips.
#[allow(clippy::struct_excessive_bools)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct SanitizeOptions {
    pub strip_deletions: bool,
    pub accept_insertions: bool,
    pub strip_format_changes: bool,
    pub strip_comments: bool,
    pub strip_core_props: bool,
    pub strip_hidden_text: bool,
    #[serde(default)]
    pub redact_text_pii: bool,
}

impl Default for SanitizeOptions {
    fn default() -> Self {
        Self {
            strip_deletions: true,
            accept_insertions: true,
            strip_format_changes: true,
            strip_comments: true,
            strip_core_props: true,
            strip_hidden_text: true,
            redact_text_pii: false,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct SanitizeReport {
    pub deletions_removed: usize,
    pub insertions_accepted: usize,
    pub format_changes_stripped: usize,
    pub hidden_runs_removed: usize,
    pub parts_removed: usize,
    #[serde(default)]
    pub text_redactions: usize,
    pub total_removed: usize,
}

/// Font determinism & review-readiness preflight issue.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PreflightIssue {
    pub severity: String,
    pub category: String,
    pub message: String,
    pub recommendation: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PreflightReport {
    pub ok: bool,
    pub font_substitutions: usize,
    pub unresolved_redlines: usize,
    pub unresolved_comments: usize,
    #[serde(default)]
    pub broken_refs: usize,
    #[serde(default)]
    pub missing_alt_text: usize,
    pub issues: Vec<PreflightIssue>,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct Document {
    pub metadata: DocumentMetadata,
    pub blocks: Vec<Block>,
    #[serde(default)]
    pub media: Vec<EmbeddedMedia>,
}

impl Document {
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    pub fn push_paragraph(&mut self, paragraph: Paragraph) {
        self.blocks.push(Block::Paragraph(paragraph));
    }

    pub fn push_table(&mut self, table: Table) {
        self.blocks.push(Block::Table(table));
    }

    pub fn push_sdt(&mut self, sdt: SdtBlock) {
        self.blocks.push(Block::Sdt(sdt));
    }

    #[must_use]
    pub fn paragraph_count(&self) -> usize {
        count_paragraphs(&self.blocks)
    }

    #[must_use]
    pub fn table_count(&self) -> usize {
        count_tables(&self.blocks)
    }

    #[must_use]
    pub fn binding_count(&self) -> usize {
        count_sdts(&self.blocks)
    }

    #[must_use]
    pub fn word_count(&self) -> usize {
        count_words(&self.blocks)
    }

    #[must_use]
    pub fn estimated_pages(&self) -> usize {
        let approx_lines: usize = self.blocks.iter().map(estimate_block_lines).sum();
        (approx_lines / 42).max(1)
    }
}

fn count_sdts(blocks: &[Block]) -> usize {
    blocks
        .iter()
        .map(|b| match b {
            Block::Sdt(s) => 1 + count_sdts(&s.content),
            Block::Paragraph(_) => 0,
            Block::Table(t) => t
                .rows
                .iter()
                .flat_map(|r| &r.cells)
                .map(|c| count_sdts(&c.blocks))
                .sum(),
        })
        .sum()
}

fn count_paragraphs(blocks: &[Block]) -> usize {
    blocks
        .iter()
        .map(|b| match b {
            Block::Paragraph(_) => 1,
            Block::Table(t) => t
                .rows
                .iter()
                .flat_map(|r| &r.cells)
                .map(|c| count_paragraphs(&c.blocks))
                .sum(),
            Block::Sdt(s) => count_paragraphs(&s.content),
        })
        .sum()
}

fn count_tables(blocks: &[Block]) -> usize {
    blocks
        .iter()
        .map(|b| match b {
            Block::Table(t) => {
                1 + t
                    .rows
                    .iter()
                    .flat_map(|r| &r.cells)
                    .map(|c| count_tables(&c.blocks))
                    .sum::<usize>()
            }
            Block::Paragraph(_) => 0,
            Block::Sdt(s) => count_tables(&s.content),
        })
        .sum()
}

fn count_words(blocks: &[Block]) -> usize {
    blocks
        .iter()
        .map(|b| match b {
            Block::Paragraph(p) => p.plain_text().split_whitespace().count(),
            Block::Table(t) => t
                .rows
                .iter()
                .flat_map(|r| &r.cells)
                .map(|c| count_words(&c.blocks))
                .sum(),
            Block::Sdt(s) => count_words(&s.content),
        })
        .sum()
}

fn estimate_block_lines(b: &Block) -> usize {
    match b {
        Block::Paragraph(p) => (p.plain_text().len() / 85).max(1) + 1,
        Block::Table(t) => t.rows.len().max(1) * 2 + 1,
        Block::Sdt(s) => s.content.iter().map(estimate_block_lines).sum(),
    }
}
