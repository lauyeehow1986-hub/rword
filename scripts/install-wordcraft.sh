#!/usr/bin/env bash
set -euo pipefail

echo "==> Installing WordCraft + wordcraft-cli from source (https://github.com/storytold/wordcraft)"
echo "NOTE: Building WordCraft from source requires Rust >= 1.95 (or download a prebuilt release binary from GitHub Releases)."

WORKDIR=".wordcraft-cache/src"
mkdir -p .wordcraft-cache
if [ ! -d "$WORKDIR" ]; then
  git clone --depth 1 https://github.com/storytold/wordcraft.git "$WORKDIR"
else
  git -C "$WORKDIR" pull --ff-only
fi

cargo install --path "$WORKDIR/apps/wordcraft" --locked
cargo install --path "$WORKDIR/apps/wordcraft-cli" --locked
echo "Installed wordcraft and wordcraft-cli onto Cargo bin PATH!"
