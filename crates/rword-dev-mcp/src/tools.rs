use rmcp::handler::server::router::tool::ToolRouter;
use rmcp::handler::server::wrapper::Parameters;
use rmcp::model::{CallToolResult, Content, Implementation, ServerCapabilities, ServerInfo};
use rmcp::{ErrorData as McpError, ServerHandler, tool, tool_handler, tool_router};
use schemars::JsonSchema;
use serde::Deserialize;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Instant;

#[derive(Debug, Clone)]
pub struct RwordDevServer {
    workspace_root: PathBuf,
    tool_router: ToolRouter<Self>,
}

#[derive(Debug, Deserialize, JsonSchema)]
pub struct InspectDocxParams {
    pub path: String,
    pub part: Option<String>,
}

#[derive(Debug, Deserialize, JsonSchema)]
pub struct DocxPathParams {
    pub path: String,
}

#[derive(Debug, Deserialize, JsonSchema)]
pub struct ScanCorpusParams {
    /// Directory containing .docx files to scan in parallel via rayon.
    pub directory: String,
    /// Optional regex pattern to count across all documents.
    pub pattern: Option<String>,
}

#[derive(Debug, Deserialize, JsonSchema)]
pub struct ProbeWordCraftParams {
    #[serde(default = "default_port")]
    pub port: u16,
    #[serde(default)]
    pub live_ping: bool,
    pub control_key: Option<String>,
}

const fn default_port() -> u16 {
    7981
}

#[derive(Debug, Deserialize, JsonSchema)]
pub struct CargoGateParams {
    pub checks: Vec<String>,
}

#[derive(Debug, Deserialize, JsonSchema)]
pub struct RCmdCheckParams {
    #[serde(default)]
    pub as_cran: bool,
}

#[derive(Debug, Deserialize, JsonSchema)]
pub struct ScriptPathParams {
    /// Path to an .R script (or .docx with embedded customXml/rword-sourcemap.xml).
    pub path: String,
}

#[derive(Debug, Deserialize, JsonSchema)]
pub struct DiffDocxLayoutParams {
    pub path: String,
    pub compare_path: Option<String>,
    pub reference_png: Option<String>,
    pub candidate_png: Option<String>,
    #[serde(default = "default_dpi")]
    pub dpi: u32,
}

const fn default_dpi() -> u32 {
    150
}

#[tool_router]
impl RwordDevServer {
    #[must_use]
    pub fn new(workspace_root: PathBuf) -> Self {
        Self {
            workspace_root,
            tool_router: Self::tool_router(),
        }
    }

    fn resolve(&self, p: &str) -> PathBuf {
        let candidate = Path::new(p);
        if candidate.is_absolute() {
            candidate.to_path_buf()
        } else {
            self.workspace_root.join(candidate)
        }
    }

