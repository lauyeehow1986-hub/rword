#!/usr/bin/env bash
set -euo pipefail

echo "==> Checking Rust toolchain..."
rustc --version
cargo --version

echo "==> Checking R installation..."
R --version | head -n 1

echo "==> Running full v4 workspace tests (including rword-sync tree-sitter-r lenses) (core, ooxml surgical/seal/redlines, analytics rayon, bridge)..."
cargo test --workspace

echo "==> Building rword-dev-mcp (release) for Antigravity IDE..."
cargo build --release -p rword-dev-mcp

echo "==> Checking WordCraft sidecar availability..."
if command -v wordcraft >/dev/null 2>&1; then
  wordcraft --version || true
else
  echo "NOTE: 'wordcraft' not on PATH yet. Run ./scripts/install-wordcraft.sh to install the native desktop GUI sidecar."
fi

echo "Bootstrap complete! Open this folder in Google Antigravity IDE and reload MCP servers."
