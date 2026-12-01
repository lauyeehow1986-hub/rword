# Third-Party Dependency Provenance & License Attribution

This file documents the exact resolved Rust dependency graphs for `rword` (`v0.4.0`), extracted from `cargo metadata --format-version 1` and audited with `cargo deny check` against `deny.toml`.

## Summary & `cargo-deny` Policy Audit

| Graph Scope | Manifest | Total Packages | Local / Workspace | External (`crates.io`) | `cargo deny check` Status |
| :--- | :--- | ---: | ---: | ---: | :--- |
| **R Package Rust Crate** | `r-pkg/src/rust/Cargo.toml` | 124 | 6 | 118 | `advisories ok`, `bans ok`, **`licenses FAILED`**, `sources ok` (exit 1; see note below) |
| **Root Rust Workspace** | `Cargo.toml` | 232 | 6 | 226 | **`advisories ok`, `bans ok`, `licenses ok`, `sources ok` (exit 0)** |
| **Combined Unique Packages** | Both manifests | 236 | 7 (`rword_r` + 6 workspace crates) | 229 | — |

### `deny.toml` Policy & Observed Check Notes

- **Allowed Licenses (`deny.toml` `[licenses]`)**: `MIT`, `Apache-2.0`, `Apache-2.0 WITH LLVM-exception`, `BSD-2-Clause`, `BSD-3-Clause`, `ISC`, `Unicode-3.0`, `Unicode-DFS-2016`, `Zlib`, `MPL-2.0`, `CC0-1.0`, `0BSD` (`confidence-threshold = 0.8`).
- **Sources (`deny.toml` `[sources]`)**: Only `https://github.com/rust-lang/crates.io-index` is used by resolved dependencies (`unknown-registry = "deny"`, `unknown-git = "warn"`). Allowed git URLs `https://github.com/storytold/wordcraft` and `https://github.com/KaiserY/ooxmlsdk` emit `unmatched-source` warnings because `ooxmlsdk` resolves from `crates.io` (`0.15.0`) and `storytold/wordcraft` is an external sidecar not compiled into either Rust graph.
- **Bans (`deny.toml` `[bans]`)**: `wildcards = "deny"`, `multiple-versions = "warn"`. Multi-version warnings observed:
  - Root workspace: `miniz_oxide` (`0.8.9`, `0.9.1`) and `syn` (`2.0.119`, `3.0.10`).
  - `r-pkg/src/rust`: `syn` (`2.0.119`, `3.0.10`).
- **Advisories (`deny.toml` `[advisories]`)**: `yanked = "warn"`. Three advisories are explicitly ignored in `deny.toml`:
  - `RUSTSEC-2026-0189`, `RUSTSEC-2026-0462`: `rmcp 0.8.5` Streamable HTTP server/client transports (not compiled; `rword-dev-mcp` enables `transport-io` stdio only; not present in `r-pkg/src/rust`).
  - `RUSTSEC-2026-0543`: `chrono` unmaintained notice (tracked for future migration).
- **`r-pkg/src/rust` `licenses FAILED` Finding**: `rword_r = 0.4.0` (`r-pkg/src/rust/Cargo.toml`) omits a `[package].license` field (`warning[no-license-field]` / `error[unlicensed]`). All 118 external `crates.io` dependencies and all 5 internal `rword-*` workspace crates in `r-pkg/src/rust` pass `cargo-deny` license checks. The R package itself declares `License: MIT + file LICENSE` in `r-pkg/DESCRIPTION`.

### External Sidecar Integration (Not Vendored in Cargo Graphs)

| Tool | Repository | Relationship to `rword` |
| :--- | :--- | :--- |
| `wordcraft` / `wordcraft-cli` | https://github.com/storytold/wordcraft | Optional external desktop GUI & CLI sidecar invoked over loopback NDJSON TCP or subprocess (`rword-wordcraft-bridge`), or installed by the user via `rword_install_gui()` / `scripts/install-wordcraft.*`. Not compiled into `rword` or vendored for CRAN. |

---

## SPDX License Breakdown

### R Package Rust Graph (`r-pkg/src/rust/Cargo.toml` — 124 packages)

| SPDX License Expression | Package Count |
| :--- | ---: |
| `MIT OR Apache-2.0` | 76 |
| `MIT` | 17 |
| `Apache-2.0 OR MIT` | 8 |
| `MIT/Apache-2.0` | 4 |
| `Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT` | 3 |
| `Unlicense OR MIT` | 3 |
| `ISC` | 2 |
| `Unlicense/MIT` | 2 |
| `Zlib` | 2 |
| `Zlib OR Apache-2.0 OR MIT` | 2 |
| `(MIT OR Apache-2.0) AND Unicode-3.0` | 1 |
| `CC0-1.0` | 1 |
| `CC0-1.0 OR MIT-0 OR Apache-2.0` | 1 |
| `MIT OR Apache-2.0 OR LGPL-2.1-or-later` | 1 |
| `UNSPECIFIED` | 1 |

### Root Workspace Graph (`Cargo.toml` — 232 packages)

| SPDX License Expression | Package Count |
| :--- | ---: |
| `MIT OR Apache-2.0` | 130 |
| `MIT` | 44 |
| `Apache-2.0 OR MIT` | 15 |
| `MIT/Apache-2.0` | 13 |
| `Apache-2.0` | 6 |
| `Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT` | 3 |
| `Unlicense OR MIT` | 3 |
| `BSD-2-Clause OR Apache-2.0 OR MIT` | 2 |
| `ISC` | 2 |
| `MIT OR Zlib OR Apache-2.0` | 2 |
| `Unlicense/MIT` | 2 |
| `Zlib` | 2 |
| `Zlib OR Apache-2.0 OR MIT` | 2 |
| `(MIT OR Apache-2.0) AND Unicode-3.0` | 1 |
| `0BSD OR MIT OR Apache-2.0` | 1 |
| `Apache-2.0 / MIT` | 1 |
| `CC0-1.0` | 1 |
| `CC0-1.0 OR MIT-0 OR Apache-2.0` | 1 |
| `MIT OR Apache-2.0 OR LGPL-2.1-or-later` | 1 |