    #[tool(
        description = "Parse task.md and return completion counts per phase for Antigravity Orchestrator Neon."
    )]
    async fn parse_task_progress(&self) -> Result<CallToolResult, McpError> {
        let task_path = self.workspace_root.join("task.md");
        let content = std::fs::read_to_string(&task_path)
            .map_err(|e| McpError::internal_error(format!("Failed to read task.md: {e}"), None))?;

        let mut total = 0usize;
        let mut done = 0usize;
        let mut phases = Vec::new();
        let mut current_phase = String::from("Overview");
        let mut p_total = 0usize;
        let mut p_done = 0usize;

        for line in content.lines() {
            if let Some(heading) = line.strip_prefix("## ") {
                if p_total > 0 {
                    phases.push(format!("{current_phase}: {p_done}/{p_total}"));
                }
                current_phase = heading.trim().to_string();
                p_total = 0;
                p_done = 0;
            } else if line.trim_start().starts_with("- [x]") {
                total += 1;
                done += 1;
                p_total += 1;
                p_done += 1;
            } else if line.trim_start().starts_with("- [ ]") {
                total += 1;
                p_total += 1;
            }
        }
        if p_total > 0 {
            phases.push(format!("{current_phase}: {p_done}/{p_total}"));
        }

        let summary = format!(
            "Overall progress: {done}/{total} tasks complete\n{}",
            phases.join("\n")
        );
        Ok(CallToolResult::success(vec![Content::text(summary)]))
    }

    #[tool(description = "Inspect ZIP parts or dump a specific XML part from a .docx file.")]
    async fn inspect_docx_xml(
        &self,
        Parameters(params): Parameters<InspectDocxParams>,
    ) -> Result<CallToolResult, McpError> {
        let full_path = self.resolve(&params.path);
        let pkg = match rword_ooxml::read_package(&full_path) {
            Ok(p) => p,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Failed to open {}: {e}",
                    full_path.display()
                ))]));
            }
        };

        if let Some(part) = params.part {
            match pkg.get_utf8(&part) {
                Some(xml) => Ok(CallToolResult::success(vec![Content::text(xml)])),
                None => Ok(CallToolResult::error(vec![Content::text(format!(
                    "Part '{part}' not found or non-UTF8"
                ))])),
            }
        } else {
            let listing = pkg
                .parts
                .iter()
                .map(|(k, v)| format!("{k} ({} bytes)", v.len()))
                .collect::<Vec<_>>()
                .join("\n");
            Ok(CallToolResult::success(vec![Content::text(listing)]))
        }
    }

    #[tool(
        description = "Verify lossless OOXML parse -> serialize -> re-parse round-trip invariants on a .docx file."
    )]
    async fn verify_ooxml_roundtrip(
        &self,
        Parameters(params): Parameters<DocxPathParams>,
    ) -> Result<CallToolResult, McpError> {
        let full_path = self.resolve(&params.path);
        let (doc1, pkg1) = match rword_ooxml::read_docx(&full_path) {
            Ok(res) => res,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Initial read_docx failed: {e}"
                ))]));
            }
        };
        let tmp = tempfile::NamedTempFile::new()
            .map_err(|e| McpError::internal_error(e.to_string(), None))?;
        if let Err(e) = rword_ooxml::write_docx(&doc1, Some(&pkg1), tmp.path()) {
            return Ok(CallToolResult::error(vec![Content::text(format!(
                "write_docx failed: {e}"
            ))]));
        }
        let (doc2, pkg2) = match rword_ooxml::read_docx(tmp.path()) {
            Ok(res) => res,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Re-parse failed: {e}"
                ))]));
            }
        };

        let sdk_tmp = tempfile::NamedTempFile::new()
            .map_err(|e| McpError::internal_error(e.to_string(), None))?;
        if let Err(e) = rword_ooxml::sdk_adapter::roundtrip_via_ooxmlsdk(&full_path, sdk_tmp.path())
        {
            return Ok(CallToolResult::error(vec![Content::text(format!(
                "ooxmlsdk roundtrip failed: {e}"
            ))]));
        }
        let (doc_sdk, pkg_sdk) = match rword_ooxml::read_docx(sdk_tmp.path()) {
            Ok(res) => res,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "ooxmlsdk re-parse failed: {e}"
                ))]));
            }
        };

        let canonical_parts_1 = non_empty_opc_part_count(&pkg1);
        let canonical_parts_sdk = non_empty_opc_part_count(&pkg_sdk);
        let omitted_empty_rels: Vec<&str> = pkg1
            .parts
            .iter()
            .filter(|(name, bytes)| {
                !pkg_sdk.parts.contains_key(*name) && is_empty_rels_part(name, bytes)
            })
            .map(|(name, _)| name.as_str())
            .collect();

        let ok = doc1.paragraph_count() == doc2.paragraph_count()
            && doc1.table_count() == doc2.table_count()
            && doc1.binding_count() == doc2.binding_count()
            && doc1.word_count() == doc2.word_count()
            && pkg1.parts.len() == pkg2.parts.len()
            && doc1.paragraph_count() == doc_sdk.paragraph_count()
            && doc1.table_count() == doc_sdk.table_count()
            && doc1.binding_count() == doc_sdk.binding_count()
            && doc1.word_count() == doc_sdk.word_count()
            && doc1.blocks.len() == doc_sdk.blocks.len()
            && canonical_parts_1 == canonical_parts_sdk;

        let mut report = format!(
            "Round-trip status: {}\nParagraphs: {} -> {} (ooxmlsdk: {})\nTables: {} -> {} (ooxmlsdk: {})\nBindings(<w:sdt>): {} -> {} (ooxmlsdk: {})\nWords: {} -> {} (ooxmlsdk: {})\nOPC parts: {} -> {} (ooxmlsdk: {}; non-empty canonical: {} vs {})",
            if ok { "PASS" } else { "MISMATCH" },
            doc1.paragraph_count(),
            doc2.paragraph_count(),
            doc_sdk.paragraph_count(),
            doc1.table_count(),
            doc2.table_count(),
            doc_sdk.table_count(),
            doc1.binding_count(),
            doc2.binding_count(),
            doc_sdk.binding_count(),
            doc1.word_count(),
            doc2.word_count(),
            doc_sdk.word_count(),
            pkg1.parts.len(),
            pkg2.parts.len(),
            pkg_sdk.parts.len(),
            canonical_parts_1,
            canonical_parts_sdk
        );
        if pkg1.parts.len() != pkg_sdk.parts.len() && !omitted_empty_rels.is_empty() {
            use std::fmt::Write as _;
            let _ = write!(
                report,
                "\nNote: ooxmlsdk omitted empty .rels part(s): {}",
                omitted_empty_rels.join(", ")
            );
        }
        if ok {
            Ok(CallToolResult::success(vec![Content::text(report)]))
        } else {
            Ok(CallToolResult::error(vec![Content::text(report)]))
        }
    }

    #[tool(
        description = "Extract Track Changes (<w:ins>, <w:del>), margin comments, and font-metric preflight diagnostics from a .docx file."
    )]
    async fn extract_redlines_report(
        &self,
        Parameters(params): Parameters<DocxPathParams>,
    ) -> Result<CallToolResult, McpError> {
        let full_path = self.resolve(&params.path);
        let pkg = match rword_ooxml::read_package(&full_path) {
            Ok(p) => p,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Failed to open {}: {e}",
                    full_path.display()
                ))]));
            }
        };
        let redlines = match rword_ooxml::extract_redlines(&pkg) {
            Ok(r) => r,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Redline extraction error: {e}"
                ))]));
            }
        };
        let preflight = match rword_ooxml::preflight_package(&pkg) {
            Ok(p) => p,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Preflight error: {e}"
                ))]));
            }
        };
        let payload = serde_json::json!({
            "redlines": redlines,
            "preflight": preflight
        });
        let text = serde_json::to_string_pretty(&payload)
            .map_err(|e| McpError::internal_error(e.to_string(), None))?;
        Ok(CallToolResult::success(vec![Content::text(text)]))
    }

    #[tool(
        description = "Scan all .docx files in a directory in parallel using rayon + regex and report throughput metrics."
    )]
    async fn scan_corpus_benchmark(
        &self,
        Parameters(params): Parameters<ScanCorpusParams>,
    ) -> Result<CallToolResult, McpError> {
        let dir = self.resolve(&params.directory);
        let entries = match std::fs::read_dir(&dir) {
            Ok(e) => e,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Cannot read directory {}: {e}",
                    dir.display()
                ))]));
            }
        };
        let mut docx_paths = Vec::new();
        for entry in entries.flatten() {
            let p = entry.path();
            if p.extension()
                .is_some_and(|ext| ext.eq_ignore_ascii_case("docx"))
            {
                docx_paths.push(p);
            }
        }
        let start = Instant::now();
        let opts = rword_analytics::CorpusScanOptions {
            pattern: params.pattern.clone(),
            ..Default::default()
        };
        let bundle = match rword_analytics::scan_corpus_columnar(&docx_paths, &opts) {
            Ok(b) => b,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(e.to_string())]));
            }
        };
        let elapsed_ms = start.elapsed().as_secs_f64() * 1000.0;
        let payload = serde_json::json!({
            "directory": dir,
            "files_scanned": bundle.rows.len(),
            "elapsed_ms": elapsed_ms,
            "summary_rows": bundle.summary_table.n_rows,
            "summary_schema": bundle.summary_table.schema,
            "tables_extracted": bundle.tables.len(),
            "redlines_extracted": bundle.redlines.len(),
            "bindings_extracted": bundle.bindings.len(),
            "regex_matches_count": bundle.regex_matches.len(),
            "rows": bundle.rows
        });
        let text = serde_json::to_string_pretty(&payload)
            .map_err(|e| McpError::internal_error(e.to_string(), None))?;
        Ok(CallToolResult::success(vec![Content::text(text)]))
    }

    #[tool(
        description = "Check whether WordCraft and wordcraft-cli binaries are installed and optionally ping a live --control port."
    )]
    async fn probe_wordcraft_sidecar(
        &self,
        Parameters(params): Parameters<ProbeWordCraftParams>,
    ) -> Result<CallToolResult, McpError> {
        let wc_ver = Command::new("wordcraft")
            .arg("--version")
            .output()
            .ok()
            .filter(|o| o.status.success())
            .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string());

        let cli_ver = Command::new("wordcraft-cli")
            .arg("--version")
            .output()
            .ok()
            .filter(|o| o.status.success())
            .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string());

        let live_status = if params.live_ping {
            let mut session = rword_wordcraft_bridge::WordCraftSession::localhost(
                params.port,
                params.control_key,
            );
            match session.send(rword_wordcraft_bridge::ControlRequest::inspect_document(1)) {
                Ok(val) => format!("LIVE OK on 127.0.0.1:{} -> {val}", params.port),
                Err(e) => format!("NOT REACHABLE on 127.0.0.1:{}: {e}", params.port),
            }
        } else {
            "Live ping skipped (pass live_ping=true when wordcraft --control is running)."
                .to_string()
        };

        let report = format!(
            "wordcraft GUI binary: {}\nwordcraft-cli binary: {}\nControl channel: {live_status}",
            wc_ver.unwrap_or_else(|| "NOT FOUND on PATH (run scripts/install-wordcraft.sh)".into()),
            cli_ver.unwrap_or_else(|| "NOT FOUND on PATH".into()),
        );
        Ok(CallToolResult::success(vec![Content::text(report)]))
    }

    #[tool(
        description = "Run Cargo verification gates (fmt, clippy, test, deny) across the workspace."
    )]
    async fn run_cargo_gate(
        &self,
        Parameters(params): Parameters<CargoGateParams>,
    ) -> Result<CallToolResult, McpError> {
        let mut logs = Vec::new();
        let mut all_ok = true;

        for check in &params.checks {
            let args: Vec<&str> = match check.as_str() {
                "fmt" => vec!["fmt", "--all", "--", "--check"],
                "clippy" => vec![
                    "clippy",
                    "--workspace",
                    "--all-targets",
                    "--",
                    "-D",
                    "warnings",
                ],
                "test" => vec!["test", "--workspace"],
                "deny" => vec!["deny", "check"],
                other => {
                    all_ok = false;
                    logs.push(format!("[UNKNOWN CHECK] {other}"));
                    continue;
                }
            };
            let output = Command::new("cargo")
                .args(&args)
                .current_dir(&self.workspace_root)
                .output();
            match output {
                Ok(out) => {
                    let status = out.status.success();
                    if !status {
                        all_ok = false;
                    }
                    logs.push(format!(
                        "=== cargo {} [{}] ===\n{}{}",
                        args.join(" "),
                        if status { "PASS" } else { "FAIL" },
                        String::from_utf8_lossy(&out.stdout),
                        String::from_utf8_lossy(&out.stderr)
                    ));
                }
                Err(e) => {
                    all_ok = false;
                    logs.push(format!(
                        "=== cargo {} [SPAWN ERROR] ===\n{e}",
                        args.join(" ")
                    ));
                }
            }
        }

        let body = logs.join("\n");
        if all_ok {
            Ok(CallToolResult::success(vec![Content::text(body)]))
        } else {
            Ok(CallToolResult::error(vec![Content::text(body)]))
        }
    }

    #[tool(description = "Run R CMD check on r-pkg/ (optionally with --as-cran).")]
    async fn run_r_cmd_check(
        &self,
        Parameters(params): Parameters<RCmdCheckParams>,
    ) -> Result<CallToolResult, McpError> {
        let tmp = tempfile::TempDir::new()
            .map_err(|e| McpError::internal_error(format!("TempDir failed: {e}"), None))?;
        let staged_crates = tmp.path().join("crates");
        let staged_rpkg = tmp.path().join("r-pkg");
        let check_out = tmp.path().join("check_out");
        std::fs::create_dir_all(&check_out)
            .map_err(|e| McpError::internal_error(format!("mkdir failed: {e}"), None))?;

        copy_dir_filtered(&self.workspace_root.join("crates"), &staged_crates, true)
            .map_err(|e| McpError::internal_error(format!("Stage crates failed: {e}"), None))?;
        copy_dir_filtered(&self.workspace_root.join("r-pkg"), &staged_rpkg, false)
            .map_err(|e| McpError::internal_error(format!("Stage r-pkg failed: {e}"), None))?;
        for root_file in ["Cargo.toml", "Cargo.lock"] {
            let src_file = self.workspace_root.join(root_file);
            if src_file.exists() {
                let _ = std::fs::copy(&src_file, tmp.path().join(root_file));
            }
        }

        // Rewrite relative workspace crate paths in staged rust/Cargo.toml so unpacked tarball
        // builds inside R CMD check still resolve the temporary staged crates/.
        let staged_cargo = staged_rpkg.join("src").join("rust").join("Cargo.toml");
        if let Ok(cargo_toml) = std::fs::read_to_string(&staged_cargo) {
            let crates_fwd = staged_crates.to_string_lossy().replace('\\', "/");
            let updated_toml =
                cargo_toml.replace("\"../../../crates/", &format!("\"{crates_fwd}/"));
            std::fs::write(&staged_cargo, updated_toml).map_err(|e| {
                McpError::internal_error(format!("Rewrite Cargo.toml failed: {e}"), None)
            })?;
        }

        let staged_rpkg_str = staged_rpkg.to_string_lossy().to_string();
        let build_args = ["CMD", "build", "--no-manual", &staged_rpkg_str];
        let build_out = match Command::new("R")
            .args(build_args)
            .env("CARGO_BUILD_JOBS", "2")
            .current_dir(tmp.path())
            .output()
        {
            Ok(out) => out,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Failed to invoke R CMD build: {e}"
                ))]));
            }
        };
        if !build_out.status.success() {
            let msg = format!(
                "R {} [FAIL]\n{}{}",
                build_args.join(" "),
                String::from_utf8_lossy(&build_out.stdout),
                String::from_utf8_lossy(&build_out.stderr)
            );
            return Ok(CallToolResult::error(vec![Content::text(msg)]));
        }

        let tarball = std::fs::read_dir(tmp.path())
            .map_err(|e| McpError::internal_error(format!("Read tmp dir failed: {e}"), None))?
            .filter_map(Result::ok)
            .map(|e| e.path())
            .find(|p| {
                p.file_name()
                    .and_then(|n| n.to_str())
                    .is_some_and(|n| n.starts_with("rword_") && n.ends_with(".tar.gz"))
            })
            .ok_or_else(|| {
                McpError::internal_error(
                    "R CMD build did not produce an rword_*.tar.gz tarball",
                    None,
                )
            })?;

        let check_out_str = check_out.to_string_lossy().to_string();
        let tarball_str = tarball.to_string_lossy().to_string();
        let mut args = vec!["CMD", "check", "--no-manual", "-o", &check_out_str];
        if params.as_cran {
            args.push("--as-cran");
        }
        args.push(&tarball_str);

        match Command::new("R")
            .args(&args)
            .env("CARGO_BUILD_JOBS", "2")
            .current_dir(tmp.path())
            .output()
        {
            Ok(out) => {
                let mut text = format!(
                    "R {} [{}]\n{}{}",
                    args.join(" "),
                    if out.status.success() { "PASS" } else { "FAIL" },
                    String::from_utf8_lossy(&out.stdout),
                    String::from_utf8_lossy(&out.stderr)
                );
                if !out.status.success() {
                    let install_log = ["rword.Rcheck", "r-pkg.Rcheck"]
                        .iter()
                        .map(|d| check_out.join(d).join("00install.out"))
                        .find(|p| p.exists());
                    if let Some(log_path) = install_log
                        && let Ok(log_txt) = std::fs::read_to_string(log_path)
                    {
                        text.push_str("\n=== 00install.out ===\n");
                        text.push_str(&log_txt);
                    }
                }
                if out.status.success() {
                    Ok(CallToolResult::success(vec![Content::text(text)]))
                } else {
                    Ok(CallToolResult::error(vec![Content::text(text)]))
                }
            }
            Err(e) => Ok(CallToolResult::error(vec![Content::text(format!(
                "Failed to invoke R: {e}"
            ))])),
        }
    }

    #[tool(
        description = "Inspect bidirectional source-map bindings from an .R script (via tree-sitter-r) or from customXml/rword-sourcemap.xml inside a .docx."
    )]
    async fn inspect_sourcemap(
        &self,
        Parameters(params): Parameters<ScriptPathParams>,
    ) -> Result<CallToolResult, McpError> {
        let full_path = self.resolve(&params.path);
        if full_path
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case("docx"))
        {
            let pkg = match rword_ooxml::read_package(&full_path) {
                Ok(p) => p,
                Err(e) => {
                    return Ok(CallToolResult::error(vec![Content::text(format!(
                        "Failed to open docx: {e}"
                    ))]));
                }
            };
            return match rword_ooxml::read_sourcemap_json(&pkg) {
                Ok(json) => Ok(CallToolResult::success(vec![Content::text(json)])),
                Err(e) => Ok(CallToolResult::error(vec![Content::text(format!(
                    "No sourcemap in docx: {e}"
                ))])),
            };
        }

        let src = match std::fs::read_to_string(&full_path) {
            Ok(s) => s,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Failed to read script {}: {e}",
                    full_path.display()
                ))]));
            }
        };
        match rword_sync::index_r_script(&params.path, &src, 0) {
            Ok(sm) => {
                let text = serde_json::to_string_pretty(&sm)
                    .map_err(|e| McpError::internal_error(e.to_string(), None))?;
                Ok(CallToolResult::success(vec![Content::text(text)]))
            }
            Err(e) => Ok(CallToolResult::error(vec![Content::text(format!(
                "tree-sitter-r index failed: {e}"
            ))])),
        }
    }

    #[tool(
        description = "Dry-run bidirectional AST lens verification (forward dirty diff, reverse presentation patch, computed_locked guardrail, and sync_epoch echo-guard) on an .R script without modifying disk."
    )]
    async fn verify_bidirectional_sync(
        &self,
        Parameters(params): Parameters<ScriptPathParams>,
    ) -> Result<CallToolResult, McpError> {
        let full_path = self.resolve(&params.path);
        let src = match std::fs::read_to_string(&full_path) {
            Ok(s) => s,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Failed to read script {}: {e}",
                    full_path.display()
                ))]));
            }
        };
        let sm = match rword_sync::index_r_script(&params.path, &src, 0) {
            Ok(s) => s,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Failed to parse R script: {e}"
                ))]));
            }
        };

        let mut guard = rword_sync::SyncEpochGuard::new();
        let checks = run_sync_lens_checks(&params.path, &src, &sm, &mut guard);
        let all_ok = checks.iter().all(|c| c["ok"] == true);

        let report = serde_json::json!({
            "script": params.path,
            "indexed_bindings": sm.entries.len(),
            "all_ok": all_ok,
            "lens_checks": checks,
            "final_sync_epoch": guard.current_epoch(),
        });
        let text = serde_json::to_string_pretty(&report)
            .map_err(|e| McpError::internal_error(e.to_string(), None))?;
        Ok(CallToolResult::success(vec![Content::text(text)]))
    }

    #[tool(
        description = "Inspect document metrics, probe PDF/PNG oracles (wordcraft-cli, soffice, pdftoppm, Ghostscript), and compute perceptual SSIM/DSSIM layout diffs."
    )]
    async fn diff_docx_layout(
        &self,
        Parameters(params): Parameters<DiffDocxLayoutParams>,
    ) -> Result<CallToolResult, McpError> {
        let full_path = self.resolve(&params.path);
        let (doc, _) = match rword_ooxml::read_docx(&full_path) {
            Ok(r) => r,
            Err(e) => {
                return Ok(CallToolResult::error(vec![Content::text(format!(
                    "Failed to read docx: {e}"
                ))]));
            }
        };

        let doc_stats = serde_json::json!({
            "paragraphs": doc.paragraph_count(),
            "tables": doc.table_count(),
            "bindings": doc.binding_count(),
            "words": doc.word_count(),
            "est_pages": doc.estimated_pages(),
        });

        let wc_cli = rword_wordcraft_bridge::cli::WordCraftCli::new();
        let wc_ver = wc_cli.version().ok();
        let soffice_ver = probe_binary_version("soffice", "--version");
        let pdftoppm_ver = probe_binary_version("pdftoppm", "-v");
        let gs_ver = crate::visual_diff::find_ghostscript_binary()
            .and_then(|bin| probe_binary_version(bin, "--version"));

        let oracles = serde_json::json!({
            "wordcraft_cli": wc_ver.as_deref().unwrap_or("not installed"),
            "soffice": soffice_ver.as_deref().unwrap_or("not installed"),
            "pdftoppm": pdftoppm_ver.as_deref().unwrap_or("not installed"),
            "ghostscript": gs_ver.as_deref().unwrap_or("not installed"),
        });

        let payload = match (
            params.reference_png.as_deref(),
            params.candidate_png.as_deref(),
        ) {
            (Some(ref_png), Some(cand_png)) => {
                match crate::visual_diff::compute_png_ssim_dssim(
                    &self.resolve(ref_png),
                    &self.resolve(cand_png),
                ) {
                    Ok(metric) => serde_json::json!({
                        "path": params.path,
                        "doc_stats": doc_stats,
                        "oracles": oracles,
                        "oracle_status": "ok",
                        "mode": "direct_png_pair",
                        "diff": metric,
                    }),
                    Err(e) => {
                        return Ok(CallToolResult::error(vec![Content::text(format!(
                            "PNG SSIM/DSSIM failed: {e}"
                        ))]));
                    }
                }
            }
            (Some(_), None) | (None, Some(_)) => {
                return Ok(CallToolResult::error(vec![Content::text(
                    "Both reference_png and candidate_png must be provided together.",
                )]));
            }
            (None, None) => {
                match self.run_oracle_pdf_diff(
                    &full_path,
                    &params,
                    &wc_cli,
                    wc_ver.is_some(),
                    soffice_ver.is_some(),
                    &doc_stats,
                    &oracles,
                ) {
                    Ok(val) => val,
                    Err(err_msg) => {
                        return Ok(CallToolResult::error(vec![Content::text(err_msg)]));
                    }
                }
            }
        };

        let text = serde_json::to_string_pretty(&payload)
            .map_err(|e| McpError::internal_error(e.to_string(), None))?;
        Ok(CallToolResult::success(vec![Content::text(text)]))
    }
}

