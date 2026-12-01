pub mod error;
pub mod model;
pub mod units;

pub use error::{CoreError, CoreResult};
pub use model::{
    Alignment, BindingKind, Block, BoundImage, Document, DocumentMetadata, EmbeddedMedia,
    InlineContent, MediaFormat, Paragraph, ParagraphProperties, PreflightIssue, PreflightReport,
    ProvenanceSeal, RedlineEvent, RedlineKind, RedlinePatch, Run, RunProperties, SanitizeOptions,
    SanitizeReport, SdtBlock, Table, TableCell, TableRow,
};
pub use units::{EighthPoints, Emu, HalfPoints, Twips};
