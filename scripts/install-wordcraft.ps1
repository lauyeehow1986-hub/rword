$ErrorActionPreference = "Stop"

Write-Host "==> Installing WordCraft + wordcraft-cli from source (https://github.com/storytold/wordcraft)"
Write-Host "NOTE: Building WordCraft from source requires Rust >= 1.95 (or download a prebuilt Windows release binary from GitHub Releases)."

$WorkDir = ".wordcraft-cache\src"
New-Item -ItemType Directory -Force -Path ".wordcraft-cache" | Out-Null
if (-not (Test-Path $WorkDir)) {
  git clone --depth 1 https://github.com/storytold/wordcraft.git $WorkDir
} else {
  git -C $WorkDir pull --ff-only
}

cargo install --path "$WorkDir\apps\wordcraft" --locked
cargo install --path "$WorkDir\apps\wordcraft-cli" --locked
Write-Host "Installed wordcraft and wordcraft-cli onto Cargo bin PATH!"
