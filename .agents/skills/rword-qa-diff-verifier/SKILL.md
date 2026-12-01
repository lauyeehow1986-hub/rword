---
name: rword-qa-diff-verifier
description: Execute automated Rust, R, OOXML round-trip, redline extraction, parallel corpus benchmark, WordCraft control-channel, license/advisory, and visual DSSIM/SSIM PDF diff gates via rword-dev-mcp. Use at every [GATE] checkpoint in task.md.
---

# rword QA & Visual Diff Verifier Skill

## When to Use
- Executing `[GATE]` milestones in `task.md`.
- Auditing `fmt`, `clippy`, `test`, `deny`, OOXML round-trip fidelity, redline parity, corpus speed, and `R CMD check`.

## Workflow
1. Call `rword-dev-mcp::run_cargo_gate(checks=["fmt", "clippy", "test", "deny"])`.
2. Call `verify_ooxml_roundtrip` and `extract_redlines_report` on fixture `.docx` files.
3. Call `scan_corpus_benchmark` on fixture directories.
4. Call `probe_wordcraft_sidecar` and `diff_docx_layout`.
5. Call `run_r_cmd_check` before checking off any phase gate.
