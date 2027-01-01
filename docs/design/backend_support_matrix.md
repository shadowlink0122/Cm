# バックエンド対応マトリクス

作成日: 2026-07-11（v0.16.0）
本文書は、Cm言語の構文・機能がどのバックエンドでサポートされるかを宣言する単一情報源である。
文法（[cm_grammar.md](cm_grammar.md)）と正式仕様（[CANONICAL_SPEC.md](CANONICAL_SPEC.md)）は言語を単一に定義するが、バックエンドごとの適用可否は本文書が定義する。

## 記号

- ✅ 対応（共通テストまたは専用テストで検証済み）
- ⚠️ 制限つき（注記の条件でのみ動作）
- ❌ 明示エラー（コンパイル時にエラーコード付きで停止）
- ― 対象外（設計上サポートしない。エラーになるとは限らないため使用しないこと）

## 言語コア構文

| 構文 | JIT | Native | WASM | JS | SV | UEFI | baremetal |
|---|---|---|---|---|---|---|---|
| 制御フロー（if/while/for/match） | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 関数・オーバーロード | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| struct / impl / interface | ✅ | ✅ | ✅ | ✅ | ⚠️ 合成可能な範囲（メソッドは function automatic 化） | ✅ | ✅ |
| 自動実装 `with` / `#[derive]`（Eq/Ord/Copy/Clone/Hash/Debug/Display/Css） | ✅ | ✅ | ✅ | ✅ Cssはjs/web専用 | ⚠️ Eq/Ord等の演算子は式写像の範囲、Debug/Displayはstring制約（SV005）に従う | ⚠️ 未検証（string出力はテキストAPI経由） | ⚠️ 未検証（Debug/Displayは出力手段なし） |
| enum（タグのみ） | ✅ | ✅ | ✅ | ✅ | ✅ typedef enum化 | ✅ | ✅ |
| enum（ペイロード付き / tagged union） | ✅ | ✅ | ✅ | ✅ | ❌ 非合成型 | ✅ | ✅ |
| 等値比較 `==`/`!=`（structはEq実装必須＝未実装は型検査エラー・ペイロード付きenumはタグ+ペイロードの構造比較・インターフェース値の比較は型検査エラー／v0.18.0） | ✅ | ✅ | ✅ | ✅ | ⚠️ 値enumのタグ比較のみ（ペイロード付きenumは非合成型） | ✅ | ✅ |
| ネスト型宣言（struct/enum内のstruct/enum・`Outer::Inner`／v0.17.1） | ✅ | ✅ | ✅ | ✅ | ✅ `::`→`__` 写像名のtypedef（衝突はSV013） | ✅ | ✅ |
| C/C++スタイル単一宣言（匿名struct/enum＋宣言子 `struct {...} STR;`／v0.17.1） | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| ジェネリクス | ✅ | ✅ | ✅ | ✅ | ⚠️ `#[sv::parameter]` によるモジュールパラメータ写像 | ✅ | ✅ |
| クロージャ / ラムダ | ✅ | ✅ | ✅ | ✅ | ❌ 非合成 | ✅ | ✅ |
| 式が作る関数ポインタの直接の呼び出し（`fs[0](1)`、`getf()(1)`） | ❌ | ❌ | ❌ | ✅ | ❌ | ❌ | ❌ |
| async / await | ❌ | ❌ | ❌ | ✅ | ―（非同期の処理としては対象外。`async` は、順序回路を書く後方互換の書き方としてだけ使える（`tests/sv` が使う）。`await` は無視される） | ❌ | ❌ |
| マクロ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `#ifdef` 条件付きコンパイル / `-D` 定義 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `#[target(...)]` 宣言フィルタ | ✅ | ✅ | ✅ | ✅ | ―（platform: svで分離） | ✅ | ✅ |
| `#[test]` / `cm test` | ✅ JIT実行 | ✅ | ✅ | ✅ | ✅ TB生成+iverilog実行 | ― | ― |
| サニタイザ `--sanitize` | ⚠️ bounds/undefined | ✅ address/thread/bounds/undefined（memoryはLinuxのみ） | ⚠️ bounds/undefined | ⚠️ undefined | ❌ 非対応 | ― | ― |
| インラインアセンブリ `__asm__` | ✅ | ✅ | ⚠️ WASM命令のみ | ❌ 実行不可 | ― | ✅ | ✅ |