impl RwordDevServer {
    #[allow(clippy::too_many_arguments)]
    fn run_oracle_pdf_diff(
        &self,
        full_path: &Path,
        params: &DiffDocxLayoutParams,
        wc_cli: &rword_wordcraft_bridge::cli::WordCraftCli,
        has_wc: bool,
        has_soffice: bool,
        doc_stats: &serde_json::Value,
        oracles: &serde_json::Value,
    ) -> Result<serde_json::Value, String> {
        if !has_wc && !has_soffice {
            return Ok(skipped_oracle_json(
                &params.path,
                doc_stats,
                oracles,
                "Neither wordcraft-cli nor soffice is installed on PATH",
            ));
        }

        if !crate::visual_diff::has_pdf_rasterizer() {
            return Ok(skipped_oracle_json(
                &params.path,
                doc_stats,
                oracles,
                "No PDF rasterizer (pdftoppm, gswin64c, or gs) is installed on PATH",
            ));
        }

        let tmp = tempfile::TempDir::new().map_err(|e| format!("TempDir failed: {e}"))?;
        if let Some(cmp_rel) = params.compare_path.as_deref() {
            let cmp_path = self.resolve(cmp_rel);
            return diff_docx_pair_pdf(
                full_path,
                &cmp_path,
                params,
                cmp_rel,
                wc_cli,
                has_wc,
                doc_stats,
                oracles,
                tmp.path(),
            );
        }

        if has_wc && has_soffice {
            return diff_cross_oracle_pdf(
                full_path,
                params,
                wc_cli,
                doc_stats,
                oracles,
                tmp.path(),
            );
        }

        Ok(skipped_oracle_json(
            &params.path,
            doc_stats,
            oracles,
            "Cross-oracle comparison requires both wordcraft-cli and soffice when compare_path is omitted",
        ))
    }
}

