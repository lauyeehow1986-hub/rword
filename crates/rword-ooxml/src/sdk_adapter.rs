//! `KaiserY/ooxmlsdk` lossless `WordprocessingDocument` adapter.
//! Promoted as the default `ooxmlsdk-engine` backend in Phase 1.

#[cfg(feature = "ooxmlsdk-engine")]
use std::io::Cursor;
#[cfg(feature = "ooxmlsdk-engine")]
use std::path::Path;

#[cfg(feature = "ooxmlsdk-engine")]
use ooxmlsdk::parts::wordprocessing_document::WordprocessingDocument;
#[cfg(feature = "ooxmlsdk-engine")]
use ooxmlsdk::validator::ValidationErrorInfo;

#[cfg(feature = "ooxmlsdk-engine")]
use crate::{OoxmlError, OoxmlResult};

/// Losslessly round-trip an `OOXML` `.docx` file through `ooxmlsdk::WordprocessingDocument`.
#[cfg(feature = "ooxmlsdk-engine")]
pub fn roundtrip_via_ooxmlsdk(input_path: &Path, output_path: &Path) -> OoxmlResult<()> {
    let document = WordprocessingDocument::new_from_file(input_path)
        .map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    document
        .save_as_file(output_path)
        .map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    Ok(())
}

/// Open a `.docx` file with `WordprocessingDocument::new_from_file` and run `ooxmlsdk` validation.
///
/// Returns any schema/package validation diagnostics as formatted strings, or `OoxmlError::Sdk`
/// if the container or XML parts cannot be parsed.
#[cfg(feature = "ooxmlsdk-engine")]
pub fn validate_docx_via_ooxmlsdk(path: &Path) -> OoxmlResult<Vec<String>> {
    let mut document =
        WordprocessingDocument::new_from_file(path).map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    let errors = document
        .validate()
        .map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    Ok(errors.iter().map(format_validation_error).collect())
}

/// Validate in-memory `.docx` bytes using `WordprocessingDocument::new` and `ooxmlsdk::validator`.
///
/// Returns `OoxmlError::Sdk` if the bytes are not a valid `OOXML` package or fail schema
/// validation.
#[cfg(feature = "ooxmlsdk-engine")]
pub fn validate_docx_bytes_via_ooxmlsdk(bytes: &[u8]) -> OoxmlResult<()> {
    let mut document = WordprocessingDocument::new(Cursor::new(bytes))
        .map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    let errors = document
        .validate()
        .map_err(|e| OoxmlError::Sdk(e.to_string()))?;
    if !errors.is_empty() {
        let joined = errors
            .iter()
            .map(format_validation_error)
            .collect::<Vec<_>>()
            .join("; ");
        return Err(OoxmlError::Sdk(joined));
    }
    Ok(())
}

#[cfg(feature = "ooxmlsdk-engine")]
fn format_validation_error(err: &ValidationErrorInfo) -> String {
    match &err.part_uri {
        Some(uri) => format!("[{:?}] {uri}: {}", err.error_type, err.description),
        None => format!("[{:?}] {}", err.error_type, err.description),
    }
}