---

## Part 1: R Package Dependencies (`r-pkg/src/rust/Cargo.toml`)

These crates form the static library (`rword_r`) compiled into the CRAN R package and vendored by `scripts/vendor-for-cran.sh`. Also summarized in plain text in [`r-pkg/inst/AUTHORS`](r-pkg/inst/AUTHORS).

### 1.1 Local `rword` Packages in `r-pkg/src/rust` (6 packages)

| Crate | Version | License | Authors | Repository |
| :--- | :--- | :--- | :--- | :--- |
| `rword-analytics` | `0.4.0` | `MIT OR Apache-2.0` | — | — |
| `rword-core` | `0.4.0` | `MIT OR Apache-2.0` | — | — |
| `rword-ooxml` | `0.4.0` | `MIT OR Apache-2.0` | — | — |
| `rword-sync` | `0.4.0` | `MIT OR Apache-2.0` | — | — |
| `rword-wordcraft-bridge` | `0.4.0` | `MIT OR Apache-2.0` | — | — |
| `rword_r` | `0.4.0` | `UNSPECIFIED` | — | — |

### 1.2 External `crates.io` Dependencies of `r-pkg/src/rust` (118 packages)

| Crate | Version | License | Authors | Repository |
| :--- | :--- | :--- | :--- | :--- |
| `aho-corasick` | `1.1.5` | `Unlicense OR MIT` | Andrew Gallant <jamslam@gmail.com> | https://github.com/BurntSushi/aho-corasick |
| `android_system_properties` | `0.1.6` | `MIT OR Apache-2.0` | Nicolas Silva <nical@fastmail.com> | https://github.com/nical/android_system_properties |
| `autocfg` | `1.5.1` | `Apache-2.0 OR MIT` | Josh Stone <cuviper@gmail.com> | https://github.com/cuviper/autocfg |
| `bitflags` | `2.13.2` | `MIT OR Apache-2.0` | The Rust Project Developers | https://github.com/bitflags/bitflags |
| `block-buffer` | `0.10.4` | `MIT OR Apache-2.0` | RustCrypto Developers | https://github.com/RustCrypto/utils |
| `bumpalo` | `3.20.4` | `MIT OR Apache-2.0` | Nick Fitzgerald <fitzgen@gmail.com> | https://github.com/fitzgen/bumpalo |
| `bytes` | `1.12.2` | `MIT` | Carl Lerche <me@carllerche.com>; Sean McArthur <sean@seanmonstar.com> | https://github.com/tokio-rs/bytes |
| `cc` | `1.12.0` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/cc-rs |
| `cfg-if` | `1.0.5` | `MIT OR Apache-2.0` | Alex Crichton <alex@alexcrichton.com> | https://github.com/rust-lang/cfg-if |
| `cfg_aliases` | `0.2.2` | `MIT` | Zicklag <zicklag@katharostech.com> | https://github.com/katharostech/cfg_aliases |
| `chrono` | `0.4.45` | `MIT OR Apache-2.0` | — | https://github.com/chronotope/chrono |
| `constant_time_eq` | `0.6.2` | `CC0-1.0 OR MIT-0 OR Apache-2.0` | Cesar Eduardo Barros <cesarb@cesarb.eti.br> | https://codeberg.org/cesarb/constant_time_eq |
| `core-foundation-sys` | `0.8.7` | `MIT OR Apache-2.0` | The Servo Project Developers | https://github.com/servo/core-foundation-rs |
| `cpufeatures` | `0.2.17` | `MIT OR Apache-2.0` | RustCrypto Developers | https://github.com/RustCrypto/utils |
| `crc32fast` | `1.5.6` | `MIT OR Apache-2.0` | Sam Rijs <srijs@airpost.net>; Alex Crichton <alex@alexcrichton.com> | https://github.com/srijs/rust-crc32fast |
| `crossbeam-deque` | `0.8.8` | `MIT OR Apache-2.0` | — | https://github.com/crossbeam-rs/crossbeam |
| `crossbeam-epoch` | `0.9.21` | `MIT OR Apache-2.0` | — | https://github.com/crossbeam-rs/crossbeam |
| `crossbeam-utils` | `0.8.23` | `MIT OR Apache-2.0` | — | https://github.com/crossbeam-rs/crossbeam |
| `crypto-common` | `0.1.7` | `MIT OR Apache-2.0` | RustCrypto Developers | https://github.com/RustCrypto/traits |
| `digest` | `0.10.7` | `MIT OR Apache-2.0` | RustCrypto Developers | https://github.com/RustCrypto/traits |
| `either` | `1.19.0` | `MIT OR Apache-2.0` | — | https://github.com/rayon-rs/either |
| `equivalent` | `1.0.3` | `Apache-2.0 OR MIT` | — | https://github.com/indexmap-rs/equivalent |
| `errno` | `0.3.15` | `MIT OR Apache-2.0` | Chris Wong <lambda.fairy@gmail.com>; Dan Gohman <dev@sunfishcode.online> | https://github.com/lambda-fairy/rust-errno |
| `extendr-api` | `0.8.2` | `MIT` | andy-thomason <andy@andythomason.com>; Thomas Down; Mossa Merhi Reimert <mossa@sund.ku.dk>; Josiah Parry <josiah.parry@gmail.com>; Claus O. Wilke <wilke@austin.utexas.edu>; Hiroaki Yutani; Ilia A. Kosenkov <ilia.kosenkov@outlook.com>; Michael Milton <michael.r.milton@gmail.com> | https://github.com/extendr/extendr |
| `extendr-ffi` | `0.8.2` | `MIT` | andy-thomason <andy@andythomason.com>; Thomas Down; Mossa Merhi Reimert <mossa@sund.ku.dk>; Josiah Parry <josiah.parry@gmail.com>; Claus O. Wilke <wilke@austin.utexas.edu>; Hiroaki Yutani; Ilia A. Kosenkov <ilia.kosenkov@outlook.com>; Michael Milton <michael.r.milton@gmail.com> | https://github.com/extendr/extendr |
| `extendr-macros` | `0.8.2` | `MIT` | andy-thomason <andy@andythomason.com>; Thomas Down; Mossa Merhi Reimert <mossa@sund.ku.dk>; Josiah Parry <josiah.parry@gmail.com>; Claus O. Wilke <wilke@austin.utexas.edu>; Hiroaki Yutani; Ilia A. Kosenkov <ilia.kosenkov@outlook.com>; Michael Milton <michael.r.milton@gmail.com> | https://github.com/extendr/extendr |
| `fastrand` | `2.5.0` | `Apache-2.0 OR MIT` | Stjepan Glavina <stjepang@gmail.com> | https://github.com/smol-rs/fastrand |
| `find-msvc-tools` | `0.1.16` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/cc-rs |
| `flate2` | `1.1.11` | `MIT OR Apache-2.0` | Alex Crichton <alex@alexcrichton.com>; Josh Triplett <josh@joshtriplett.org> | https://github.com/rust-lang/flate2-rs |
| `foldhash` | `0.2.0` | `Zlib` | Orson Peters <orsonpeters@gmail.com> | https://github.com/orlp/foldhash |
| `futures-core` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `futures-task` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `futures-util` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `generic-array` | `0.14.7` | `MIT` | Bartłomiej Kamiński <fizyk20@gmail.com>; Aaron Trent <novacrazy@gmail.com> | https://github.com/fizyk20/generic-array.git |
| `getrandom` | `0.4.3` | `MIT OR Apache-2.0` | The Rand Project Developers | https://github.com/rust-random/getrandom |
| `hashbrown` | `0.17.2` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/hashbrown |
| `iana-time-zone` | `0.1.65` | `MIT OR Apache-2.0` | Andrew Straw <strawman@astraw.com>; René Kijewski <rene.kijewski@fu-berlin.de>; Ryan Lopopolo <rjl@hyperbo.la> | https://github.com/strawlab/iana-time-zone |
| `iana-time-zone-haiku` | `0.1.2` | `MIT OR Apache-2.0` | René Kijewski <crates.io@k6i.de> | https://github.com/strawlab/iana-time-zone |
| `indexmap` | `2.14.2` | `Apache-2.0 OR MIT` | — | https://github.com/indexmap-rs/indexmap |
| `inotify` | `0.11.5` | `ISC` | — | https://github.com/hannobraun/inotify-rs |
| `inotify-sys` | `0.1.8` | `ISC` | Hanno Braun <hb@hannobraun.de> | https://github.com/hannobraun/inotify-sys |
| `itoa` | `1.0.19` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/itoa |
| `js-sys` | `0.3.107` | `MIT OR Apache-2.0` | The wasm-bindgen Developers | https://github.com/wasm-bindgen/wasm-bindgen/tree/master/crates/js-sys |
| `kqueue` | `1.2.1` | `MIT` | William Orr <will@worrbase.com> | https://gitlab.com/rust-kqueue/rust-kqueue |
| `kqueue-sys` | `1.1.2` | `MIT` | William Orr <will@worrbase.com>; Daniel (dmilith) Dettlaff <dmilith@me.com> | https://gitlab.com/rust-kqueue/rust-kqueue-sys |
| `lexical-parse-float` | `1.0.6` | `MIT/Apache-2.0` | Alex Huszagh <ahuszagh@gmail.com> | https://github.com/Alexhuszagh/rust-lexical |
| `lexical-parse-integer` | `1.0.6` | `MIT/Apache-2.0` | Alex Huszagh <ahuszagh@gmail.com> | https://github.com/Alexhuszagh/rust-lexical |
| `lexical-util` | `1.0.7` | `MIT/Apache-2.0` | Alex Huszagh <ahuszagh@gmail.com> | https://github.com/Alexhuszagh/rust-lexical |
| `libc` | `0.2.191` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/libc |
| `linux-raw-sys` | `0.12.1` | `Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT` | Dan Gohman <dev@sunfishcode.online> | https://github.com/sunfishcode/linux-raw-sys |
| `log` | `0.4.35` | `MIT OR Apache-2.0` | The Rust Project Developers | https://github.com/rust-lang/log |
| `memchr` | `2.8.3` | `Unlicense OR MIT` | Andrew Gallant <jamslam@gmail.com>; bluss | https://github.com/BurntSushi/memchr |
| `mio` | `1.2.5` | `MIT` | Carl Lerche <me@carllerche.com>; Thomas de Zeeuw <thomasdezeeuw@gmail.com>; Tokio Contributors <team@tokio.rs> | https://github.com/tokio-rs/mio |
| `nix` | `0.32.0` | `MIT` | — | https://github.com/nix-rust/nix |
| `notify` | `8.2.2` | `CC0-1.0` | Félix Saparelli <me@passcod.name>; Daniel Faust <hessijames@gmail.com>; Aron Heinecke <Ox0p54r36@t-online.de> | https://github.com/notify-rs/notify.git |
| `notify-debouncer-mini` | `0.7.0` | `MIT OR Apache-2.0` | Aron Heinecke <Ox0p54r36@t-online.de> | https://github.com/notify-rs/notify.git |
| `notify-types` | `2.2.0` | `MIT OR Apache-2.0` | Daniel Faust <hessijames@gmail.com> | https://github.com/notify-rs/notify.git |
| `num-traits` | `0.2.19` | `MIT OR Apache-2.0` | The Rust Project Developers | https://github.com/rust-num/num-traits |
| `objc2-core-foundation` | `0.3.2` | `Zlib OR Apache-2.0 OR MIT` | — | https://github.com/madsmtm/objc2 |
| `objc2-core-services` | `0.3.2` | `Zlib OR Apache-2.0 OR MIT` | — | https://github.com/madsmtm/objc2 |
| `once_cell` | `1.21.4` | `MIT OR Apache-2.0` | Aleksey Kladov <aleksey.kladov@gmail.com> | https://github.com/matklad/once_cell |
| `ooxmlsdk` | `0.15.0` | `MIT OR Apache-2.0` | KaiserY | https://github.com/KaiserY/ooxmlsdk |
| `ooxmlsdk-derive` | `0.15.0` | `MIT OR Apache-2.0` | KaiserY | https://github.com/KaiserY/ooxmlsdk |
| `paste` | `1.0.15` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/paste |
| `pin-project-lite` | `0.2.18` | `Apache-2.0 OR MIT` | — | https://github.com/taiki-e/pin-project-lite |
| `proc-macro2` | `1.0.107` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com>; Alex Crichton <alex@alexcrichton.com> | https://github.com/dtolnay/proc-macro2 |
| `quick-xml` | `0.41.0` | `MIT` | — | https://github.com/tafia/quick-xml |
| `quote` | `1.0.47` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/quote |
| `r-efi` | `6.0.0` | `MIT OR Apache-2.0 OR LGPL-2.1-or-later` | — | https://github.com/r-efi/r-efi |
| `rayon` | `1.12.0` | `MIT OR Apache-2.0` | — | https://github.com/rayon-rs/rayon |
| `rayon-core` | `1.13.0` | `MIT OR Apache-2.0` | — | https://github.com/rayon-rs/rayon |
| `regex` | `1.13.2` | `MIT OR Apache-2.0` | The Rust Project Developers; Andrew Gallant <jamslam@gmail.com> | https://github.com/rust-lang/regex |
| `regex-automata` | `0.4.19` | `MIT OR Apache-2.0` | The Rust Project Developers; Andrew Gallant <jamslam@gmail.com> | https://github.com/rust-lang/regex |
| `regex-syntax` | `0.8.12` | `MIT OR Apache-2.0` | The Rust Project Developers; Andrew Gallant <jamslam@gmail.com> | https://github.com/rust-lang/regex |
| `roxmltree` | `0.20.0` | `MIT OR Apache-2.0` | Yevhenii Reizner <razrfalcon@gmail.com> | https://github.com/RazrFalcon/roxmltree |
| `rustix` | `1.1.6` | `Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT` | Dan Gohman <dev@sunfishcode.online>; Jakub Konka <kubkon@jakubkonka.com> | https://github.com/bytecodealliance/rustix |
| `rustversion` | `1.0.23` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/rustversion |
| `same-file` | `1.0.6` | `Unlicense/MIT` | Andrew Gallant <jamslam@gmail.com> | https://github.com/BurntSushi/same-file |
| `serde` | `1.0.229` | `MIT OR Apache-2.0` | Erick Tryzelaar <erick.tryzelaar@gmail.com>; David Tolnay <dtolnay@gmail.com> | https://github.com/serde-rs/serde |
| `serde_core` | `1.0.229` | `MIT OR Apache-2.0` | Erick Tryzelaar <erick.tryzelaar@gmail.com>; David Tolnay <dtolnay@gmail.com> | https://github.com/serde-rs/serde |
| `serde_derive` | `1.0.229` | `MIT OR Apache-2.0` | Erick Tryzelaar <erick.tryzelaar@gmail.com>; David Tolnay <dtolnay@gmail.com> | https://github.com/serde-rs/serde |
| `serde_json` | `1.0.154` | `MIT OR Apache-2.0` | — | https://github.com/serde-rs/json |
| `sha2` | `0.10.9` | `MIT OR Apache-2.0` | RustCrypto Developers | https://github.com/RustCrypto/hashes |
| `shlex` | `2.0.1` | `MIT OR Apache-2.0` | comex <comexk@gmail.com>; Fenhl <fenhl@fenhl.net>; Adrian Taylor <adetaylor@chromium.org>; Alex Touchet <alextouchet@outlook.com>; Daniel Parks <dp+git@oxidized.org>; Garrett Berg <googberg@gmail.com> | https://github.com/comex/rust-shlex |
| `slab` | `0.4.12` | `MIT` | Carl Lerche <me@carllerche.com> | https://github.com/tokio-rs/slab |
| `streaming-iterator` | `0.1.9` | `MIT OR Apache-2.0` | Steven Fackler <sfackler@gmail.com> | https://github.com/sfackler/streaming-iterator |
| `syn` | `2.0.119` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/syn |
| `syn` | `3.0.10` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/syn |
| `tempfile` | `3.27.0` | `MIT OR Apache-2.0` | Steven Allen <steven@stebalien.com>; The Rust Project Developers; Ashley Mannix <ashleymannix@live.com.au>; Jason White <me@jasonwhite.io> | https://github.com/Stebalien/tempfile |
| `thiserror` | `2.0.21` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/thiserror |
| `thiserror-impl` | `2.0.21` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/thiserror |
| `tree-sitter` | `0.25.10` | `MIT` | Max Brunsfeld <maxbrunsfeld@gmail.com>; Amaan Qureshi <amaanq12@gmail.com> | https://github.com/tree-sitter/tree-sitter |
| `tree-sitter-language` | `0.1.7` | `MIT` | Max Brunsfeld <maxbrunsfeld@gmail.com>; Amaan Qureshi <amaanq12@gmail.com> | https://github.com/tree-sitter/tree-sitter |
| `tree-sitter-r` | `1.3.0` | `MIT` | Kevin Ushey <kevin@posit.co>; Jim Hester <james.f.hester@gmail.com>; Davis Vaughan <davis@posit.co> | https://github.com/r-lib/tree-sitter-r |
| `typed-path` | `0.13.0` | `MIT OR Apache-2.0` | Chip Senkbeil <chip@senkbeil.org> | https://github.com/chipsenkbeil/typed-path |
| `typenum` | `1.20.1` | `MIT OR Apache-2.0` | — | https://github.com/paholg/typenum |
| `unicode-ident` | `1.0.27` | `(MIT OR Apache-2.0) AND Unicode-3.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/unicode-ident |
| `uuid` | `1.26.1` | `Apache-2.0 OR MIT` | Ashley Mannix<ashleymannix@live.com.au>; Dylan DPC<dylan.dpc@gmail.com>; Hunar Roop Kahlon<hunar.roop@gmail.com> | https://github.com/uuid-rs/uuid |
| `version_check` | `0.9.5` | `MIT/Apache-2.0` | Sergio Benitez <sb@sergio.bz> | https://github.com/SergioBenitez/version_check |
| `walkdir` | `2.5.1` | `Unlicense/MIT` | Andrew Gallant <jamslam@gmail.com> | https://github.com/BurntSushi/walkdir |
| `wasi` | `0.11.1+wasi-snapshot-preview1` | `Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT` | The Cranelift Project Developers | https://github.com/bytecodealliance/wasi |
| `wasm-bindgen` | `0.2.130` | `MIT OR Apache-2.0` | The wasm-bindgen Developers | https://github.com/wasm-bindgen/wasm-bindgen |
| `wasm-bindgen-macro` | `0.2.130` | `MIT OR Apache-2.0` | The wasm-bindgen Developers | https://github.com/wasm-bindgen/wasm-bindgen/tree/master/crates/macro |
| `wasm-bindgen-macro-support` | `0.2.130` | `MIT OR Apache-2.0` | The wasm-bindgen Developers | https://github.com/wasm-bindgen/wasm-bindgen/tree/main/crates/macro-support |
| `wasm-bindgen-shared` | `0.2.130` | `MIT OR Apache-2.0` | The wasm-bindgen Developers | https://github.com/wasm-bindgen/wasm-bindgen/tree/master/crates/shared |
| `winapi-util` | `0.1.11` | `Unlicense OR MIT` | Andrew Gallant <jamslam@gmail.com> | https://github.com/BurntSushi/winapi-util |
| `windows-core` | `0.62.2` | `MIT OR Apache-2.0` | — | https://github.com/microsoft/windows-rs |
| `windows-implement` | `0.60.2` | `MIT OR Apache-2.0` | — | https://github.com/microsoft/windows-rs |
| `windows-interface` | `0.59.3` | `MIT OR Apache-2.0` | — | https://github.com/microsoft/windows-rs |
| `windows-link` | `0.2.1` | `MIT OR Apache-2.0` | — | https://github.com/microsoft/windows-rs |
| `windows-result` | `0.4.1` | `MIT OR Apache-2.0` | — | https://github.com/microsoft/windows-rs |
| `windows-strings` | `0.5.1` | `MIT OR Apache-2.0` | — | https://github.com/microsoft/windows-rs |
| `windows-sys` | `0.61.2` | `MIT OR Apache-2.0` | — | https://github.com/microsoft/windows-rs |
| `zeroize` | `1.9.2` | `Apache-2.0 OR MIT` | The RustCrypto Project Developers | https://github.com/RustCrypto/utils |
| `zeroize_derive` | `1.5.0` | `Apache-2.0 OR MIT` | The RustCrypto Project Developers | https://github.com/RustCrypto/utils |
| `zip` | `9.7.3` | `MIT` | Mathijs van de Nes <git@mathijs.vd-nes.nl>; Marli Frost <marli@frost.red>; Ryan Levick <ryan.levick@gmail.com>; Chris Hennick <hennickc@amazon.com> | https://github.com/zip-rs/zip2 |
| `zlib-rs` | `0.6.9` | `Zlib` | — | https://github.com/trifectatechfoundation/zlib-rs |
| `zmij` | `1.0.23` | `MIT` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/zmij |

---

## Part 2: Workspace-Only Dev, MCP, Benchmark & CLI Dependencies (`Cargo.toml`)

These 112 packages exist in the root workspace graph (`rword-dev-mcp`, `dev-dependencies` such as `criterion`, `proptest`, `insta`, and their transitive dependencies) and are **not** included in the `r-pkg/src/rust` R package build or CRAN vendor tarball. Together with the 120 shared packages from Part 1, they form the 232-package root workspace graph.

### 2.1 Workspace-Only Local Crate (1 package)

| Crate | Version | License | Authors | Repository |
| :--- | :--- | :--- | :--- | :--- |
| `rword-dev-mcp` | `0.4.0` | `MIT OR Apache-2.0` | — | — |

### 2.2 Workspace-Only External `crates.io` Dependencies (111 packages)

| Crate | Version | License | Authors | Repository |
| :--- | :--- | :--- | :--- | :--- |
| `adler2` | `2.0.1` | `0BSD OR MIT OR Apache-2.0` | Jonas Schievink <jonasschievink@gmail.com>; oyvindln <oyvindln@users.noreply.github.com> | https://github.com/oyvindln/adler2 |
| `alloca` | `0.4.0` | `MIT` | Adel Prokurov <adel.prokurov@gmail.com>; StackOverflowExcept1on | https://github.com/playXE/alloca-rs |
| `anes` | `0.1.6` | `MIT OR Apache-2.0` | Robert Vojta <rvojta@me.com> | https://github.com/zrzka/anes-rs |
| `anstream` | `1.0.0` | `MIT OR Apache-2.0` | — | https://github.com/rust-cli/anstyle.git |
| `anstyle` | `1.0.14` | `MIT OR Apache-2.0` | — | https://github.com/rust-cli/anstyle.git |
| `anstyle-parse` | `1.0.0` | `MIT OR Apache-2.0` | — | https://github.com/rust-cli/anstyle.git |
| `anstyle-query` | `1.1.5` | `MIT OR Apache-2.0` | — | https://github.com/rust-cli/anstyle.git |
| `anstyle-wincon` | `3.0.11` | `MIT OR Apache-2.0` | — | https://github.com/rust-cli/anstyle.git |
| `anyhow` | `1.0.105` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/anyhow |
| `base64` | `0.22.1` | `MIT OR Apache-2.0` | Marshall Pierce <marshall@mpierce.org> | https://github.com/marshallpierce/rust-base64 |
| `bit-set` | `0.11.1` | `Apache-2.0 OR MIT` | Alexis Beingessner <a.beingessner@gmail.com> | https://github.com/contain-rs/bit-vec |
| `bit-vec` | `0.10.2` | `Apache-2.0 OR MIT` | Alexis Beingessner <a.beingessner@gmail.com> | https://github.com/contain-rs/bit-vec |
| `borsh` | `1.8.1` | `MIT OR Apache-2.0` | Near Inc <hello@near.org> | https://github.com/near/borsh-rs |
| `borsh-derive` | `1.8.1` | `Apache-2.0` | Near Inc <hello@nearprotocol.com> | https://github.com/near/borsh-rs |
| `cast` | `0.3.0` | `MIT OR Apache-2.0` | Jorge Aparicio <jorge@japaric.io> | https://github.com/japaric/cast.rs |
| `chacha20` | `0.10.2` | `MIT OR Apache-2.0` | RustCrypto Developers | https://github.com/RustCrypto/stream-ciphers |
| `ciborium` | `0.2.2` | `Apache-2.0` | Nathaniel McCallum <npmccallum@profian.com> | https://github.com/enarx/ciborium |
| `ciborium-io` | `0.2.2` | `Apache-2.0` | Nathaniel McCallum <npmccallum@profian.com> | https://github.com/enarx/ciborium |
| `ciborium-ll` | `0.2.2` | `Apache-2.0` | Nathaniel McCallum <npmccallum@profian.com> | https://github.com/enarx/ciborium |
| `clap` | `4.6.10` | `MIT OR Apache-2.0` | — | https://github.com/clap-rs/clap |
| `clap_builder` | `4.6.10` | `MIT OR Apache-2.0` | — | https://github.com/clap-rs/clap |
| `clap_derive` | `4.6.9` | `MIT OR Apache-2.0` | — | https://github.com/clap-rs/clap |
| `clap_lex` | `1.1.2` | `MIT OR Apache-2.0` | — | https://github.com/clap-rs/clap |
| `colorchoice` | `1.0.5` | `MIT OR Apache-2.0` | — | https://github.com/rust-cli/anstyle.git |
| `console` | `0.16.6` | `MIT` | — | https://github.com/console-rs/console |
| `core_detect` | `1.0.0` | `MIT/Apache-2.0` | Thom Chiovoloni <chiovolonit@gmail.com> | https://github.com/thomcc/core_detect |
| `cpufeatures` | `0.3.1` | `MIT OR Apache-2.0` | RustCrypto Developers | https://github.com/RustCrypto/utils |
| `criterion` | `0.8.2` | `Apache-2.0 OR MIT` | Jorge Aparicio <japaricious@gmail.com>; Brook Heisler <brookheisler@gmail.com> | https://github.com/criterion-rs/criterion.rs |
| `criterion-plot` | `0.8.2` | `Apache-2.0 OR MIT` | Jorge Aparicio <japaricious@gmail.com>; Brook Heisler <brookheisler@gmail.com> | https://github.com/criterion-rs/criterion.rs |
| `crunchy` | `0.2.4` | `MIT` | Eira Fransham <jackefransham@gmail.com> | https://github.com/eira-fransham/crunchy |
| `darling` | `0.21.3` | `MIT` | Ted Driggs <ted.driggs@outlook.com> | https://github.com/TedDriggs/darling |
| `darling_core` | `0.21.3` | `MIT` | Ted Driggs <ted.driggs@outlook.com> | https://github.com/TedDriggs/darling |
| `darling_macro` | `0.21.3` | `MIT` | Ted Driggs <ted.driggs@outlook.com> | https://github.com/TedDriggs/darling |
| `dyn-clone` | `1.0.20` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/dyn-clone |
| `encode_unicode` | `1.0.0` | `Apache-2.0 OR MIT` | Torbjørn Birch Moltu <t.b.moltu@lyse.net> | https://github.com/tormol/encode_unicode |
| `fdeflate` | `0.3.7` | `MIT OR Apache-2.0` | The image-rs Developers | https://github.com/image-rs/fdeflate |
| `fnv` | `1.0.7` | `Apache-2.0 / MIT` | Alex Crichton <alex@alexcrichton.com> | https://github.com/servo/rust-fnv |
| `futures` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `futures-channel` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `futures-executor` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `futures-io` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `futures-macro` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `futures-sink` | `0.3.34` | `MIT OR Apache-2.0` | — | https://github.com/rust-lang/futures-rs |
| `half` | `2.7.1` | `MIT OR Apache-2.0` | Kathryn Long <squeeself@gmail.com> | https://github.com/VoidStarKat/half-rs |
| `heck` | `0.5.0` | `MIT OR Apache-2.0` | — | https://github.com/withoutboats/heck |
| `ident_case` | `1.0.1` | `MIT/Apache-2.0` | Ted Driggs <ted.driggs@outlook.com> | https://github.com/TedDriggs/ident_case |
| `insta` | `1.49.0` | `Apache-2.0` | Armin Ronacher <armin.ronacher@active-4.com> | https://github.com/mitsuhiko/insta |
| `is_terminal_polyfill` | `1.70.2` | `MIT OR Apache-2.0` | — | https://github.com/polyfill-rs/is_terminal_polyfill |
| `itertools` | `0.13.0` | `MIT OR Apache-2.0` | bluss | https://github.com/rust-itertools/itertools |
| `lazy_static` | `1.5.1` | `MIT OR Apache-2.0` | Marvin Löbel <loebel.marvin@gmail.com> | https://github.com/rust-lang-nursery/lazy-static.rs |
| `lock_api` | `0.4.14` | `MIT OR Apache-2.0` | Amanieu d'Antras <amanieu@gmail.com> | https://github.com/Amanieu/parking_lot |
| `matchers` | `0.2.0` | `MIT` | Eliza Weisman <eliza@buoyant.io> | https://github.com/hawkw/matchers |
| `miniz_oxide` | `0.8.9` | `MIT OR Zlib OR Apache-2.0` | Frommi <daniil.liferenko@gmail.com>; oyvindln <oyvindln@users.noreply.github.com>; Rich Geldreich richgel99@gmail.com | https://github.com/Frommi/miniz_oxide/tree/master/miniz_oxide |
| `miniz_oxide` | `0.9.1` | `MIT OR Zlib OR Apache-2.0` | Frommi <daniil.liferenko@gmail.com>; oyvindln <oyvindln@users.noreply.github.com>; Rich Geldreich richgel99@gmail.com | https://github.com/Frommi/miniz_oxide/tree/master/miniz_oxide |
| `nu-ansi-term` | `0.50.3` | `MIT` | ogham@bsago.me; Ryan Scheel (Havvy) <ryan.havvy@gmail.com>; Josh Triplett <josh@joshtriplett.org>; The Nushell Project Developers | https://github.com/nushell/nu-ansi-term |
| `once_cell_polyfill` | `1.70.2` | `MIT OR Apache-2.0` | — | https://github.com/polyfill-rs/once_cell_polyfill |
| `oorandom` | `11.1.5` | `MIT` | Simon Heath <icefox@dreamquest.io> | https://hg.sr.ht/~icefox/oorandom |
| `page_size` | `0.6.0` | `MIT/Apache-2.0` | Philip Woods <elzairthesorcerer@gmail.com> | https://github.com/Elzair/page_size_rs |
| `parking_lot` | `0.12.5` | `MIT OR Apache-2.0` | Amanieu d'Antras <amanieu@gmail.com> | https://github.com/Amanieu/parking_lot |
| `parking_lot_core` | `0.9.12` | `MIT OR Apache-2.0` | Amanieu d'Antras <amanieu@gmail.com> | https://github.com/Amanieu/parking_lot |
| `plotters` | `0.3.7` | `MIT` | Hao Hou <haohou302@gmail.com> | https://github.com/plotters-rs/plotters |
| `plotters-backend` | `0.3.7` | `MIT` | Hao Hou <haohou302@gmail.com> | https://github.com/plotters-rs/plotters |
| `plotters-svg` | `0.3.7` | `MIT` | Hao Hou <haohou302@gmail.com> | https://github.com/plotters-rs/plotters.git |
| `png` | `0.18.1` | `MIT OR Apache-2.0` | The image-rs Developers | https://github.com/image-rs/image-png |
| `proc-macro-crate` | `3.5.0` | `MIT OR Apache-2.0` | Bastian Köcher <git@kchr.de> | https://github.com/bkchr/proc-macro-crate |
| `proptest` | `1.12.0` | `MIT OR Apache-2.0` | Jason Lingle | https://github.com/proptest-rs/proptest |
| `quick-error` | `1.2.3` | `MIT/Apache-2.0` | Paul Colomiets <paul@colomiets.name>; Colin Kiegel <kiegel@gmx.de> | http://github.com/tailhook/quick-error |
| `rand` | `0.10.4` | `MIT OR Apache-2.0` | The Rand Project Developers; The Rust Project Developers | https://github.com/rust-random/rand |
| `rand_core` | `0.10.1` | `MIT OR Apache-2.0` | The Rand Project Developers | https://github.com/rust-random/rand_core |
| `rand_xorshift` | `0.5.0` | `MIT OR Apache-2.0` | The Rand Project Developers; The Rust Project Developers | https://github.com/rust-random/rngs |
| `redox_syscall` | `0.5.18` | `MIT` | Jeremy Soller <jackpot51@gmail.com> | https://gitlab.redox-os.org/redox-os/syscall |
| `ref-cast` | `1.0.27` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/ref-cast |
| `ref-cast-impl` | `1.0.27` | `MIT OR Apache-2.0` | David Tolnay <dtolnay@gmail.com> | https://github.com/dtolnay/ref-cast |
| `rmcp` | `0.8.5` | `MIT` | — | https://github.com/modelcontextprotocol/rust-sdk/ |
| `rmcp-macros` | `0.8.5` | `MIT` | — | https://github.com/modelcontextprotocol/rust-sdk/ |
| `rusty-fork` | `0.3.1` | `MIT/Apache-2.0` | Jason Lingle | https://github.com/altsysrq/rusty-fork |
| `schemars` | `1.2.3` | `MIT` | Graham Esau <gesau@hotmail.co.uk> | https://github.com/GREsau/schemars |
| `schemars_derive` | `1.2.3` | `MIT` | Graham Esau <gesau@hotmail.co.uk> | https://github.com/GREsau/schemars |
| `scopeguard` | `1.2.0` | `MIT OR Apache-2.0` | bluss | https://github.com/bluss/scopeguard |
| `serde_derive_internals` | `0.30.0` | `MIT OR Apache-2.0` | Erick Tryzelaar <erick.tryzelaar@gmail.com>; David Tolnay <dtolnay@gmail.com> | https://github.com/serde-rs/serde |
| `sharded-slab` | `0.1.7` | `MIT` | Eliza Weisman <eliza@buoyant.io> | https://github.com/hawkw/sharded-slab |
| `signal-hook-registry` | `1.4.8` | `MIT OR Apache-2.0` | Michal 'vorner' Vaner <vorner@vorner.cz>; Masaki Hara <ackie.h.gmai@gmail.com> | https://github.com/vorner/signal-hook |
| `simd-adler32` | `0.3.10` | `MIT` | Marvin Countryman <me@maar.vin> | https://github.com/mcountryman/simd-adler32 |
| `similar` | `2.7.0` | `Apache-2.0` | Armin Ronacher <armin.ronacher@active-4.com>; Pierre-Étienne Meunier <pe@pijul.org>; Brandon Williams <bwilliams.eng@gmail.com> | https://github.com/mitsuhiko/similar |
| `smallvec` | `1.16.6` | `MIT OR Apache-2.0` | The Servo Project Developers | https://github.com/smallvec/smallvec |
| `socket2` | `0.6.5` | `MIT OR Apache-2.0` | Alex Crichton <alex@alexcrichton.com>; Thomas de Zeeuw <thomasdezeeuw@gmail.com> | https://github.com/rust-lang/socket2 |
| `strsim` | `0.11.1` | `MIT` | Danny Guo <danny@dannyguo.com>; maxbachmann <oss@maxbachmann.de> | https://github.com/rapidfuzz/strsim-rs |
| `thread_local` | `1.1.10` | `MIT OR Apache-2.0` | Amanieu d'Antras <amanieu@gmail.com> | https://github.com/Amanieu/thread_local-rs |
| `tinytemplate` | `1.2.1` | `Apache-2.0 OR MIT` | Brook Heisler <brookheisler@gmail.com> | https://github.com/bheisler/TinyTemplate |
| `tokio` | `1.54.1` | `MIT` | Tokio Contributors <team@tokio.rs> | https://github.com/tokio-rs/tokio |
| `tokio-macros` | `2.7.2` | `MIT` | Tokio Contributors <team@tokio.rs> | https://github.com/tokio-rs/tokio |
| `tokio-util` | `0.7.20` | `MIT` | Tokio Contributors <team@tokio.rs> | https://github.com/tokio-rs/tokio |
| `toml_datetime` | `1.1.3+spec-1.1.0` | `MIT OR Apache-2.0` | — | https://github.com/toml-rs/toml |
| `toml_edit` | `0.25.21+spec-1.1.0` | `MIT OR Apache-2.0` | — | https://github.com/toml-rs/toml |
| `toml_parser` | `1.1.7+spec-1.1.0` | `MIT OR Apache-2.0` | — | https://github.com/toml-rs/toml |
| `tracing` | `0.1.44` | `MIT` | Eliza Weisman <eliza@buoyant.io>; Tokio Contributors <team@tokio.rs> | https://github.com/tokio-rs/tracing |
| `tracing-attributes` | `0.1.31` | `MIT` | Tokio Contributors <team@tokio.rs>; Eliza Weisman <eliza@buoyant.io>; David Barsky <dbarsky@amazon.com> | https://github.com/tokio-rs/tracing |
| `tracing-core` | `0.1.36` | `MIT` | Tokio Contributors <team@tokio.rs> | https://github.com/tokio-rs/tracing |
| `tracing-log` | `0.2.0` | `MIT` | Tokio Contributors <team@tokio.rs> | https://github.com/tokio-rs/tracing |
| `tracing-subscriber` | `0.3.23` | `MIT` | Eliza Weisman <eliza@buoyant.io>; David Barsky <me@davidbarsky.com>; Tokio Contributors <team@tokio.rs> | https://github.com/tokio-rs/tracing |
| `unarray` | `0.1.4` | `MIT OR Apache-2.0` | — | https://github.com/cameron1024/unarray |
| `utf8parse` | `0.2.2` | `Apache-2.0 OR MIT` | Joe Wilm <joe@jwilm.com>; Christian Duerr <contact@christianduerr.com> | https://github.com/alacritty/vte |
| `valuable` | `0.1.1` | `MIT` | — | https://github.com/tokio-rs/valuable |
| `wait-timeout` | `0.2.1` | `MIT/Apache-2.0` | Alex Crichton <alex@alexcrichton.com> | https://github.com/alexcrichton/wait-timeout |
| `web-sys` | `0.3.107` | `MIT OR Apache-2.0` | The wasm-bindgen Developers | https://github.com/wasm-bindgen/wasm-bindgen/tree/master/crates/web-sys |
| `winapi` | `0.3.9` | `MIT/Apache-2.0` | Peter Atashian <retep998@gmail.com> | https://github.com/retep998/winapi-rs |
| `winapi-i686-pc-windows-gnu` | `0.4.0` | `MIT/Apache-2.0` | Peter Atashian <retep998@gmail.com> | https://github.com/retep998/winapi-rs |
| `winapi-x86_64-pc-windows-gnu` | `0.4.0` | `MIT/Apache-2.0` | Peter Atashian <retep998@gmail.com> | https://github.com/retep998/winapi-rs |
| `winnow` | `1.0.5` | `MIT` | — | https://github.com/winnow-rs/winnow |
| `zerocopy` | `0.8.66` | `BSD-2-Clause OR Apache-2.0 OR MIT` | — | https://github.com/google/zerocopy |
| `zerocopy-derive` | `0.8.66` | `BSD-2-Clause OR Apache-2.0 OR MIT` | — | https://github.com/google/zerocopy |