fn skipped_oracle_json(
    path: &str,
    doc_stats: &serde_json::Value,
    oracles: &serde_json::Value,
    reason: &str,
) -> serde_json::Value {
    serde_json::json!({
        "path": path,
        "doc_stats": doc_stats,
        "oracles": oracles,
        "oracle_status": "skipped_missing_oracle",
        "reason": reason,
    })
}

#[allow(clippy::too_many_arguments)]
fn diff_docx_pair_pdf(
    full_path: &Path,
    cmp_path: &Path,
    params: &DiffDocxLayoutParams,
    cmp_rel: &str,
    wc_cli: &rword_wordcraft_bridge::cli::WordCraftCli,
    has_wc: bool,
    doc_stats: &serde_json::Value,
    oracles: &serde_json::Value,
    tmp_dir: &Path,
) -> Result<serde_json::Value, String> {
    let dir_a = tmp_dir.join("a");
    let dir_b = tmp_dir.join("b");
    let (renderer, pdf_a, pdf_b) = if has_wc {
        std::fs::create_dir_all(&dir_a).map_err(|e| e.to_string())?;
        std::fs::create_dir_all(&dir_b).map_err(|e| e.to_string())?;
        let pa = dir_a.join("a.pdf");
        let pb = dir_b.join("b.pdf");
        wc_cli
            .export_pdf(
                full_path,
                &pa,
                rword_wordcraft_bridge::cli::PdfProfile::Standard,
            )
            .map_err(|e| format!("wordcraft-cli export failed: {e}"))?;
        wc_cli
            .export_pdf(
                cmp_path,
                &pb,
                rword_wordcraft_bridge::cli::PdfProfile::Standard,
            )
            .map_err(|e| format!("wordcraft-cli compare export failed: {e}"))?;
        ("wordcraft-cli", pa, pb)
    } else {
        let pa = render_docx_with_soffice(full_path, &dir_a)?;
        let pb = render_docx_with_soffice(cmp_path, &dir_b)?;
        ("soffice", pa, pb)
    };
    let summary = crate::visual_diff::compare_pdf_files(&pdf_a, &pdf_b, params.dpi)
        .map_err(|e| format!("PDF visual diff failed: {e}"))?;
    Ok(serde_json::json!({
        "path": params.path,
        "compare_path": cmp_rel,
        "doc_stats": doc_stats,
        "oracles": oracles,
        "oracle_status": "ok",
        "mode": "docx_pair",
        "renderer": renderer,
        "visual_diff": summary,
    }))
}

