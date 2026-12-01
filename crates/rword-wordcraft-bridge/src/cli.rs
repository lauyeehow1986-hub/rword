use std::ffi::OsString;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::process::Command;

use serde::{Deserialize, Serialize};

use crate::{BridgeError, BridgeResult};

/// PDF export conformance profile for `wordcraft-cli`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum PdfProfile {
    #[default]
    Standard,
    PdfA,
    PdfUa,
}

impl PdfProfile {
    /// CLI `--profile` value passed to `wordcraft-cli`.
    #[must_use]
    pub const fn cli_profile_flag(self) -> &'static str {
        match self {
            Self::Standard => "standard",
            Self::PdfA => "pdf-a",
            Self::PdfUa => "pdf-ua",
        }
    }

    /// Corresponding `ExportFormat` variant for this PDF profile.
    #[must_use]
    pub const fn as_export_format(self) -> ExportFormat {
        match self {
            Self::Standard => ExportFormat::Pdf,
            Self::PdfA => ExportFormat::PdfA,
            Self::PdfUa => ExportFormat::PdfUa,
        }
    }
}

/// Target document output format supported by `wordcraft-cli`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ExportFormat {
    Pdf,
    PdfA,
    PdfUa,
    Docx,
    Odt,
    Rtf,
    Html,
    Markdown,
    Tex,
}

impl ExportFormat {
    /// Canonical lowercase file extension without leading dot.
    #[must_use]
    pub const fn extension(self) -> &'static str {
        match self {
            Self::Pdf | Self::PdfA | Self::PdfUa => "pdf",
            Self::Docx => "docx",
            Self::Odt => "odt",
            Self::Rtf => "rtf",
            Self::Html => "html",
            Self::Markdown => "md",
            Self::Tex => "tex",
        }
    }

    /// CLI `--format` flag passed to `wordcraft-cli`.
    #[must_use]
    pub const fn cli_format_flag(self) -> &'static str {
        match self {
            Self::Pdf => "pdf",
            Self::PdfA => "pdf-a",
            Self::PdfUa => "pdf-ua",
            Self::Docx => "docx",
            Self::Odt => "odt",
            Self::Rtf => "rtf",
            Self::Html => "html",
            Self::Markdown => "markdown",
            Self::Tex => "tex",
        }
    }
}

/// Headless batch runner wrapping the `wordcraft-cli` binary.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WordCraftCli {
    pub binary: PathBuf,
}

impl Default for WordCraftCli {
    fn default() -> Self {
        Self::new()
    }
}

impl WordCraftCli {
    #[must_use]
    pub fn new() -> Self {
        Self {
            binary: PathBuf::from("wordcraft-cli"),
        }
    }

    #[must_use]
    pub fn with_binary(path: impl Into<PathBuf>) -> Self {
        Self {
            binary: path.into(),
        }
    }

    /// Build arguments for `wordcraft-cli convert <in> <out>` PDF export.
    ///
    /// `wordcraft-cli 0.19.1` infers the output format from `<out>`'s extension and
    /// retains `PdfProfile` for forward compatibility if profile flags are exposed.
    #[must_use]
    pub fn build_export_pdf_args(
        input: &Path,
        output: &Path,
        _profile: PdfProfile,
    ) -> Vec<OsString> {
        vec![
            OsString::from("convert"),
            input.as_os_str().to_os_string(),
            output.as_os_str().to_os_string(),
        ]
    }

    #[must_use]
    pub fn build_recalculate_args(input: &Path, output: &Path) -> Vec<OsString> {
        vec![
            OsString::from("convert"),
            input.as_os_str().to_os_string(),
            output.as_os_str().to_os_string(),
            OsString::from("--update-fields"),
        ]
    }

    /// Build arguments for `wordcraft-cli convert <in> <out>`.
    ///
    /// Format is inferred from `<out>`'s extension (`--format` in `wordcraft-cli`
    /// only selects `wordml2003|flatopc` when exporting `.xml`).
    #[must_use]
    pub fn build_convert_args(input: &Path, output: &Path, _format: ExportFormat) -> Vec<OsString> {
        vec![
            OsString::from("convert"),
            input.as_os_str().to_os_string(),
            output.as_os_str().to_os_string(),
        ]
    }

    fn run(&self, args: &[OsString]) -> BridgeResult<String> {
        let output = Command::new(&self.binary)
            .args(args)
            .output()
            .map_err(|err| {
                if err.kind() == ErrorKind::NotFound {
                    BridgeError::CliNotFound(self.binary.display().to_string())
                } else {
                    BridgeError::Io(err)
                }
            })?;

        if !output.status.success() {
            return Err(BridgeError::CliFailed {
                code: output.status.code(),
                stderr: String::from_utf8_lossy(&output.stderr).trim().to_owned(),
            });
        }

        Ok(String::from_utf8_lossy(&output.stdout).trim().to_owned())
    }

