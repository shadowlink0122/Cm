# PRのCIで変更に関係するテストだけを実行する構成

## 概要

- `main` 向け以外のPR（`feature/vX.Y.Z` 向けの修正PR）で、変更に関係するテストだけをCIで実行する構成を検討する
- `main` 向けのリリースPRでは、従来どおり両OSで全テストを実行してデグレーションを確認する
- 本文書は次の内容をまとめる
  - 現状のCI、ソース、ビルドの定義、テストの構成の調査結果
  - 変更した場所から実行するテストを選ぶ方式と、その規則
  - 必要な構成の変更とフォルダ構成の案、その影響範囲
  - 導入の順序
- 関連issue: [#327](https://github.com/shadowlink0122/Cm/issues/327)
  - #327 は全PRでCIを実行する運用を前提に書かれているが、現在はマージ先が `main` のPRでだけCIを実行しているため、本文書は現在の運用を前提にする
- 調査は `feature/v0.18.0` の `0b6ea3ca` で行い、数値は2026-12-13の計測による

## 現状（観測）

### CIの構成

- `.github/workflows/ci.yml` は、マージ先が `main` のPR、`main` と `develop` へのpush、手動実行で起動する
- 1回の実行は45ジョブで、うち20ジョブがmacOSで動く（調査の時点。#920 の後はgtestのジョブが2つになり、31ジョブになった）
- 調査の後に、下の表の `build` から後のジョブは `.github/workflows/platform.yml` へ移り、`ci.yml` がOSごとに1回ずつ呼ぶ形になった（片方のOSの遅れや失敗が、もう片方のOSのジョブを止めない）
  - gtest、統合テスト、ツール群のテスト、UEFIとベアメタルのコンパイル、ベンチマークは1つの `test` ジョブになり、どのテストをどのジョブで動かすかを、`ci.yml` の `tests` がOSごとに決める（Ubuntuは18個、macOSは3個のジョブ）
  - `-O1` と `-O2` の統合テストも、Ubuntuだけで動かすようになった
  - macOSのランナーを割り当てられずに取り消されたジョブは、`.github/workflows/rerun-unacquired.yml` が再実行する

| ジョブ | 数 | 内容 |
|---|---|---|
| `changes` | 1 | `dorny/paths-filter` でコードの変更とVSCode拡張の変更を判定する |
| `lint` | 1 | C++の整形、層の依存、ビルトインのシグネチャを検査する |
| `extension-lint` | 1 | VSCode拡張のlintとテスト |
| `build` | 2 | ubuntuとmacOSでビルドし、成果物を後続のジョブへ渡す |
| `unit-test` | 6 | 2OS × gtest 3本 |
| `cpp-regression-test` | 10 | 2OS × gtest 5本 |
| `integration-test` | 20 | 2OS × 5バックエンド（jit、llvm、llvm-wasm、js、sv）× `-O0`/`-O3` |
| `baremetal-test` | 1 | UEFIとベアメタルのコンパイル、examplesの検査 |
| `tooling-test` | 2 | `cm test`、libs、i18n、linter、サニタイザ、TypeScriptの各E2E |
| `benchmark` | 1 | ベンチマーク |

- 変更の判定は `changes` ジョブの「コードか」「VSCode拡張か」の2種類だけで、コードに触れる変更では常に全マトリクスを実行する
- 直近の実行（リリースPR #83、`0b6ea3ca`）の所要時間
  - 起動から完了までは約14分だった
  - ジョブの実行時間の合計は約62分で、内訳はmacOSが41.5分、ubuntuが20.2分だった
  - 統合テストの1ジョブは、ubuntuで0.4〜1.7分、macOSで0.8〜4.8分かかり、同じ構成ではmacOSがubuntuの約2〜3倍遅い
  - ビルドはccacheが効くため、両OSとも2分弱だった
- GitHub-hostedランナーの同時実行数には上限がある（[GitHub Docs: Actions limits](https://docs.github.com/en/actions/reference/limits)）
  - 全体の上限は、Freeプランで20ジョブ、Proプランで40ジョブ、Teamプランで60ジョブである
  - macOSの上限は、Enterprise以外のプランでは5ジョブである
- 1回の実行に含まれるmacOSの20ジョブは5つずつしか進まないため、1回の実行の中でも待ちが生じる
- 修正PRが20件並ぶとmacOSのジョブは400件になり、5つずつ順に消化するため数時間の待ちになる
  - 2026-12-13に全PRでCIを実行したときに待ち行列が詰まったのは、主にこの上限による

### CIで実行されていないgtest（#920 で解消済み）

- #920 で、CIはビルドした全てのgtest（`build/bin/*_test`）を `scripts/ci/run_gtests.sh` で実行するようになり、この節の問題は解消した
  - ジョブは `unit-test` と `cpp-regression-test` から、OSごとに1つの `cpp-test` へまとまった
  - 以下は調査の時点の記録として残す
- `unit-test` と `cpp-regression-test` は、実行するgtestのバイナリ名をマトリクスに列挙している
- CMakeに登録されたgtestは19本（ラベル `unit` が8本、`regression` が11本）あるが、CIで実行されるのは8本だけで、残り11本はCIで一度も実行されない

| ラベル | CIで実行される | CIで実行されない |
|---|---|---|
| `unit` | `lexer_test`、`error_test`、`mir_pass_test` | `i18n_test`、`layout_test`、`mir_splitter_test`、`naming_rules_test`、`typekey_test` |
| `regression` | `hir_lowering_test`、`mir_lowering_test`、`mir_optimization_test`、`sv_codegen_test`、`formatter_test` | `derive_expansion_test`、`dtor_copy_diag_test`、`hir_type_audit_test`、`lambda_capture_test`、`narrowing_diag_test`、`nested_hoist_test` |

- 実行されない11本は、v0.16.2からv0.18.0にかけて追加されたもので、CIのマトリクスには書き足されていない
  - 例えば、v0.18.0のラムダのキャプチャ解析の修正で追加した `lambda_capture_test` も実行されていない
  - これらのgtestが検出するはずの回帰は、CIでは見つからない
  - 実際に、調査の後で #339 と #312 がマージ先で組み合わさって `DtorCopyDiagTest` の2件が失敗するようになったが、`dtor_copy_diag_test` はCIで実行されないため、リリースPRのCIには現れない
- 今後追加するgtestも、マトリクスに書き足さない限り実行されない
  - 調査の後に #348 で追加した `js_emitter_test` は、同じPRでマトリクスにも書き足したため実行されている（登録は20本、CIで実行されるのは9本になった）
- ローカルの `make test-unit` と `make test-regression` は、`ctest -L unit` と `ctest -L regression` で登録済みの全バイナリを実行するため、CIだけが抜けている
- `mir_interpreter_test` は `CMakeLists.txt` で登録がコメントアウトされており、どこでも実行されない

### ソースの構成と依存

- `src/internal` は層ごとのディレクトリに分かれ、`scripts/check_layer_deps.py` が層の間の依存の向きを検査している
  - 最下層は `base` で、`syntax`、`types`、`hir`、`mir` などがその上に積まれる
  - `codegen` は `base`、`hir`、`mir`、`syntax` に依存する1つの層として扱われ、その中のバックエンドの境界は検査されていない
- `codegen` の中を `#include` で調べた依存と、それぞれの部位を使うターゲットは次のとおり

| 部位 | 主な依存先 | 使うターゲット |
|---|---|---|
| `codegen/llvm/core`、`codegen/llvm/monitoring` | `codegen/common`、`mir`、`mir/lowering` | jit、native、wasm、UEFI、ベアメタル |
| `codegen/llvm/jit` | `codegen/llvm/core` | jit |
| `codegen/llvm/native`（`runtime/` 以外） | `codegen/llvm/core`、`codegen/llvm/optimizations`、`codegen/common` | native、wasm、UEFI、ベアメタル |
| `codegen/llvm/optimizations` | `mir` | native、wasm、UEFI、ベアメタル |
| `codegen/llvm/native/runtime` | `codegen/common/runtime` | native、jit |
| `codegen/llvm/wasm` | `codegen/common/runtime` | wasm |
| `codegen/common/runtime` | なし | native、jit、wasm |
| `codegen/common/builtin_registry.hpp` | なし | jit、native、wasm、UEFI、ベアメタル、js |
| `codegen/js` | `codegen/common`、`mir`、`hir` | js、ts |
| `codegen/sv`、`codegen` 直下の `buffered.*` | `mir`、`mir/analysis` | sv |

- フォルダの名前と実態が食い違っている箇所がある
  - `codegen/llvm/native/codegen/`（`driver.cpp`、`optimize.cpp`、`emit.cpp`、`link.cpp`）と、`codegen/llvm/native/` 直下の `codegen.hpp`、`target.*`、`loop_detector.*`、`safe_codegen.hpp`、`pass_debugger.hpp` は、nativeだけでなくwasm、UEFI、ベアメタルの事前コンパイルでも共通に使われる
  - `link.cpp` はターゲットごとに、システムのリンカ、`wasm-ld`、`lld-link` を呼び分けている
  - `codegen/llvm/wasm/` にあるのはwasmのランタイム（C）と小さな生成器（`generator.*`）だけで、wasmのコード生成の本体は `codegen/llvm/core` と `codegen/llvm/native` にある
  - JITは `codegen/llvm/core` と `codegen/llvm/jit` だけを使い、`codegen/llvm/native/codegen/` を通らない
- ほかのソースから参照されていないファイルがある
  - `codegen/common/type_converter.*`（`TypeConverter`）は、`cm` のビルドには含まれるが、ほかのソースから使われていない
  - `codegen/common/format/`（`core.h`、`format_api.h`、`format_impl.h`、`spec.h`）は、ソースからもビルドの定義からも参照されていない
- ターゲットの分岐は共通部にもある
  - `codegen/llvm/core` では6ファイル（`context.cpp`、`intrinsics.cpp`、`interface.cpp`、`operators.cpp`、`print_codegen.cpp`、`translate/program.cpp`）にwasmやUEFIなどの分岐がある
  - `mir/lowering` と単相化も `base/target.hpp` を参照し、ターゲットに依存するレイアウト（wasm32のポインタ幅など）を扱う
- ランタイムの組み込み方
  - nativeのランタイム（`codegen/llvm/native/runtime/*.c` と `codegen/common/runtime/`）は、CMakeで `build/lib/cm_runtime.o` にまとめられ、`cm` 本体（JITの実行時）とnativeの実行ファイルの両方にリンクされる
  - wasmのランタイムは、CMakeで `build/lib/cm_runtime_wasm.o` にまとめられ、wasmの実行ファイルにリンクされる
  - `libs/native/` のC++の実装（同期、スレッド、ネットワーク、HTTP、GPU）は `cm` 本体にも組み込まれる
  - これらはmacOSとLinuxの差が出やすい部位である
- `cm` は全バックエンドを含む1つの実行ファイルなので、ビルドは常に全体を作る
  - ccacheによりビルドは2分弱で済むため、ビルドの部分化は検討の対象にしない

### ビルドの定義

- `CMakeLists.txt`（1,104行）は、`cm` のソースの一覧、ランタイムのビルド、gtestの登録を1つのファイルにまとめている
  - ソースの一覧は239行目からの `set(CM_*_SOURCES ...)` にある
  - gtestの登録は `if(BUILD_TESTING)` の中（746行目から1101行目）にある
- そのため、ソースのファイルを1つ足すPRやgtestを1本足すPRも、ビルドの定義を変えたPRとして扱うしかない
  - 99件のPR（後述）のうち8件は、`CMakeLists.txt` を変えたことだけが理由で、macOSでも全テストを実行する判定になった
  - `CMakeLists.txt` を変えたPRを9件調べたところ、7件は新しいソースのファイル（例: `src/internal/mir/lowering/drop/glue.cpp`）を一覧に足すもの、1件はgtestを登録するもの、1件はランタイムの依存を足すものだった

### テストの構成

| 場所 | テスト数 | 実行するバックエンドと入口 |
|---|---|---|
| `tests/common/`（18カテゴリ） | 920 | jit、llvm、llvm-wasm、js（`//! platform:` で個別に除外） |
| `tests/llvm/` | 45 | llvm、jit |
| `tests/js/` | 9 | js |
| `tests/sv/` | 153 | sv |
| `tests/ts/` | 9 | `make test-ts`（`cm run --target=ts`） |
| `tests/uefi/` | 22 | `make test-uefi` |
| `tests/baremetal/` | 14 | `make test-baremetal` |
| `tests/i18n/`、`tests/linter/`、`tests/cmtest/`、`tests/sanitize/`、`tests/libs/` | — | ツール群のテストの各 `make` ターゲット |
| `tests/unit/`、`tests/regression/` | gtest 19本 | `ctest -L unit`、`ctest -L regression` |

- `tests/common/` は言語機能（配列、文字列、ジェネリクスなど）で分類されており、コンパイラの部位との対応は無い
- `tests/unified_test_runner.sh` の入口
  - `-b` でバックエンドを、`-c` でカテゴリを指定する
  - カテゴリは `common:modules/namespace` のように、サブフォルダの単位まで指定できる
  - テストのファイルを個別に指定する入口は無い
  - `get_platform_dirs` は `tests/jit/` と `tests/wasm/` も参照するが、どちらのディレクトリも存在しない
- `make test-cm-test` はJITとSVの両方の流れを、`make test-sanitize` はnative、wasm、jitを検査する
- 標準ライブラリのimport
  - `tests/common/` の `.cm` 966本のうち801本が `std` のモジュールをimportし、そのうち796本が `std::io` をimportする
  - `std::io` 以外は、`std::collections` が34本、`std::mem` が19本、`std::strings` が16本と少なく、importで選べば対象を大きく絞れる

### コンパイラの出力オプション

- 中間表現や生成物を表示するオプションがある
  - `--mir-opt` — 最適化後のMIRを表示する
  - `--lir-opt` — 最適化後のLLVM IRを表示する（表示の後にリンクまで行う）
  - `--target=js` — JavaScriptを出力する
- `--emit-llvm` はヘルプで「LLVM IRを生成」と説明されているが、オプションの値（`Options::emit_llvm`）を読む箇所が無く、実行ファイルを出力する
  - テストランナーはwasm、UEFI、ベアメタルのコンパイルでこのオプションを付けているが、効果は無い

### 実際のPRの変更範囲

- `feature/v0.18.0` 向けのPR 99件（マージ済み72件、open 27件）の変更ファイルを、部位ごとに数えた（1件のPRが複数の部位に触れる場合はそれぞれに数える）

| 部位 | PR数 |
|---|---|
| `tests/common` | 90 |
| `mir` | 39 |
| `types` | 34 |
| `codegen/js` | 29 |
| `codegen/llvm/core` | 22 |
| `hir` | 14 |
| `base/messages` | 13 |
| CIとビルドの定義 | 12 |
| `codegen/common` | 11 |
| `codegen/llvm/native` | 9 |
| `codegen/llvm/wasm` | 8 |
| `syntax` | 6 |
| `codegen/sv` | 6 |
| `libs/std` | 5 |

- テストとドキュメントを除いて見ると、`codegen/js` だけを変えたPRが11件、`mir` だけを変えたPRが11件ある
- 99件中67件は、フロントエンドかMIR（`syntax`、`types`、`hir`、`mir` など）に触れているか、ビルドやCIの定義を変えている

## 期待（あるべき挙動）

- feature向けのPRでは、変更していない部位のテストを実行しない
- 全バックエンドに共通する部位を変えたときは、全バックエンドで確かめる
- 特定のバックエンドを変えたときは、その部位を使うターゲットだけで確かめる
  - LLVMの中でも部位によって使うターゲットが違う（下の表）
  - `codegen/llvm/core` はjitとnativeだけでなく、wasm、UEFI、ベアメタルも使う
- テストだけを変えたときは、そのテストだけを関係するバックエンドで確かめる
- 判定できない変更（ビルドの定義、CIの設定とスクリプト、テストランナー）では全テストを実行する
- OSの差が出やすい部位を変えたときだけ、macOSでも確かめる
- `main` 向けのリリースPRでは、両OSで全テストを実行し、選択実行の見逃しを検出する

| LLVMの中で変えた部位 | 確かめるターゲット |
|---|---|
| `codegen/llvm/jit/` | jit |
| `codegen/llvm/core/` | jit、native、wasm、UEFI、ベアメタル |
| `codegen/llvm/native/codegen/`、`codegen/llvm/native/target.*`、`codegen/llvm/optimizations/` | native、wasm、UEFI、ベアメタル |
| `codegen/llvm/native/runtime/` | native、jit |
| `codegen/llvm/wasm/` | wasm |

## 選択の方式

### 方式1: パスの対応表

- 変更したファイルのパスを対応表に当て、実行するテストを選ぶ
- 複数の規則に当たる変更では、選ばれたものの和集合を実行する（全テストが1つでも選ばれれば全テスト）
- どの規則にも当たらないパスは全テストにする
- `src/` 配下を変えたときは、gtestを常に実行する（ubuntuでは1ジョブ1分ほどで終わるため）

| 変更したパス | 実行するテスト | OS |
|---|---|---|
| `docs/**`、リポジトリ直下の `*.md` | なし（`docs-build.yml` がドキュメントのビルドを確かめる） | — |
| `vscode-extension/**` | 拡張のlintとテスト | ubuntu |
| `.github/workflows/**`、`scripts/**`、`Makefile`、`CMakeLists.txt`、`VERSION` | 全テスト | 両OS |
| `tests/runner/**`、`tests/unified_test_runner.sh` | 全テスト | 両OS |
| `src/internal/` の `base`（`messages/` 以外）、`diagnostics`、`syntax`、`types`、`hir`、`mir`、`macro`、`preprocessor`、`module` | 全テスト（方式2で絞れる） | ubuntu |
| `src/cmd/cm/` のうち `backend/` と `fmt.cpp` 以外 | 全テスト | ubuntu |
| `src/internal/lint/config.*` | 全テスト（`.cmconfig.yml` の読み込みは `cm` の全コマンドが通る） | ubuntu |
| `src/internal/base/messages/**` | gtest、`make test-i18n`、`make test-lint`、jitの全カテゴリ（`-O0`） | ubuntu |
| `src/internal/fmt/**`、`src/cmd/cm/fmt.cpp` | gtest、`cm fmt --check` | ubuntu |
| `src/internal/lint/`（`config.*` 以外） | gtest、`make test-lint` | ubuntu |
| `src/internal/codegen/js/**`、`src/cmd/cm/backend/js.cpp`、`libs/js/**`、`libs/web/**` | js（`-O0`/`-O3`）、`make test-ts` | ubuntu |
| `src/internal/codegen/sv/**`、`src/internal/codegen/buffered.*`、`src/cmd/cm/backend/sv.cpp` | sv（`-O0`/`-O3`）、`sv_codegen_test`、`make test-cm-test` | ubuntu |
| `src/internal/codegen/llvm/jit/**` | jit（`-O0`/`-O3`）、`make test-cm-test` | ubuntu |
| `src/cmd/cm/backend/run.cpp` | jit（`-O0`/`-O3`）、`make test-cm-test`、`make test-ts` | ubuntu |
| `src/internal/codegen/llvm/core/**`、`src/internal/codegen/llvm/monitoring/**` | jit、llvm、llvm-wasm（各 `-O0`/`-O3`）、UEFIとベアメタル、`make test-sanitize`、`make test-libs` | ubuntu |
| `src/internal/codegen/llvm/native/`（`runtime/` 以外）、`src/internal/codegen/llvm/optimizations/**`、`src/cmd/cm/backend/llvm.cpp` | llvm、llvm-wasm（各 `-O0`/`-O3`）、UEFIとベアメタル、`make test-sanitize` | 両OS |
| `src/internal/codegen/llvm/native/runtime/**`、`libs/native/**` | jit、llvm（各 `-O0`/`-O3`）、`make test-sanitize`、`make test-libs`、`make test-cm-test` | 両OS |
| `src/internal/codegen/common/runtime/**` | jit、llvm、llvm-wasm（各 `-O0`/`-O3`）、`make test-sanitize`、`make test-libs` | 両OS |
| `src/internal/codegen/llvm/wasm/**`、`libs/wasm/**` | llvm-wasm（`-O0`/`-O3`）、`make test-sanitize` | ubuntu |
| `src/internal/codegen/common/builtin_registry.hpp` | jit、llvm、llvm-wasm、js（各 `-O0`/`-O3`）、UEFIとベアメタル | ubuntu |
| `libs/std/**` | 全バックエンド（方式2では出力が変わったテストに絞られる） | ubuntu |
| `libs/uefi/**`、`examples/**` | UEFIとベアメタル、examplesの検査 | ubuntu |
| `tests/common/**` | 変更したテストだけを jit、llvm、llvm-wasm、js（各 `-O0`/`-O3`）で | ubuntu |
| `tests/llvm/**` | 変更したテストだけを llvm、jit で | 両OS |
| `tests/js/**` | 変更したテストだけを js で | ubuntu |
| `tests/sv/**` | 変更したテストだけを sv で | ubuntu |
| `tests/uefi/**`、`tests/baremetal/**` | UEFIとベアメタル | ubuntu |
| `tests/ts/**`、`tests/i18n/**`、`tests/linter/**`、`tests/cmtest/**`、`tests/test_cm_test.sh`、`tests/libs/**` | 対応する `make test-*` | ubuntu |
| `tests/sanitize/**` | `make test-sanitize` | 両OS |
| `tests/unit/**`、`tests/regression/**` | gtest | ubuntu |
| `tests/benchmarks/**` | ベンチマーク | ubuntu |
| 上のどれにも当たらないパス（例: `src/internal/codegen/common/type_converter.*`） | 全テスト | 両OS |

- テストの変更の扱い
  - 伴走ファイルの無いヘルパーモジュール（ほかのテストからimportされる `.cm`）を変えたときは、同じカテゴリ（`tests/common/<カテゴリ>/`）のテストをまとめて実行する
  - `.expect.<backend>` だけを変えたときは、そのバックエンドだけで実行する
- `src/internal/base/messages/**` だけの変更をjitの1構成に絞るのは、診断の文言がバックエンドに依存しないためである
- OSを「両OS」にした部位は、ランタイム、リンク、FFI、スレッド、サニタイザなど、macOSとLinuxの差が出やすいものである

### 方式2: 生成物の差分

- 基準（マージ先）と変更後のコンパイラで全テストをコンパイルし、出力が変わったテストだけを実行する
  - 出力が同じテストは、同じランタイムとテストランナーで実行する限り、結果も同じになる
  - 追加と変更をしたテスト（`.cm`、`.expect`、`.error` など）は常に実行する
  - 生成物に現れない部位（CとC++のランタイム、リンク、オブジェクトの出力、テストランナー、ビルドの定義）の変更は、方式1の規則で補う
- 比べる出力
  - フロントエンド、MIR、`libs/std` の変更では、MIRと診断（コンパイルエラーになるテストの出力）を比べる
  - MIRは最適化のレベル（`-O0`/`-O3`）とターゲットごとに出す（`mir/lowering` と単相化がターゲットを参照するため）
  - バックエンドの変更では、そのバックエンドの生成物を比べる（LLVM IRはターゲットと最適化のレベルごと、JS、SV）
- 計測（ローカルのApple Silicon、ほかのビルドと並行して実行）
  - 決定性: 26本を2回ずつコンパイルしたところ、MIR、nativeとwasmのLLVM IR（`--lir-opt -O3`）、JSのいずれも全件一致した（出力ファイル名を同じにした場合）
  - 所要時間: MIRの出力は1本あたり約0.2秒で、`tests/common` の期待値を持つ919本を2つのコンパイラで比べると、3並列で約110秒だった
  - 効果: PR #320（issue #197の修正）で試した
    - このPRは `src/internal/mir/lowering/` の8ファイル（単相化を含む）と `libs/std/collections/vector.cm` を変えており、方式1では全テストになる
    - 基準と比べたところ、既存の919本のうちMIRが変わったのは次の3本だけだった
      - `tests/common/functions/falloff/generic.cm` — PRが変更したテスト
      - `tests/common/collections/vector_test.cm` — `Vector` の `pop` の変更の影響
      - `tests/common/collections/vector_method_chain_test.cm` — 同上
    - この3本に、PRが追加した2本（`tests/common/collections/vector/pop_empty.cm`、`tests/common/generics/general/uninit_local.cm`）を加えた5本を全バックエンドで実行すれば足りる見込みである
    - この計測は既定の最適化レベルとnativeのMIRだけで比べたもので、運用では最適化のレベルとターゲットごとに比べる
- 必要な前提と対応
  - 出力の正規化
    - 診断の位置情報に絶対パスが入るため、チェックアウトの場所を置き換えてから比べる
    - 計測でも、正規化する前は156本が差分になり、正規化すると3本になった
  - 比較専用の出力モード
    - 現状の `--mir-opt` は人が読むための表示で、バックエンドが使う情報（構造体のレイアウト、vtable、属性など）をすべて含む保証が無い
    - 比較のための正準な出力（例: `cm compile --emit=mir-canonical`）を用意し、バックエンドへの入力を漏れなく含めるのが望ましい
    - LLVM IRを出すときにリンクまで行わないモードも要る（現状の `--emit-llvm` は効かない）
  - 基準のコンパイラ
    - CIではマージ先のコミットもビルドするか、マージ先のCIの成果物を再利用する
    - 同じジョブでビルドする場合、ccacheが効くため追加は数分で済む見込みである
  - 安全側の扱い
    - 比較に失敗したテストと、基準に存在しないテストは実行対象にする
- 長所
  - コンパイラの部位とテストの対応表を保守しなくてよい
  - フロントエンドやMIRの変更でも、影響を受けたテストだけを選べる
  - `libs/std` の変更も、importを辿らずに影響を受けたテストだけを選べる
- 短所
  - 基準のコンパイラのビルドと、全テストのコンパイル（最適化のレベルとターゲットの組ごと）が要る
  - 全テストのコンパイルにかかる時間は、ubuntuで統合テストを数構成実行する時間と同じ程度になる見込みで、統合テストの10ジョブを1〜2ジョブに減らせる場合に得になる
  - 計画のジョブが終わるまで後続のテストを始められないため、起動から完了までの時間は数分延びる
  - 正準な出力が、バックエンドへの入力を漏れなく含み続けるよう保守する必要がある

### 方式3: カバレッジ（参考）

- テストごとにコンパイラのどのソースを通ったかを記録しておき、変更したソースを通るテストを選ぶ
- 構文解析や型検査の主要なファイルはほぼ全テストが通るため、フロントエンドの変更では全テストに近くなる
- 対応表を定期的に作り直す必要があり、古い対応表では見逃しが起きる
- 方式2で同じ目的を達成できるため、採用は見送るのが妥当である

### 方式の比較

| 観点 | 方式1（パス） | 方式2（生成物の差分） | 方式3（カバレッジ） |
|---|---|---|---|
| 導入の手間 | 小 | 中 | 大 |
| フロントエンドやMIRの変更 | 全テスト | 出力が変わったテストだけ | 全テストに近い |
| バックエンドの変更 | そのバックエンドの全テスト | そのバックエンドで出力が変わったテストだけ | 変更したソースを通るテスト |
| テストだけの変更 | 変更したテスト | 変更したテスト | 変更したテスト |
| ランタイムの変更 | 規則で選ぶ | 方式1の規則で補う | Cのランタイムは計測の対象外 |
| CIの追加の時間 | ほぼ無い | 基準のビルドと全テストのコンパイル | 対応表の読み込み |
| 保守するもの | 対応表 | 正準な出力の網羅性 | 対応表の再生成 |
| 見逃しの要因 | 規則の漏れ | 出力に現れない入力 | 対応表の古さ |

### 推奨

- feature向けのPRには、まずOSの軸（次節）と方式1を入れる
  - 詰まりの主な原因であるmacOSのジョブ時間が約7割減る
  - テストだけの変更や、jsやsvのようなバックエンドだけの変更では、実行するテストが大きく絞られる
- 方式2は、その後もubuntuのジョブ時間が問題になる場合に入れる
  - フロントエンドとMIRの変更（全PRの約3分の2）を局所化できるのは方式2だけである
  - 一方で、ubuntuではバックエンド1つの統合テストが1〜2分で終わるため、全テストを実行してもジョブ時間の増え方は小さく、比較にかかる時間と実装の手間に見合うかを見極める必要がある
- 方式3は採用しない

## OSの軸

- 選択の方式とは独立に、feature向けのPRはubuntuだけで実行し、OSの差が出やすい部位を変えたときだけmacOSでも実行する
- OSの差が出やすい部位
  - `src/internal/codegen/llvm/native/`（ランタイム、リンク、ターゲットの設定）
  - `src/internal/codegen/common/runtime/`
  - `libs/native/`
  - `tests/llvm/` と `tests/sanitize/`
  - ビルドの定義、CIの設定とスクリプト
- macOSでも実行するときは、選ばれたテストのうちOSの差が出やすいもの（jit、llvm、ツール群）に絞る余地もある
- リリースPRでは、従来どおり両OSで全テストを実行する

## 効果の見積もり

- 99件のPRに、方式1の規則とOSの軸を当てはめて、ジョブ数とジョブの実行時間を見積もった
  - gtestは2ジョブ（#920 の後の `cpp-test` と同じ数）とし、ベンチマークはfeature向けのPRでは実行しないものとした
  - ツール群のテストは、どれか1つでも選ばれたら1ジョブと数えた
  - ジョブの実行時間は、リリースPR #83の実行で測った値（gtestの2ジョブは推定）を使った

| 構成 | 1PRあたりのジョブ数 | うちmacOS | 1PRあたりのジョブ時間 | うちmacOS |
|---|---|---|---|---|
| 全PRで全マトリクス（2026-12-13に試した構成） | 43.6 | 19.8 | 60.5分 | 41.1分 |
| OSの軸だけ | 21.1 | 4.3 | 31.2分 | 12.2分 |
| OSの軸と方式1 | 19.8 | 4.1 | 29.9分 | 11.8分 |
| OSの軸と方式1、ビルドの定義の分割 | 18.7 | 3.0 | 26.7分 | 8.6分 |

- 99件をすべて流したときのmacOSのジョブ時間の合計は、全マトリクスの約4,070分に対し、OSの軸と方式1とビルドの定義の分割で約850分になる
  - macOSは5並列までなので、待ち行列を消化する時間は約13.6時間から約2.8時間に縮む
- 方式1で全テストを避けられるPRは32件で、残る67件はフロントエンドかMIRの変更、またはビルドやCIの定義の変更のため全テストになる
  - そのため方式1だけではジョブ数はあまり減らず、効果の大半はOSの軸による
- ビルドの定義の分割（後述）で、macOSでも全テストを実行するPRは31件から23件に減る
- 方式2を加えると、全テストになる67件のうちフロントエンドとMIRの変更も、PR #320と同じように出力が変わったテストだけに絞れる見込みである
  - 選ばれたテストが少ないときは、全バックエンドをまとめて実行する1ジョブにすれば、統合テストのジョブは10から1になる

## 構成の変更とフォルダ構成の案（影響範囲）

### 影響範囲のまとめ

| 対象 | 変更の内容 | 規模 | 既存への影響 |
|---|---|---|---|
| `.github/workflows/ci.yml` と `.github/workflows/platform.yml` | 計画のジョブ、動的なマトリクス、結果の集約 | 大（2つのファイルの大半） | リリースPRでは全テストのまま |
| `scripts/ci/select/` | 新設（対応表、計画、出力の比較、自己テスト） | 中 | 新規の追加だけ |
| `tests/unified_test_runner.sh`、`tests/runner/` | テストのファイルの一覧を受け取る入口 | 小（数十行） | 既存のオプションは変えない |
| `Makefile` | `make test-affected` | 小 | 新規の追加だけ |
| `CMakeLists.txt` | gtestの登録とソースの一覧を別のファイルへ分ける | 中（約360行と約300行の移動） | `CMakeLists.txt` を変えているopenのPRと衝突する |
| `src/cmd/cm/`、`src/internal/mir/` | 比較のための出力モード（方式2を入れる場合） | 中 | 既存の出力は変えない |
| `src/internal/codegen/llvm/native/` | 事前コンパイルの共通部を `aot/` へ移す（任意） | 中（11ファイル、約3,300行の移動） | 該当のファイルを変えているopenのPRと衝突する |
| `docs/` | 運用の説明、移したパスの追従 | 小 | — |

### CI（`.github/workflows/ci.yml` と `.github/workflows/platform.yml`）

- `pull_request` のマージ先の絞り込みを外し、全PRで起動する（実行する範囲は計画のジョブが決める）
- `changes` ジョブを計画のジョブ（`plan`）に置き換える
  - 出力するもの
    - 実行の範囲（全テストか選択か）
    - 実行するOSの一覧
    - テストのジョブの一覧（JSON。`platform.yml` の `tests` に渡す形で、gtest、統合テスト、ツール群のテストから選ぶ）
    - UEFIとベアメタル、ベンチマークの実行の可否
    - 選ばれたテストの一覧（成果物として後続のジョブへ渡す）
  - マージ先が `main` のPR、push、手動実行では全テストにする
  - PRにラベル `ci:full` があれば全テストにする（`pull_request` の `types` に `labeled` を加える）
- 計画のジョブの出力は、`ci.yml` から、ビルドとテストのジョブがある `platform.yml` へ、入力（`with`）として渡す
- `platform.yml` のジョブは `strategy.matrix` を `fromJSON(inputs.<名前>)` で受け取り、空のときは `if:` でジョブごと飛ばす（空のマトリクスはエラーになるため）
- 一覧に全てのテストが入っていることの確認（`scripts/ci/tests/check.sh`）は、全テストを実行するときだけ行う
- `benchmark` は `main` 向けのPRとpushだけで実行する
- 結果を集約するジョブ（`ci-result`）を置く
  - 全ジョブを `needs` にとり、`if: always()` で動かして、失敗したジョブか取り消されたジョブがあれば失敗にする（飛ばしたジョブは失敗に数えない）
  - feature向けのPRに必須チェックを課す場合は、このジョブ1つを指定すればよい
- 影響範囲
  - `ci.yml` と `platform.yml` の大半を書き換える
  - ほかのワークフロー（`release-gate.yml` など）は変更しない
  - リリースPRの必須チェック（関連issueの解決チェック）には影響しない

### 計画のスクリプト（新設）

- `scripts/ci/select/` を新設し、選択の規則と計画の作成をまとめる

```text
scripts/ci/select/
├── rules.toml
├── plan.py
├── compare.sh
└── cases.toml
```

- `scripts/ci/select/rules.toml` — 方式1の対応表で、規則の唯一の定義にする
- `scripts/ci/select/plan.py` — `git diff --name-only <基準>...<変更後>` と対応表から実行計画（JSON）を作り、`$GITHUB_OUTPUT` へ書き出す
- `scripts/ci/select/compare.sh` — 方式2の比較で、基準と変更後のコンパイラで出力を比べ、出力が変わったテストを列挙する
- `scripts/ci/select/cases.toml` — `plan.py` の自己テスト（変更ファイルの例と期待する計画の組）
- 対応表はTOMLにする
  - Python 3.11以降の標準の `tomllib` で読めて、追加の依存が要らない
  - CIのubuntu-24.04のPython（3.12）でも、ローカルのPythonでも読める
- `Makefile` に `make test-affected BASE=origin/feature/v0.18.0` を追加し、PRを出す前に関係するテストだけを手元で実行できるようにする
- 影響範囲
  - 新規ファイルの追加だけで、既存のスクリプトは変更しない

### テストランナー（`tests/unified_test_runner.sh`、`tests/runner/`）

- テストのファイルの一覧を受け取る入口を追加する（例: `-f <一覧ファイル>`）
  - 一覧の各ファイルも、バックエンドのプラットフォームディレクトリ（`get_platform_dirs`）と `//! platform:` の判定を通してから実行する
- `tests/jit/` と `tests/wasm/` の扱いを決める（作るか、`get_platform_dirs` から外す）
- 影響範囲
  - `tests/unified_test_runner.sh` のオプションの解析と、`tests/runner/drivers.sh` の順次実行と並列実行の入口（数十行）を変える
  - 既存の `-c` と `-s` の挙動は変えない

### ビルドの定義の分割

- gtestの登録を、ラベルごとのファイルへ分ける
  - `tests/unit/CMakeLists.txt` と `tests/regression/CMakeLists.txt` を新設し、ルートの `CMakeLists.txt` から `add_subdirectory` で読み込む
  - gtestを足すPRは `tests/unit/` か `tests/regression/` の中だけを変えることになり、規則ではgtestだけを実行できる
- `cm` のソースの一覧を、層ごとのファイルへ分ける
  - 例: `src/internal/mir/sources.cmake` に `mir` のソースの一覧を置き、ルートの `CMakeLists.txt` から `include` で読み込む
  - ソースのファイルを足すPRは、その層のディレクトリの中だけを変えることになり、その層の規則がそのまま使える
  - `file(GLOB)` でソースを集める方法は、ファイルの追加をビルドが検知できずCMakeの公式ドキュメントも推奨していないため、使わない
- 効果
  - 99件のPRのうち、macOSでも全テストを実行するPRが31件から23件に減る
  - 1PRあたりのmacOSのジョブ時間は11.8分から8.6分になる
- 影響範囲
  - ルートの `CMakeLists.txt` から、gtestの登録（約360行）とソースの一覧（約300行）を移す
  - ソースの一覧の変数（`CM_AST_SOURCES` など）はgtestのビルドでも使うため、ルートでの読み込みの順序を保つ
  - `CMakeLists.txt` を変えているopenのPRとは衝突するため、PRが少ない時期に行うのが望ましい

### コンパイラの出力モード（方式2を入れる場合）

- 比較のための正準な出力を追加する（例: `cm compile --emit=mir-canonical`、`cm compile --emit=llvm-ir`）
  - 絶対パスを含めない
  - バックエンドへの入力を漏れなく含める
  - リンクとファイルの書き出しをせず、標準出力へ出す
- 効いていない `--emit-llvm` もあわせて直す
- 影響範囲
  - `src/cmd/cm/options.cpp`、`src/cmd/cm/build.cpp`、`src/cmd/cm/backend/llvm.cpp` を変える
  - MIRの表示（`src/internal/mir/` の表示部）に正準な出力を加える

### ソースのフォルダ構成（任意）

- 方式1の規則は現状のフォルダのままでも書けるが、`native/` の名前と実態が食い違っているため、規則が直感に反する
- 案: LLVMの事前コンパイルの共通部を `native/` から `aot/` へ分け、リンクをターゲットごとのファイルに分ける

```text
src/internal/codegen/llvm/
├── core/
├── jit/
├── aot/
│   ├── codegen.hpp
│   ├── driver.cpp
│   ├── optimize.cpp
│   ├── emit.cpp
│   ├── target.cpp
│   ├── target.hpp
│   ├── link.cpp
│   ├── link/
│   │   ├── native.cpp
│   │   ├── wasm.cpp
│   │   ├── uefi.cpp
│   │   └── baremetal.cpp
│   └── guard/
│       ├── loop.cpp
│       ├── loop.hpp
│       ├── pass.hpp
│       └── timeout.hpp
├── native/
│   └── runtime/
├── wasm/
│   ├── generator.cpp
│   ├── generator.hpp
│   └── runtime/
├── optimizations/
└── monitoring/
```

- 各ディレクトリの役割
  - `core/` — MIRからLLVM IRへの変換（jit、native、wasm、UEFI、ベアメタルで共通）
  - `jit/` — JITの実行（jitだけ）
  - `aot/` — 事前コンパイルの共通部（現在の `native/codegen.hpp`、`native/codegen/`、`native/target.*`）
  - `aot/link.cpp` — リンクの共通部とターゲットへの振り分け
  - `aot/link/` — リンクのターゲットごとの処理（現在の `native/codegen/link.cpp` の分岐）
  - `aot/guard/` — コード生成の安全装置（現在の `native/loop_detector.*`、`native/pass_debugger.hpp`、`native/safe_codegen.hpp`）
  - `native/runtime/` と `wasm/runtime/` — 各ターゲットのランタイム（C）
- 名前に `_` を含むファイルは、移すときにリポジトリの命名規約に合わせてディレクトリへ分ける（例: `loop_detector.*` を `guard/loop.*` にする）
- 移した後の規則
  - `aot/**` — native、wasm、UEFI、ベアメタル
  - `aot/link/wasm.cpp` — wasmだけ（ほかのターゲットのファイルも同様）
  - `jit/**` — jitだけ
  - `core/**` — LLVMの全ターゲット
- 影響範囲
  - 移すファイルは11本（約3,300行）で、`link.cpp` の分割を除けば、中身の変更は `#include` のパスだけである
  - `native/` の外から参照しているのは `src/cmd/cm/backend/llvm.cpp` の1箇所だけである
  - `CMakeLists.txt` のソースの一覧（6行）を変える
  - `docs/architecture/` のうち、事前コンパイルの共通部のパスに触れる12文書と、`docs/PROJECT_STRUCTURE.md` のディレクトリの説明を直す
  - `scripts/check_layer_deps.py` は `codegen` を1層として扱うため変更しない
  - `native/codegen/` を変えているopenのPRとは衝突するため、PRが少ない時期に行うのが望ましい
- `codegen/llvm/core` の中のターゲットの分岐（6ファイル）は分割せず、`core` の変更はLLVMの全ターゲットで確かめる規則のままにする（効果に比べて変更が大きいため）
- バックエンドの間の依存の向き（`js` と `sv` が `llvm` を参照しない、`jit` が `aot` を参照しないなど）を `scripts/check_layer_deps.py` の検査に加えると、規則の前提が崩れたときにlintで気づける
- 参照されていない `codegen/common/type_converter.*` と `codegen/common/format/` は、規則の対象を減らすため、削除するか使う部位を確かめるのが望ましい

### テストのフォルダ構成

- `tests/common/` は言語機能による分類のまま変えない
  - 方式2を使えば、コンパイラの部位とテストの対応表は要らない
  - 方式1だけで運用する場合でも、`tests/common/` を部位ごとに並べ替えると920本の移動になり、言語機能から探しやすい現状の利点を失う
- バックエンド固有のテストは、プラットフォームディレクトリ（`tests/llvm/`、`tests/js/`、`tests/sv/` など）に置く現状の規約を続ける
- テストの名前の衝突（`tests/common/arrays/slice/oob_write.cm` と `tests/common/arrays/slice/oob/write.cm`）は、テストランナーの命名の修正（`0b6ea3ca`）で解消済みである

### ドキュメント

- `docs/CONTRIBUTING.md` — feature向けのPRでのCIの範囲と、`ci:full` ラベルの使い方
- `CLAUDE.md` — テスト規約に、ローカルの `make test-affected` を加える
- ソースのフォルダを移した場合は、`docs/architecture/` と `docs/PROJECT_STRUCTURE.md` も直す

## 導入の順序

1. gtestの実行漏れを直す（#920 で完了）
   - ビルドした全てのgtestを実行し、一覧に無いgtestの実行漏れを無くした
2. OSの軸を入れて、feature向けのPRでCIを再開する
   - 計画のジョブは最小限にする（マージ先が `main` なら全テスト、それ以外はubuntuだけで全テストを実行し、OSの差が出やすい部位の変更なら両OS）
   - 1PRあたりのジョブ数は約半分に、macOSのジョブ時間は約7割減る
3. 方式1の対応表と、テストランナーのファイル指定の入口を入れる
   - テストだけの変更と、バックエンドだけの変更で、実行するテストが絞られる
4. ビルドの定義を分割する
   - ソースやgtestを足すだけのPRが、macOSでも全テストを実行する判定にならなくなる
5. 必要なら方式2を入れる
   - 比較のための正準な出力を追加し、フロントエンドとMIRの変更も、出力が変わったテストだけにする
6. 必要ならソースのフォルダ構成を整理する（`codegen/llvm/aot/` の分離）

## 検証の計画

- `scripts/ci/select/cases.toml` に変更ファイルの例と期待する計画の組を置き、計画のスクリプトを変えたときにCIで自己テストする
- 導入前に、`feature/v0.18.0` 向けの過去のPR（99件）の変更ファイルで計画を作り、マージ後に見つかったデグレーションについて、原因のPRでそれを検出するテストが選ばれていたかを確かめる
- 導入後は、リリースPRの全テストで見つかった失敗が選択実行で見逃されたものかを記録し、対応表を直す

## 見逃しへの備え

- 判定できないパスは全テストにする
- 計画のスクリプト自体（`scripts/**`）の変更も全テストにする
- リリースPR（`main` 向け）では、常に両OSで全テストを実行する
- PRのラベル `ci:full` で全テストを強制できるようにする
- 選択実行では見つからない種類の不具合もあるため、リリースPRの全テストで見つける
  - 例えば、PRが足したテストと既存のテストの結果ファイルの名前が衝突した件（`0b6ea3ca` で修正）は、両方を同時に実行したときにしか現れなかった
- 選択実行で見逃したデグレーションがリリースPRで見つかったときは、対応表（`rules.toml`）か正準な出力の漏れとして直す

## 未決事項

- 方式2の基準のコンパイラを、CIでどう用意するか（同じジョブでマージ先もビルドするか、マージ先の成果物を再利用するか）
- feature向けのPRに必須チェックを課すか（課す場合は `ci-result` を指定する）
- 開発中の `feature/vX.Y.Z` で、定期的に全テストを実行するか（リリースPRが無い期間の備えとして）
- 参照されていない `codegen/common/type_converter.*` と `codegen/common/format/` を削除するか
