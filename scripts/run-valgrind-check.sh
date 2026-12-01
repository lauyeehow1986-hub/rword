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
  R CMD INSTALL --no-multiarch r-pkg
  R -d "valgrind --tool=memcheck --leak-check=full --show-leak-kinds=definite,indirect --track-origins=yes --error-exitcode=1" \
    -q -e "testthat::test_local('r-pkg', stop_on_failure = TRUE)"

  if [ "$RUN_R_CMD_CHECK" = "1" ]; then
    echo "==> Running R CMD check --use-valgrind on r-pkg..."
    rm -rf /tmp/rword-valgrind-check
    mkdir -p /tmp/rword-valgrind-check
    R CMD build --no-build-vignettes r-pkg -o /tmp/rword-valgrind-check
    R CMD check --use-valgrind --no-manual --no-vignettes -o /tmp/rword-valgrind-check /tmp/rword-valgrind-check/rword_*.tar.gz
  fi
}

run_asan() {
  echo "==> [2/5] Running ASan + UBSan check on Rust + R C shim..."
  # Build R package C shim with AddressSanitizer + UndefinedBehaviorSanitizer
  # and Rust staticlib with nightly ASan instrumentation.
  local rust_target
  rust_target="$(rustc -vV | awk '/^host:/ { print $2 }')"
  export PKG_CFLAGS="-fsanitize=address,undefined -fno-omit-frame-pointer -g -O1"
  export PKG_LIBS="-fsanitize=address,undefined"
  export RUSTFLAGS="-Z sanitizer=address"
  export ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=0:halt_on_error=1:abort_on_error=1}"
  export UBSAN_OPTIONS="${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=1}"

  # Clean stale R/Cargo artifacts before instrumented build
  rm -f r-pkg/src/*.o r-pkg/src/*.so
  cargo +nightly test --workspace --target "$rust_target" \
    -p rword-core -p rword-ooxml -p rword-analytics -p rword-wordcraft-bridge

  if command -v gcc >/dev/null 2>&1; then
    local asan_so
    asan_so="$(gcc -print-file-name=libasan.so)"
    echo "==> Rebuilding r-pkg with ASan/UBSan flags and running testthat..."
    R CMD INSTALL --no-multiarch r-pkg
    if [ -n "$asan_so" ] && [ -f "$asan_so" ]; then
      LD_PRELOAD="$asan_so" R -q -e "testthat::test_local('r-pkg', stop_on_failure = TRUE)"
    else
      R -q -e "testthat::test_local('r-pkg', stop_on_failure = TRUE)"
    fi
  fi
  unset PKG_CFLAGS PKG_LIBS RUSTFLAGS
}

run_miri() {
  echo "==> [3/5] Running Miri UB checks on pure-Rust crates (excluding C FFI tree-sitter-r in rword-sync)..."
  cargo +nightly miri test \
    -p rword-core \
    -p rword-ooxml \
    -p rword-analytics \
    -p rword-wordcraft-bridge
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
  local count=0
  for target_file in fuzz/fuzz_targets/*.rs; do
    [ -e "$target_file" ] || continue
    local target
    target="$(basename "$target_file" .rs)"
    count=$((count + 1))
    echo "==> Fuzzing target '$target' for ${FUZZ_SECONDS}s..."
    (cd fuzz && cargo +nightly fuzz run "$target" -- -max_total_time="$FUZZ_SECONDS")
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