    #[must_use]
    pub fn is_available(&self) -> bool {
        self.version().is_ok()
    }

    pub fn version(&self) -> BridgeResult<String> {
        self.run(&[OsString::from("--version")])
    }

    pub fn export_pdf(&self, input: &Path, output: &Path, profile: PdfProfile) -> BridgeResult<()> {
        let args = Self::build_export_pdf_args(input, output, profile);
        self.run(&args).map(|_| ())
    }

    pub fn recalculate_fields(&self, input: &Path, output: &Path) -> BridgeResult<()> {
        let args = Self::build_recalculate_args(input, output);
        self.run(&args).map(|_| ())
    }

    pub fn convert(&self, input: &Path, output: &Path, format: ExportFormat) -> BridgeResult<()> {
        let args = Self::build_convert_args(input, output, format);
        self.run(&args).map(|_| ())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_binary_returns_cli_not_found() {
        let cli = WordCraftCli::with_binary("nonexistent-wordcraft-cli-binary-99999");
        assert!(!cli.is_available());

        let err = cli
            .version()
            .expect_err("missing binary must fail with CliNotFound");
        match err {
            BridgeError::CliNotFound(bin) => {
                assert!(bin.contains("nonexistent-wordcraft-cli-binary-99999"));
            }
            other => panic!("expected CliNotFound, got {other:?}"),
        }

        let err = cli
            .export_pdf(Path::new("in.docx"), Path::new("out.pdf"), PdfProfile::PdfA)
            .expect_err("export_pdf must fail with CliNotFound");
        assert!(matches!(err, BridgeError::CliNotFound(_)));
    }

    #[test]
    fn pdf_profile_and_export_format_argument_builders() {
        assert_eq!(PdfProfile::Standard.cli_profile_flag(), "standard");
        assert_eq!(PdfProfile::PdfA.cli_profile_flag(), "pdf-a");
        assert_eq!(PdfProfile::PdfUa.cli_profile_flag(), "pdf-ua");

        assert_eq!(ExportFormat::Pdf.extension(), "pdf");
        assert_eq!(ExportFormat::PdfA.extension(), "pdf");
        assert_eq!(ExportFormat::PdfUa.extension(), "pdf");
        assert_eq!(ExportFormat::Docx.extension(), "docx");
        assert_eq!(ExportFormat::Odt.extension(), "odt");
        assert_eq!(ExportFormat::Rtf.extension(), "rtf");
        assert_eq!(ExportFormat::Html.extension(), "html");
        assert_eq!(ExportFormat::Markdown.extension(), "md");
        assert_eq!(ExportFormat::Tex.extension(), "tex");

        assert_eq!(ExportFormat::Pdf.cli_format_flag(), "pdf");
        assert_eq!(ExportFormat::PdfA.cli_format_flag(), "pdf-a");
        assert_eq!(ExportFormat::PdfUa.cli_format_flag(), "pdf-ua");
        assert_eq!(ExportFormat::Docx.cli_format_flag(), "docx");
        assert_eq!(ExportFormat::Odt.cli_format_flag(), "odt");
        assert_eq!(ExportFormat::Rtf.cli_format_flag(), "rtf");
        assert_eq!(ExportFormat::Html.cli_format_flag(), "html");
        assert_eq!(ExportFormat::Markdown.cli_format_flag(), "markdown");
        assert_eq!(ExportFormat::Tex.cli_format_flag(), "tex");

        let pdf_args = WordCraftCli::build_export_pdf_args(
            Path::new("report.docx"),
            Path::new("report.pdf"),
            PdfProfile::PdfUa,
        );
        assert_eq!(
            pdf_args,
            vec![
                OsString::from("convert"),
                OsString::from("report.docx"),
                OsString::from("report.pdf"),
            ]
        );

        let convert_args = WordCraftCli::build_convert_args(
            Path::new("report.docx"),
            Path::new("report.md"),
            ExportFormat::Markdown,
        );
        assert_eq!(
            convert_args,
            vec![
                OsString::from("convert"),
                OsString::from("report.docx"),
                OsString::from("report.md"),
            ]
        );

        let recalc_args =
            WordCraftCli::build_recalculate_args(Path::new("raw.docx"), Path::new("updated.docx"));
        assert_eq!(
            recalc_args,
            vec![
                OsString::from("convert"),
                OsString::from("raw.docx"),
                OsString::from("updated.docx"),
                OsString::from("--update-fields"),
            ]
        );
    }
}