fn diff_cross_oracle_pdf(
    full_path: &Path,
    params: &DiffDocxLayoutParams,
    wc_cli: &rword_wordcraft_bridge::cli::WordCraftCli,
    doc_stats: &serde_json::Value,
    oracles: &serde_json::Value,
    tmp_dir: &Path,
) -> Result<serde_json::Value, String> {
    let dir_wc = tmp_dir.join("wc");
    let dir_so = tmp_dir.join("so");
    std::fs::create_dir_all(&dir_wc).map_err(|e| e.to_string())?;
    let wc_pdf = dir_wc.join("wordcraft.pdf");
    wc_cli
        .export_pdf(
            full_path,
            &wc_pdf,
            rword_wordcraft_bridge::cli::PdfProfile::Standard,
        )
        .map_err(|e| format!("wordcraft-cli export failed: {e}"))?;
    let so_pdf = render_docx_with_soffice(full_path, &dir_so)?;
    let summary = crate::visual_diff::compare_pdf_files(&wc_pdf, &so_pdf, params.dpi)
        .map_err(|e| format!("Cross-oracle PDF visual diff failed: {e}"))?;
    Ok(serde_json::json!({
        "path": params.path,
        "doc_stats": doc_stats,
        "oracles": oracles,
        "oracle_status": "ok",
        "mode": "cross_oracle_wordcraft_vs_soffice",
        "visual_diff": summary,
    }))
}

