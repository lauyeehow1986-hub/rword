---
name: rword-wordcraft-bridge
description: Build and maintain the persistent authenticated Rust and R bridge to storytold/wordcraft's native GPU word processor sidecar, 422-command JSON control channel (wordcraft --control PORT), bidirectional selection/table pull, wordcraft-cli batch processor, and verified binary installer (rword_install_gui). Use whenever modifying crates/rword-wordcraft-bridge or r-pkg/R/sidecar.R.
---

# rword WordCraft Bridge Skill

## When to Use
- Maintaining `WordCraftSession` persistent TCP pooling, reconnect backoff, and `control_key` auth in `crates/rword-wordcraft-bridge`.
- Implementing bidirectional R <-> GUI workflows (`rword_open`, `rword_cmd`, `rword_batch`, `rword_send_plot`, `rword_pull_table`, `rword_export_pdf`).
- Managing SHA-256 verified sidecar downloads into `tools::R_user_dir("rword", "cache")`.

## Workflow
1. Spawn `wordcraft` out-of-process via `processx::process$new` with `--control <PORT>` bound to loopback (`127.0.0.1`).
2. Reuse the persistent NDJSON `TcpStream` inside `WordCraftSession` and reconnect automatically if the peer resets the connection.
3. Discover commands dynamically with `list_commands`, group multi-step mutations in `batch`, and inspect live state with `inspect_document` (zero brittle screenshot scraping).
4. Verify sidecar installation and live responsiveness via `rword-dev-mcp::probe_wordcraft_sidecar`.

## Gotchas
- On virtualized or older Windows hosts, expose `WGPU_BACKEND` override (`dx12`, `vulkan`, `gl`).
- Always verify downloaded sidecar archives against pinned SHA-256 digests before marking executable.