ネスト型宣言と単一宣言はパース直後のhoistパスでトップレベルの通常struct/enumへ平坦化されるため、バックエンド適用可否は既存のstruct/enum対応に帰着する（interpreter/llvm/js/svは共通テスト、wasmはコンパイル・実行を個別確認済み）。SVの型名は `::` を `__` へ写像した一意名で出力し、写像後の衝突は明示エラー（SV013）にする。

式が作る関数ポインタの直接の呼び出しは、jsとtsだけが対応している（ほかのバックエンドは未対応で、対応は #489 で扱う）。変数へ入れてから呼ぶ形（`auto f = fs[0]; f(1)`）は、「クロージャ / ラムダ」が ✅ の全てのバックエンドで使える。

## 型

| 型 | JIT | Native | WASM | JS | SV | UEFI | baremetal |
|---|---|---|---|---|---|---|---|
| 整数（tiny〜ulong） | ✅ | ✅ | ✅ | ⚠️ 53bit精度（BigInt迂回あり） | ✅ 幅写像 | ✅ | ✅ |
| bool / char | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| float / double | ✅ | ✅ | ✅ | ✅ | ❌ SV004 | ✅ | ✅ |
| string | ✅ | ✅ | ✅ | ✅ | ⚠️ const 3文字までは24bit定数、超過・非constは ❌ SV005 | ⚠️ 専用テキストAPI | ⚠️ 出力手段なし |
| ポインタ `T*` | ✅ | ✅ | ✅ | ⚠️ 基本・フィールド・二重ポインタ対応（`void*`・ptr⇔intキャストはエラー） | ❌ SV002 | ✅ | ✅ |
| 固定長配列 `T[N]` | ✅ | ✅ | ✅ | ✅ | ✅ RAM/ROM推論 | ✅ | ✅ |
| 動的配列 / スライス | ✅ | ✅ | ✅ | ⚠️ 一部skip | ❌ SV006 | ⚠️ 自前アロケータ必須 | ⚠️ 自前アロケータ必須 |
| `bit[N]` | ―（SV専用） | ― | ― | ― | ✅ | ― | ― |
| 整数のビットスライス（`x[7:4]`、`x[i +: 4]`、`x[i -: 4]`） | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## 標準ライブラリ

| モジュール | JIT | Native | WASM | JS | SV | UEFI | baremetal |
|---|---|---|---|---|---|---|---|
| std::io（println等） | ✅ | ✅ | ✅ | ✅ console写像 | ―（$displayはTB内のみ） | ❌ no_std検査 | ❌ no_std検査 |
| std::debug::assert | ✅ | ✅ | ✅ | ✅ throw | ✅ 即時アサーション | ✅ | ✅ |
| std::math / core / iter | ✅ | ✅ | ✅ | ✅ | ⚠️ 合成可能な範囲 | ✅ | ✅ |
| std::collections | ✅ | ✅ | ✅ | ❌ skip中 | ❌ 動的メモリ | ⚠️ | ⚠️ |
| std::mem（malloc等） | ✅ | ✅ | ✅ | ⚠️ GCエミュレーション | ― | ❌ no_std検査 | ❌ no_std検査 |
| native::thread / sync | ✅ | ✅ | ― | ❌ シングルスレッド | ― | ❌ | ❌ |
| native::net / http | ✅ | ✅ | ― | ❌（今後） | ― | ❌ | ❌ |
| native::gpu（Metal） | ✅ | ✅ macOSのみ | ― | ❌ | ― | ― | ― |
| ファイルI/O | ✅ | ✅ | ⚠️ WASI | ❌（今後） | ―（$readmemhのみ） | ❌ Boot Services経由 | ❌ |
| js::fetch / timer / console | ― | ― | ― | ✅ | ― | ― | ― |
| uefi::*（Boot Services） | ― | ― | ― | ― | ― | ✅ | ― |

## プラットフォーム固有機能

