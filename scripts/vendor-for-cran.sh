#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUST_DIR="$REPO_ROOT/r-pkg/src/rust"

PYTHON_BIN=""
for candidate in python3 python; do
  if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c "import tomllib" >/dev/null 2>&1; then
    PYTHON_BIN="$candidate"
    break
  fi
done
if [ -z "$PYTHON_BIN" ]; then
  echo "ERROR: Python 3.11+ (with tomllib) is required for CRAN vendoring." >&2
  exit 1
fi

echo "==> Ensuring r-pkg/src/rust/Cargo.lock is up to date..."
(
  cd "$RUST_DIR"
  cargo metadata --manifest-path Cargo.toml --format-version 1 >/dev/null
  rm -rf vendor crates vendored vendor-config.toml .cargo
  echo "==> Vendoring external Rust crates with cargo vendor --locked..."
  cargo vendor --locked vendor > vendor-config.toml
)

echo "==> Staging standalone internal crates and vendored manifest..."
(
  cd "$REPO_ROOT"
  "$PYTHON_BIN" - <<'PY'
import shutil
import tomllib
from pathlib import Path

repo_root = Path.cwd()
rust_dir = repo_root / "r-pkg" / "src" / "rust"
root_manifest = tomllib.loads((repo_root / "Cargo.toml").read_text(encoding="utf-8"))
ws_pkg = root_manifest.get("workspace", {}).get("package", {})
ws_deps = root_manifest.get("workspace", {}).get("dependencies", {})

internal_crates = [
    "rword-core",
    "rword-ooxml",
    "rword-analytics",
    "rword-wordcraft-bridge",
    "rword-sync",
]


def toml_val(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, str):
        escaped = v.replace("\\", "\\\\").replace('"', '\\"')
        return f'"{escaped}"'
    if isinstance(v, list):
        return "[" + ", ".join(toml_val(x) for x in v) + "]"
    if isinstance(v, dict):
        items = ", ".join(f"{k} = {toml_val(val)}" for k, val in v.items())
        return "{ " + items + " }"
    raise TypeError(f"Unsupported TOML value: {v!r}")


def resolve_ws_dep(name, spec):
    if name in internal_crates:
        resolved = {"path": f"../{name}"}
        if isinstance(spec, dict):
            for k, v in spec.items():
                if k not in ("workspace", "path", "version"):
                    resolved[k] = v
        return resolved

    if not (isinstance(spec, dict) and spec.get("workspace") is True):
        return spec

    if name not in ws_deps:
        raise KeyError(f"Dependency '{name}' missing from [workspace.dependencies]")

    base = ws_deps[name]
    extras = {k: v for k, v in spec.items() if k != "workspace"}
    if isinstance(base, str):
        if not extras:
            return base
        merged = {"version": base}
        merged.update(extras)
        return merged

    if isinstance(base, dict):
        merged = dict(base)
        for k, v in extras.items():
            if k == "features" and isinstance(merged.get("features"), list) and isinstance(v, list):
                combined = list(merged["features"])
                for feat in v:
                    if feat not in combined:
                        combined.append(feat)
                merged["features"] = combined
            else:
                merged[k] = v
        return merged

    raise TypeError(f"Unsupported workspace dep spec for {name}: {base!r}")


crates_stage = rust_dir / "crates"
crates_stage.mkdir(parents=True, exist_ok=True)

for crate_name in internal_crates:
    src_crate_dir = repo_root / "crates" / crate_name
    dst_crate_dir = crates_stage / crate_name
    dst_crate_dir.mkdir(parents=True, exist_ok=True)

    shutil.copytree(
        src_crate_dir / "src",
        dst_crate_dir / "src",
        ignore=shutil.ignore_patterns(".git", "*.orig", "*.rej"),
    )

    crate_toml = tomllib.loads((src_crate_dir / "Cargo.toml").read_text(encoding="utf-8"))
    pkg = dict(crate_toml.get("package", {}))
    for key, val in list(pkg.items()):
        if isinstance(val, dict) and val.get("workspace") is True:
            if key not in ws_pkg:
                raise KeyError(f"Package field '{key}' missing from [workspace.package]")
            pkg[key] = ws_pkg[key]

    lines = ["[package]"]
    for key, val in pkg.items():
        lines.append(f"{key} = {toml_val(val)}")

    if "features" in crate_toml:
        lines.append("")
        lines.append("[features]")
        for key, val in crate_toml["features"].items():
            lines.append(f"{key} = {toml_val(val)}")

    if "dependencies" in crate_toml:
        lines.append("")
        lines.append("[dependencies]")
        for dep_name, dep_spec in crate_toml["dependencies"].items():
            resolved = resolve_ws_dep(dep_name, dep_spec)
            lines.append(f"{dep_name} = {toml_val(resolved)}")

    lines.append("")
    lines.append("[lints.rust]")
    lines.append('unsafe_code = "deny"')
    lines.append("")

    (dst_crate_dir / "Cargo.toml").write_text("\n".join(lines), encoding="utf-8", newline="\n")

vendored_dir = rust_dir / "vendored"
vendored_dir.mkdir(parents=True, exist_ok=True)

r_manifest = tomllib.loads((rust_dir / "Cargo.toml").read_text(encoding="utf-8"))
r_pkg = dict(r_manifest.get("package", {}))
r_pkg.setdefault("license", "MIT OR Apache-2.0")
r_lib = dict(r_manifest.get("lib", {}))
r_lib["path"] = "../src/lib.rs"
r_profile_release = dict(r_manifest.get("profile", {}).get("release", {}))
r_profile_release.setdefault("lto", "thin")
r_profile_release.setdefault("codegen-units", 1)

vlines = ["[package]"]
for key, val in r_pkg.items():
    vlines.append(f"{key} = {toml_val(val)}")

vlines.append("")
vlines.append("[workspace]")
vlines.append("")
vlines.append("[lib]")
for key, val in r_lib.items():
    vlines.append(f"{key} = {toml_val(val)}")

vlines.append("")
vlines.append("[dependencies]")
for dep_name, dep_spec in r_manifest.get("dependencies", {}).items():
    if dep_name in internal_crates:
        resolved = {"path": f"../crates/{dep_name}"}
        if isinstance(dep_spec, dict):
            for k, v in dep_spec.items():
                if k not in ("path", "version"):
                    resolved[k] = v
        vlines.append(f"{dep_name} = {toml_val(resolved)}")
    else:
        vlines.append(f"{dep_name} = {toml_val(dep_spec)}")

vlines.append("")
vlines.append("[profile.release]")
for key, val in r_profile_release.items():
    vlines.append(f"{key} = {toml_val(val)}")
vlines.append("")

(vendored_dir / "Cargo.toml").write_text("\n".join(vlines), encoding="utf-8", newline="\n")
shutil.copy2(rust_dir / "Cargo.lock", vendored_dir / "Cargo.lock")
PY
)