fn probe_binary_version(bin: &str, flag: &str) -> Option<String> {
    let out = Command::new(bin).arg(flag).output().ok()?;
    if !out.status.success() {
        return None;
    }
    let stdout = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if stdout.is_empty() {
        Some(String::from_utf8_lossy(&out.stderr).trim().to_string())
    } else {
        Some(stdout)
    }
}

fn render_docx_with_soffice(docx_path: &Path, out_dir: &Path) -> Result<PathBuf, String> {
    std::fs::create_dir_all(out_dir).map_err(|e| format!("mkdir failed: {e}"))?;
    let out = Command::new("soffice")
        .args(["--headless", "--convert-to", "pdf", "--outdir"])
        .arg(out_dir)
        .arg(docx_path)
        .output()
        .map_err(|e| format!("Failed to invoke soffice: {e}"))?;
    if !out.status.success() {
        return Err(format!(
            "soffice conversion failed: {}",
            String::from_utf8_lossy(&out.stderr).trim()
        ));
    }
    let stem = docx_path.file_stem().and_then(|s| s.to_str()).unwrap_or("");
    let expected = out_dir.join(format!("{stem}.pdf"));
    if expected.exists() {
        return Ok(expected);
    }
    for entry in std::fs::read_dir(out_dir).map_err(|e| e.to_string())? {
        let p = entry.map_err(|e| e.to_string())?.path();
        if p.extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("pdf"))
        {
            return Ok(p);
        }
    }
    Err(format!(
        "soffice produced no PDF output in {}",
        out_dir.display()
    ))
}