| 機能 | 対応バックエンド | 備考 |
|---|---|---|
| SV専用キーワード（posedge/negedge/wire/reg/always系/assign/initial/bit） | SVのみ | `//! platform: sv` で字句レベルから有効化。他プラットフォームでは通常の識別子 |
| `#[input]/#[output]/#[inout]` ポート、`#[sv::*]` 属性群 | SVのみ | pin/param/parameter/sync/tri/bram/lutram/memfile 等 |
| don't-careビットマッチ `0b1?00` | SVで検証済み | if-elseチェーンに脱糖（意味論は全バックエンド共通の設計だが、テストはSVのみ） |
| exportされたIO構造体によるモジュール階層化 | SVのみ | |
| `module NAME;` トップモジュール名宣言 | SVのみ | 他バックエンドではnamespace相当 |
| Boot Services（uefi::table等） | UEFIのみ | |
| `__NO_STD__`/`__BAREMETAL__`/`__UEFI__` 定義 | UEFI/baremetal | no_std検査（println/malloc/ファイルIO/スレッド等の禁止）と対 |
| スタートアップコード `_start` の合成 | baremetal-armのみ | `main` を定義し `_start` を定義しないプログラムに合成し、`.data` と `.bss` を初期化して `main` を引数なしで呼ぶ。このとき仮引数を持つ `main` は型検査のエラー（`_start` を定義すれば書ける）。設計は [baremetal-target-output.md](v0.18.0/baremetal-target-output.md) |
| リンカスクリプトの雛形の書き出し（`--emit-linker-script[=PATH]`） | baremetal-armのみ | `cm compile` でだけ使える。指定したときだけ新しいファイルとして書き出し、既存のファイルは上書きしない |
| レッドゾーンを使わない関数（`noredzone`） | baremetal-x86のみ | 割り込みと `__asm__` の `push` で局所変数が壊れないよう、全ての関数定義に付ける（UEFIはWin64 ABIでもともとレッドゾーンが無い） |

## SVバックエンドの非対応宣言（対象外）

以下はCmから表現しない設計上の非目標である（詳細は [tutorials/ja/compiler/sv/semantics.md](../tutorials/ja/compiler/sv/semantics.md)）。

`force/release`、`specify`ブロック、UDP、信号強度、`fork/join`、イベント、DPI-C、SV interface/modport（Cmのinterfaceとは別概念。階層+構造体で代替）、遅延 `#10`（TB生成内部でのみ使用）。

型検査を通過した非対応構文がコード生成に到達した場合は SV007 で明示エラーになる（設計09 G1）。

## テスト方針（どのスイートがどこで走るか）

| バックエンド | 実行スイート | 備考 |
|---|---|---|
| interpreter | common | |
| JIT | common + llvm + jit | |
| LLVM Native | common + llvm | |
| WASM | common + wasm | wasmtime実行（無い環境はnodeのWASIラッパーへフォールバック。両者とも欠落時はスイートが明示エラーで失敗） |
| JS | common + js | 理由付き個別skipのみ（void*/malloc系・53bit・ptr⇔intキャスト。2026-07-15にカテゴリ一括skipを棚卸し） |
| SV | sv のみ | **commonは実行しない（2026-07-11 方針決定）**。合成可能サブセットの検証は tests/sv と実機回路（CmCPU）で行う |
| UEFI | uefi のみ | **commonは実行しない（同上）**。コンパイル検証中心 |
| baremetal | baremetal のみ | **commonは実行しない（同上）**。no_std検査のエラーテスト含む |

CIでは、JIT、LLVM Native、WASM、JS、SVの統合テストを、Ubuntuでは `-O0` から `-O3` の4つ、macOSでは `-O0` と `-O3` の2つの最適化レベルで動かす（`scripts/ci/tests/list.txt`）。

## 既知の問題

