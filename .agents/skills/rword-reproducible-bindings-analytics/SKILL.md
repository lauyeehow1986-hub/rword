---
name: rword-reproducible-bindings-analytics
description: Implement and verify rword's signature differentiators: surgical <w:sdt> live-linked statistical bindings (rword_refresh), Track Changes and comment pull-back (rword_pull_redlines), parallel rayon multi-document corpus analytics (rword_scan_corpus), SHA-256 GxP provenance sealing (rword_seal/rword_verify_seal), PII sanitization (rword_sanitize), and metric-compatible font preflight auditing (rword_preflight). Use whenever modifying crates/rword-ooxml/src/surgical.rs, crates/rword-analytics, r-pkg/R/bindings.R, or r-pkg/R/analytics.R.
---

# rword Reproducible Bindings, Redlines, Provenance & Corpus Analytics Skill

## When to Use
- Implementing or testing `<w:sdt>` structured document tag bindings and surgical refresh.
- Extracting `<w:ins>`, `<w:del>`/`<w:delText>`, and `word/comments.xml` for code reconciliation.
- Extending parallel `rayon` + `regex` `.docx` corpus scanning in `crates/rword-analytics`.
- Implementing GxP provenance sealing (`customXml/rword-provenance.xml`), PII sanitization, or font-metric preflight checks.

## Workflow
1. **Surgical Refresh Invariant**: Identify bound regions strictly via `<w:sdtPr><w:tag w:val="rword:binding:<ID>"/></w:sdtPr>` and replace ONLY the inner `<w:sdtContent>` payload while leaving all surrounding prose, `<w:ins>`, `<w:del>`, comments, and unknown ZIP parts untouched.
2. **Redline Fidelity**: Parse `<w:ins>` and `<w:del>` attributes (`w:id`, `w:author`, `w:date`) and read `<w:delText>` inside deletions rather than `<w:t>`.
3. **Provenance Integrity**: Hash canonical `word/document.xml` bytes (and `customXml/rword-bindings.xml` when present) using `sha2::Sha256`; fail verification cleanly if any byte changed post-seal.
4. **Parallel Scanning**: Use `rayon::par_iter()` in `rword-analytics` and handle corrupt/unreadable files per-row as error fields rather than aborting the entire batch.
5. **Preflight Accuracy**: Flag proprietary Windows fonts (Calibri, Cambria, Times New Roman, Arial, Consolas) with exact metric-compatible open substitutes (Carlito, Caladea, Liberation Serif, Liberation Sans, Inconsolata) plus unresolved comments or active Track Changes.
6. Verify with `rword-dev-mcp::extract_redlines_report`, `scan_corpus_benchmark`, and `run_cargo_gate`.

## Gotchas
- Never silently delete unaccepted `<w:ins>` text during `rword_sanitize()` — unwrap `<w:ins>` to retain accepted prose while removing `<w:del>` nodes and comments.
- Always re-verify `rword_verify_seal()` fails after even a 1-byte mutation in unit tests.
