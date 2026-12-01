$ErrorActionPreference = "Stop"

Write-Host "==> Checking Rust toolchain..."
rustc --version
cargo --version

Write-Host "==> Checking R installation..."
R --version | Select-Object -First 1

Write-Host "==> Running full v4 workspace tests (including rword-sync tree-sitter-r lenses)..."
cargo test --workspace

Write-Host "==> Building rword-dev-mcp (release) for Antigravity IDE..."
cargo build --release -p rword-dev-mcp

Write-Host "==> Checking WordCraft sidecar availability..."
if (Get-Command wordcraft -ErrorAction SilentlyContinue) {
  wordcraft --version
} else {
  Write-Host "NOTE: 'wordcraft' not on PATH yet. Run .\scripts\install-wordcraft.ps1 to install the native desktop GUI sidecar."
}

Write-Host "Bootstrap complete! Open this folder in Google Antigravity IDE and reload MCP servers."