| 問題 | 影響 | 状態 |
|---|---|---|
| exportリスト型モジュールの選択的import抽出（`import ./mod::{A, f}` のトップレベルエイリアス生成・export選択コピー時の非公開依存関数の同伴）が未対応 | common/advanced_modules/import_features をskip | namespace内の構造体型・非修飾呼び出しの解決は2026-07-15修正済み（回帰: namespace_struct_resolution）。残りはプリプロセッサのモジュール機能として次バージョン以降 |
| 推移的importでexport再宣言が重複して出力される（同一シンボルの宣言が複数回現れる） | コンパイラ側の重複許容・名前デデュープで実害は出ていない | export再宣言の複数行初期化子切り詰め（コメント・文字列リテラル内の `;` `{` `}` 誤検出）は修正済み（回帰: tests/sv/import/multiline_export_array・multiline_export_string） |
| SVターゲットで要素長が不揃いの文字列配列の文字インデックス（`ARR[i][j]`）が誤った文字を返す（格納幅と実要素長の不一致。要素長が全て同じ場合は正常） | 文字インデックスを使う文字列配列は要素長を揃える（実例: CmCPUのCTRL_ABBREVSは全要素3文字で正常動作） | 文字列配列の格納幅と要素長情報の管理を見直す必要がある。tests/sv/import/multiline_export_string はこの問題を避けてコンパイル検証のみとしている |
| std::fs（read_dir/read_bytes/write_bytes含む）・std::env（get/set/args/current_exe）・std::process はJS/WASM未対応（ネイティブランタイムのcm_file_*・cm_dir_*・cm_arg_*等に依存） | common/fs・common/file_io・common/env・common/process はjs/llvm-wasmのみskip（native/JITは有効）。std::path/std::bytes/strings::split は純Cmのため全バックエンド共通 | WASM対応はWASIのfd系API実装が必要。JSはNode fs委譲を別途検討 |
| 名前空間形式のstdインポート（`import std::io;` / `import std::io as io;`）で解決できるのは組み込みI/O関数（`io::print`/`io::println`/`io::eprint`/`io::eprintln`）だけで、`io::input` などの組み込みでない再export関数は `'io::input' is not a function` になる。別名なしの `import std::io;` は、入力系関数の取り込みが `void*` を持ち込むためJSではコンパイルできない | 組み込みでない関数は選択的import（`import std::io::input`）を使用する。JSでは別名付きの `import std::io as io;` を使用する。名前空間経由の `io::println` は `string` 1個だけを受け取る | 組み込みI/O関数の解決はv0.18.0で対応済み。残りはモジュールシステムの残ギャップ（import_featuresの名前空間課題と同系統） |
| JSの `void*` 非対応（明示エラー）・53bit精度・ポインタ⇔整数キャスト不可 | libc malloc/free系（collections/std::mem/allocator等）と64bit大値・ptr⇔intキャストのテストを理由付きで個別skip（2026-07-15にカテゴリ一括skipを棚卸しし、動作する26テスト［基本/フィールド/二重ポインタ・impl経由書き戻し等］を有効化） | ポインタはオブジェクト参照で基本対応。void*はJSで表現不能のため明示エラーを維持 |
| `arr[i]` の範囲外アクセスが実行時に未検査（固定長=定数添字はコンパイルエラー、変数添字は未定義値。スライス=読みは要素型のゼロ値を黙って返し、書きは無害なno-op）。構造体・ユニオン・ペイロード付きenum・固定長配列を要素とするスライスの読みも、v0.18.0以降は全バックエンドで要素型のゼロ値になる | 安全にハンドリングする場合は `arr.get(i)` → `Option<T>` を使用する（v0.16.0追加）。検出には `--sanitize=bounds` を使用する | Rust同様の範囲外パニック化は意味論変更のため別途検討。固定長配列を要素とするスライスの二重添字（`cells[i][j]`）はゼロ値への統一の対象外で、範囲外の結果がバックエンドで異なる |
| matchアームの式本体内にネストした式形式match（`Ok(v) => match (f(v)) {...}` 等）は関数呼び出しscrutineeを単一評価へ退避できない | アーム本体をブロック形式にして変数へ受けてからmatchする | scrutinee退避プリパスは条件評価される位置（アーム式本体・ガード・短絡右辺・三項分岐・while条件）からは持ち出せないため |
| UEFIターゲットはLLVM最適化パスをスキップする（MIR最適化のみ適用） | O1〜O3指定でもLLVMレベルの最適化は行われない | v0.14.1 Bug#13の回避策（O2のインライン展開+DCEがefi_mainの制御フローを破壊）。再有効化は制御フロー保護の設計が必要 |
| SVターゲットはDCE/CopyProp等の文除去系MIR最適化を実行しない（O1以上で定数畳み込み・恒等式簡約のみ適用） | 未使用の一時変数代入等は生成SVに残る（合成ツール側で除去される） | 文除去系パスはHWロジック（出力代入・always内の中間信号）を消すため。文数・CFG形状を保存する書き換えのみ許可 |
| MIRのインライン化パスが休眠状態（呼び出し先の旧形式Constant表現のみ認識し、現行のFunctionRefを認識しない） | MIRレベルのインライン展開は行われない（native/JIT/WASMはLLVM側のインライナが担うため最終コードへの影響は限定的。LLVMを通らないSV/JS/インタプリタはインライン展開なし） | 有効化実験でperform_inliningの潜在バグ（デストラクタ順序破壊・SIGSEGV）が露出したため休眠を維持。再設計とセットで有効化する（tests/regression/cases/mir_optimization/README.md参照） |

## 更新規則

- バックエンドの可否に影響する変更（新機能・明示エラー化・skip追加）を行うときは、本マトリクスを同じコミットで更新する
- skipファイルには必ず理由をコメントで記録する（理由なしの空skipは追加しない）