echo "==> Verifying 100% offline --locked resolution for vendored/Cargo.toml..."
(
  cd "$RUST_DIR"
  mkdir -p .cargo
  cat > .cargo/config.toml <<'EOF'
[source.crates-io]
replace-with = "vendored-sources"

[source.vendored-sources]
directory = "vendor"
EOF
  TMP_CARGO_HOME="$(mktemp -d)"
  trap 'rm -rf "$TMP_CARGO_HOME" "$RUST_DIR/.cargo"' EXIT
  CARGO_HOME="$TMP_CARGO_HOME" CARGO_NET_OFFLINE=true \
    cargo metadata --offline --locked --manifest-path vendored/Cargo.toml --format-version 1 >/dev/null
)

if find "$RUST_DIR/vendor" "$RUST_DIR/crates" "$RUST_DIR/vendored" -name ".git" -print -quit | grep -q .; then
  echo "ERROR: Found .git directory inside staged vendoring directories." >&2
  exit 1
fi

echo "==> Packing r-pkg/src/rust/vendor.tar.xz..."
(
  cd "$RUST_DIR"
  XZ_OPT=-9e tar -cJf vendor.tar.xz vendor crates vendored vendor-config.toml
  rm -rf vendor crates vendored vendor-config.toml .cargo
)

echo "Created r-pkg/src/rust/vendor.tar.xz successfully."