fn run_sync_lens_checks(
    path: &str,
    src: &str,
    sm: &rword_sync::SourceMap,
    guard: &mut rword_sync::SyncEpochGuard,
) -> Vec<serde_json::Value> {
    let mut checks = Vec::new();
    let mut tested_ggplot_labs = false;

    for entry in &sm.entries {
        match entry.mutability {
            rword_sync::LensMutability::PresentationOnly if entry.call_name == "rword_add_plot" => {
                let outcome = rword_sync::apply_viewer_mutation(
                    path,
                    src,
                    &rword_sync::ViewerMutation::ResizePlot {
                        binding_id: entry.binding_id.clone(),
                        width_in: 5.5,
                        height_in: 3.5,
                    },
                    Some(&entry.expr_sha256),
                    guard,
                );
                checks.push(serde_json::json!({
                    "binding_id": entry.binding_id,
                    "test": "reverse_resize_plot_dry_run",
                    "ok": matches!(outcome, Ok(rword_sync::PatchOutcome::Applied { .. })),
                }));

                if !tested_ggplot_labs {
                    tested_ggplot_labs = true;
                    let labs_outcome = rword_sync::apply_viewer_mutation(
                        path,
                        src,
                        &rword_sync::ViewerMutation::UpdateGgplotLabs {
                            binding_id: entry.binding_id.clone(),
                            title: Some("Updated KM Curve".to_string()),
                            subtitle: None,
                            caption: Some("Synthetic cohort (mtcars)".to_string()),
                            x: None,
                            y: None,
                        },
                        Some(&entry.expr_sha256),
                        guard,
                    );
                    checks.push(serde_json::json!({
                        "binding_id": entry.binding_id,
                        "test": "reverse_update_ggplot_labs_dry_run",
                        "ok": matches!(labs_outcome, Ok(rword_sync::PatchOutcome::Applied { .. })),
                    }));
                }
            }
            rword_sync::LensMutability::ComputedLocked => {
                let outcome = rword_sync::apply_viewer_mutation(
                    path,
                    src,
                    &rword_sync::ViewerMutation::EditComputedValue {
                        binding_id: entry.binding_id.clone(),
                        proposed_text: "TAMPERED".to_string(),
                        author: "verifier".to_string(),
                    },
                    Some(&entry.expr_sha256),
                    guard,
                );
                checks.push(serde_json::json!({
                    "binding_id": entry.binding_id,
                    "test": "computed_locked_refuses_hardcoding",
                    "ok": matches!(outcome, Ok(rword_sync::PatchOutcome::LockedReviewNote { .. })),
                }));
            }
            _ => {}
        }
    }

    if let Some(reorder_check) = check_reorder_pipe_step(path, src, sm, guard) {
        checks.push(reorder_check);
    }

    checks
}

