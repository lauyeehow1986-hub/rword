#!/usr/bin/env bash
set -euo pipefail

# Reproducible Linux / Docker CI security, memory-safety, Miri, coverage, and fuzzing suite.
# Usage:
#   ./scripts/run-valgrind-check.sh [all|valgrind|asan|miri|coverage|fuzz]
# Environment overrides:
#   FUZZ_SECONDS=60      Per-target cargo-fuzz budget in seconds (default: 60)
#   RUN_R_CMD_CHECK=0    Set to 1 to also run `R CMD check --use-valgrind --no-manual`

MODE="${1:-all}"
FUZZ_SECONDS="${FUZZ_SECONDS:-60}"
RUN_R_CMD_CHECK="${RUN_R_CMD_CHECK:-0}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

run_valgrind() {
  echo "==> [1/5] Running R testthat suite under Valgrind memcheck..."
  R CMD INSTALL --install-tests --no-multiarch r-pkg
  R -d "valgrind --tool=memcheck --leak-check=summary --errors-for-leak-kinds=none --track-origins=yes --error-exitcode=1" \
    -q -e "testthat::test_package('rword', stop_on_failure = TRUE)"

  if [ "$RUN_R_CMD_CHECK" = "1" ]; then
    echo "==> Running R CMD check --use-valgrind on r-pkg..."
    rm -rf /tmp/rword-valgrind-check
    mkdir -p /tmp/rword-valgrind-check
    R CMD build --no-build-vignettes r-pkg -o /tmp/rword-valgrind-check
    R CMD check --use-valgrind --no-manual --no-vignettes -o /tmp/rword-valgrind-check /tmp/rword-valgrind-check/rword_*.tar.gz
  fi
}

run_asan() {
  echo "==> [2/5] Running ASan check on pure-Rust workspace crates..."
  local rust_target
  rust_target="$(rustc -vV | awk '/^host:/ { print $2 }')"
  ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=0:halt_on_error=1:abort_on_error=1}" \
  RUSTFLAGS="-Z sanitizer=address" \
    cargo +nightly test --target "$rust_target" \
      -p rword-core -p rword-ooxml -p rword-analytics -p rword-wordcraft-bridge
}

run_miri() {
  echo "==> [3/5] Running Miri UB checks on Miri-compatible pure-Rust crates (rword-core, rword-ooxml)..."
  # Note: --lib skips proptest integration tests (tests/fuzz_proptest.rs), which run
  # under native cargo test and ASan but exceed CI time limits under Miri interpretation.
  # rword-sync (C FFI tree-sitter-r), rword-wordcraft-bridge (TcpListener sockets),
  # and rword-analytics (rayon OS thread pools) are verified by ASan and Valgrind instead.
  MIRIFLAGS="${MIRIFLAGS:--Zmiri-disable-isolation}" \
    cargo +nightly miri test --lib \
      -p rword-core \
      -p rword-ooxml
}

run_coverage() {
  echo "==> [4/5] Generating workspace LCOV coverage report via cargo-llvm-cov..."
  cargo llvm-cov --workspace --lcov --output-path lcov.info
  echo "==> Wrote $ROOT_DIR/lcov.info"
}

run_fuzz() {
  echo "==> [5/5] Running bounded (${FUZZ_SECONDS}s/target) cargo-fuzz across all targets in fuzz/..."
  if [ ! -d fuzz/fuzz_targets ]; then
    echo "ERROR: fuzz/fuzz_targets directory not found." >&2
    exit 1
  fi
  local rust_target
  rust_target="$(rustc -vV | awk '/^host:/ { print $2 }')"
  local count=0
  for target_file in fuzz/fuzz_targets/*.rs; do
    [ -e "$target_file" ] || continue
    local target
    target="$(basename "$target_file" .rs)"
    count=$((count + 1))
    echo "==> Fuzzing target '$target' (${rust_target}) for ${FUZZ_SECONDS}s..."
    cargo +nightly fuzz run --target "$rust_target" "$target" -- -max_total_time="$FUZZ_SECONDS"
  done
  if [ "$count" -eq 0 ]; then
    echo "ERROR: No fuzz targets found under fuzz/fuzz_targets/*.rs." >&2
    exit 1
  fi
  echo "==> Completed bounded fuzzing across $count target(s)."
}

case "$MODE" in
  all)
    run_valgrind
    run_asan
    run_miri
    run_coverage
    run_fuzz
    ;;
  valgrind) run_valgrind ;;
  asan)     run_asan ;;
  miri)     run_miri ;;
  coverage) run_coverage ;;
  fuzz)     run_fuzz ;;
  *)
    echo "Usage: $0 [all|valgrind|asan|miri|coverage|fuzz]" >&2
    exit 2
    ;;
esac

echo "==> All requested checks ($MODE) completed successfully."