fn check_reorder_pipe_step(
    path: &str,
    src: &str,
    sm: &rword_sync::SourceMap,
    guard: &mut rword_sync::SyncEpochGuard,
) -> Option<serde_json::Value> {
    if sm.entries.len() < 3 {
        return None;
    }
    let is_reorderable = |e: &&rword_sync::SourceMapEntry| {
        matches!(
            e.mutability,
            rword_sync::LensMutability::PresentationOnly
                | rword_sync::LensMutability::LiteralEditable
        )
    };
    let entry = sm
        .entries
        .iter()
        .skip(1)
        .filter(is_reorderable)
        .nth(1)
        .or_else(|| sm.entries.iter().skip(1).find(is_reorderable))?;

    let reorder_outcome = rword_sync::apply_viewer_mutation(
        path,
        src,
        &rword_sync::ViewerMutation::ReorderPipeStep {
            binding_id: entry.binding_id.clone(),
            target_index: 1,
        },
        Some(&entry.expr_sha256),
        guard,
    );
    Some(serde_json::json!({
        "binding_id": entry.binding_id,
        "test": "structural_reorder_pipe_step_dry_run",
        "ok": matches!(reorder_outcome, Ok(rword_sync::PatchOutcome::Applied { .. })),
    }))
}

fn is_empty_rels_part(name: &str, bytes: &[u8]) -> bool {
    if !Path::new(name)
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("rels"))
    {
        return false;
    }
    let Ok(xml) = std::str::from_utf8(bytes) else {
        return false;
    };
    xml.contains("<Relationships")
        && !xml.contains("<Relationship ")
        && !xml.contains("<Relationship>")
}

fn non_empty_opc_part_count(pkg: &rword_ooxml::OpcPackage) -> usize {
    pkg.parts
        .iter()
        .filter(|(name, bytes)| !is_empty_rels_part(name, bytes))
        .count()
}

fn copy_dir_filtered(src: &Path, dst: &Path, is_crates: bool) -> std::io::Result<()> {
    std::fs::create_dir_all(dst)?;
    for entry in std::fs::read_dir(src)? {
        let entry = entry?;
        let name = entry.file_name();
        let name_str = name.to_string_lossy();
        let ty = entry.file_type()?;
        if ty.is_dir() {
            if name_str == "target"
                || name_str == "vendor"
                || name_str == ".Rproj.user"
                || (is_crates && name_str == "snapshots")
            {
                continue;
            }
            copy_dir_filtered(&entry.path(), &dst.join(&name), is_crates)?;
        } else if ty.is_file() {
            let skip_build_artifact = !is_crates
                && (name_str == "Cargo.lock"
                    || entry.path().extension().is_some_and(|ext| {
                        ext.eq_ignore_ascii_case("dll")
                            || ext.eq_ignore_ascii_case("so")
                            || ext.eq_ignore_ascii_case("o")
                    }));
            if skip_build_artifact {
                continue;
            }
            std::fs::copy(entry.path(), dst.join(&name))?;
        }
    }
    Ok(())
}

#[allow(clippy::unused_async_trait_impl)]
#[tool_handler]
impl ServerHandler for RwordDevServer {
    fn get_info(&self) -> ServerInfo {
        ServerInfo {
            instructions: Some(
                "rword-dev-mcp v4 (11 tools including bidirectional tree-sitter-r lens sync): Verification, OOXML round-trip, redlines/preflight, parallel corpus benchmark, WordCraft probe, and R CMD check MCP server."
                    .into(),
            ),
            capabilities: ServerCapabilities::builder().enable_tools().build(),
            server_info: Implementation {
                name: "rword-dev-mcp".into(),
                version: env!("CARGO_PKG_VERSION").into(),
                ..Default::default()
            },
            ..Default::default()
        }
    }
}
