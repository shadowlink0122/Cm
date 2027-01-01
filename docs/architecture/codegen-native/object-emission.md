# オブジェクトファイル出力

ネイティブバックエンドはLLVM TargetMachineの `addPassesToEmitFile` でアセンブラを経由せず直接オブジェクトファイル（.o）を出力する。TargetMachineの構成（triple・CPU・機能フラグ・PIC・CodeModel）はTargetManagerが一元管理し、コード生成そのものはfork隔離＋タイムアウト監視のSafeCodeGeneratorで実行することで、LLVM内部のクラッシュや無限ループからコンパイラ本体のプロセスを守る。

## 概要

ターゲット定義は `src/internal/codegen/llvm/core/context.hpp:14-91` の `BuildTarget` enum（Baremetal/BaremetalX86/Native/Wasm/BaremetalUEFI）と `TargetConfig` 構造体（triple・cpu・features・dataLayout・noStd/noMain・optLevel）にある。ネイティブ構成の決定は `src/internal/codegen/llvm/native/target.cpp:346` の `TargetConfig::getNative()`、TargetMachineの生成は同ファイルの `TargetManager::initialize()`（`target.cpp:33-153`）が担う。

出力経路は `LLVMCodeGen::emit()`（`src/internal/codegen/llvm/native/codegen.cpp:1005-1027`）がObjectFile/Assembly/LLVMIR/Bitcode/Executableへ分岐し、オブジェクト出力は `TargetManager::emitObjectFile`（`target.cpp:162-178`）→ `SafeCodeGenerator::emitObjectFileSafe`（`src/internal/codegen/llvm/native/safe_codegen.hpp:273-318`）と流れる。

## データ構造とアルゴリズム

### TargetMachine構成（target.cpp）

`getNative()` はホストtripleとホストCPU名から開始し、ビルド時マクロ `CM_DEFAULT_TARGET_ARCH` が指すアーキテクチャとホストが食い違う場合はtriple文字列を書き換えてクロス構成にする（arm64ビルド設定でx86_64ホストなら `x86_64`→`aarch64`、逆方向は `arm64`/`aarch64`→`x86_64`、いずれもcpuは `generic` に落とす。`target.cpp:350-377`）。

CPU機能フラグは有効機能の加算だけでなく無効機能の明示否定も渡す。

```cpp
// target.cpp:387-396 — clangの-march=nativeと同様に+/-両方を渡す
for (const auto& feature : features) {
    if (!featureStr.empty())
        featureStr += ",";
    featureStr += (feature.second ? "+" : "-") + feature.first().str();
}
```

CPU名（znver4等）はそのCPUの既定機能（AVX-512等）を含意するため、加算のみだとハイパーバイザが機能をマスクしたVMでも既定機能の命令が生成され、実行時SIGILLになる。この+/-両方式が実ホストの機能集合へ正確に一致させる。環境変数 `CM_TARGET_CPU`/`CM_TARGET_FEATURES` で上書きでき、`CM_DUMP_TARGET=1` で実際に使うtriple/cpu/featuresをstderrへ出力する（`target.cpp:399-414`）。

`TargetManager::initialize()` はLLVM fatal error handlerの設置、ネイティブ・WebAssembly・X86・ARM各ターゲットのレジストリ初期化を行い、最適化レベルをLLVMの `CodeGenOptLevel` へ写像した上でTargetMachineを生成する。

```cpp
// target.cpp:144-146 — PIC + smallコードモデルで生成
targetMachine =
    target->createTargetMachine(config.triple, config.cpu, config.features, options,
                                llvm::Reloc::PIC_, llvm::CodeModel::Small, optLevel);
```

`configureModule()`（`target.cpp:156-159`）がモジュールへtripleとTargetMachine由来のDataLayoutを設定し、MIR→LLVM変換側のサイズ計算（構造体値渡し判定等）と最終コード生成のレイアウトを一致させる。

### 直接オブジェクト出力

外部アセンブラを起動せず、legacy PassManagerに `addPassesToEmitFile` でコード生成パスを積んで実行する。モジュール並列コンパイル用の同期版 `emitObjectFileDirect` が最小形を示す。

```cpp
// target.cpp:195-200
llvm::legacy::PassManager pass;
if (targetMachine->addPassesToEmitFile(pass, dest, nullptr, fileType)) {
    throw std::runtime_error("TargetMachine cannot emit object file");
}
pass.run(module);
dest.flush();
```

`fileType` は `CodeGenFileType::ObjectFile`（アセンブリ出力時は `AssemblyFile`）で、LLVMバージョン差は `LLVM_VERSION_MAJOR` の条件コンパイルで吸収する（`target.cpp:183-187`）。

### fork隔離コード生成（safe_codegen.hpp）

通常経路の `emitObjectFileSafe` は、コード生成を子プロセスへ隔離する `generateToFileForked`（`safe_codegen.hpp:69-167`）をPOSIXで優先使用する。

- 子プロセス: `fork()` 後にPassManagerを構築・実行してファイルへ書き出し、`_exit` で即終了する（atexit等を実行しない）。出力先オープン失敗は4、emit不可は2、成功は0の終了コードプロトコル（`safe_codegen.hpp:89-106`）
- 親プロセス: `waitpid(WNOHANG)` をポーリングし、デッドライン超過で `SIGKILL`→ゾンビ回収してタイムアウトエラーにする（`safe_codegen.hpp:108-127`）。書きかけファイルのサイズも監視し、100MB（`MAX_OUTPUT_SIZE`）超過でも子をkillする（`safe_codegen.hpp:128-137`）
- 子がシグナルで死んだ場合は「Code generation subprocess crashed (signal N)」としてエラー化する（`safe_codegen.hpp:158-161`）。LLVMのSegfault/assert失敗がcmプロセス自体を巻き込まない

fork隔離が選ばれる理由はヘッダのコメントに明記されている: 従来のスレッド方式はタイムアウト時にdetachするしかなく、(1)破棄済みスタックへの書き込み（use-after-free）、(2)LLVMの内部ループがGB級メモリを保持したまま残留する、という2つの問題があった。子プロセスならSIGKILLで計算資源ごと確実に回収できる（`safe_codegen.hpp:62-68`）。前提条件として、コード生成が単一スレッドで走ること（他スレッド保有ロックを子が引き継ぐとデッドロックしうる）が不変条件である。

`fork` 自体が失敗した場合と非POSIX環境では、スレッド+メモリバッファ方式の `generateToMemory`（`safe_codegen.hpp:171-270`）へフォールバックする。この経路は共有状態を `shared_ptr` でヒープに置き値キャプチャでスレッドへ渡すため、タイムアウトdetach後もuse-after-freeにならない（`safe_codegen.hpp:189-194`・`249-257`）。

タイムアウトは既定30秒で、環境変数 `CM_CODEGEN_TIMEOUT` により上書きできる（`safe_codegen.hpp:50-59`）。大規模プロジェクトの正当な長時間生成と、テストでのタイムアウト経路検証の両方に対応する。

### 生成前バリデーションと複雑度チェック

`emitObjectFileSafe` はコード生成前に `PreCodeGenValidator::validate`（`src/internal/codegen/llvm/native/loop_detector.hpp:88-91`）で無限ループ・過剰複雑度を検査する。ただしUEFI/ベアメタルtriple（`windows`/`none` を含む）では意図的な無限ループ（halt/hang）が正常なためスキップする（`safe_codegen.hpp:276-284`）。`TargetManager::emitObjectFile` は併せて `checkComplexity`（関数1万・命令100万の警告閾値、`safe_codegen.hpp:373-400`）を通し、タイムアウト時のエラーメッセージには最適化レベルを下げるヒントを付与する（`target.cpp:167-177`）。

### ベアメタル向けの仕上げと付帯生成

MIRからLLVM IRへの変換を終えた直後に、`TargetManager::finalizeModule`（`target.cpp`）がターゲットの必要とする仕上げをモジュールへ行う。
呼び出し元は全体のコンパイルの `LLVMCodeGen::generateIR` と、モジュール分割のコンパイルの `LLVMCodeGen::compileModules`（どちらも `src/internal/codegen/llvm/native/codegen/driver.cpp`）である。
変換の後に行うのは、`main` の有無や利用者が定義した関数が揃ってから判断するためである（設計の詳細は [ベアメタル向け出力の仕様](../../design/v0.18.0/baremetal-target-output.md)）。

- レッドゾーンの無効化（baremetal-x86）
  - `TargetConfig::noRedZone` が有効なターゲットでは、`applyFunctionAttributes` が全ての関数定義へLLVMの関数属性 `noredzone` を付ける
  - カーネルは割り込みを実行中のスタックで受け、`__asm__` の `pushq` もスタックへ書くため、スタックポインタより下の128バイトに局所変数を置けない（GCCとClangの `-mno-red-zone` と同じ）
  - UEFI（Win64 ABI）とbaremetal-arm（32bitのARM）には、もともとレッドゾーンが無い
- スタートアップコード `_start` の合成（baremetal-arm）
  - `generateStartupCode` は、モジュールが `main` を定義し `_start` を定義していないときだけ `_start` を合成する
  - 処理は、MSPの設定、`.data` の `memcpy`、`.bss` の `memset`、`main` の引数なしの呼び出し、停止ループの順で、`_start` は戻らない（`noreturn`）
  - 合成した `_start` は弱いシンボルで、別のオブジェクトにある利用者の `_start` がリンク時に優先される
  - 利用者が同じモジュールで定義した `_start` はそのまま使い、`_start` の宣言だけがある場合は合成した定義へ置き換える
  - 利用者が定義した `memcpy` と `memset` があれば、`callRuntimeFunction` がその整数の引数の幅へ広げて呼ぶ
    - 呼べない形の定義は、期待する形を示すメッセージ `CodegenStartupRuntimeFunctionMismatch` の例外にする
    - 長さを32bitより狭い整数型で受ける定義も呼べない形として扱い、狭い型へは値が変わらない定数（`memset` の埋める値の0）だけを渡す（長さを切り詰めると、`.data` の写しや `.bss` のゼロ埋めが途中で黙って終わるため）
  - 仮引数を持つ `main` は、型検査（`TypeChecker::set_main_called_without_arguments` を `cm compile --target=baremetal-arm` で有効にする）が `main` の名前の位置でエラーにする
  - `generateStartupCode` も、`main` が仮引数を持つときは `_start` を合成せずに同じメッセージの例外を投げる（型検査を通さない呼び出し元で、引数の数が合わない呼び出しを作ってLLVMの検証エラーにしないための備え）
- リンカスクリプトの雛形（baremetal-arm）
  - `--emit-linker-script` を指定したときだけ、`emitObjectFile`（`src/internal/codegen/llvm/native/codegen/emit.cpp`）が書き出す
  - 書き出し先は `--emit-linker-script=PATH` のパスか、出力ファイルの隣の拡張子 `.ld` のパスで、CLIの `resolve_linker_script_template`（`src/cmd/cm/backend/llvm.cpp`）がコンパイルの前に決める
  - 同じ関数が組み合わせの誤り（`cm compile` 以外のコマンド、baremetal-arm以外のターゲット、出力ファイルと同じパス、無いディレクトリ、既存のディレクトリ）をコンパイルの前にエラーにする
  - `generateLinkerScript` は新しいファイルとしてだけ作り（`llvm::sys::fs::CD_CreateNew`）、既存のファイルやシンボリックリンクがあれば書き出さずに `LinkerScriptResult::AlreadyExists` を返す
  - 書き出せなければ例外にせず、`LinkerScriptResult::WriteFailed` と理由（`LLVMCodeGen::getLinkerScriptError`）を返す
  - コンパイルの後でしか分からない失敗は、CLIの `reject_linker_script_result` が出力ファイルを消してエラーにする（失敗したコマンドの出力ファイルを残さない）
    - 書き出せなかった場合（`WriteFailed`）
    - 書き出し先が、いま書いた出力ファイルそのものだった場合（大文字小文字を区別しないファイルシステムで、大文字小文字だけが違うパス。`AlreadyExists` のうち `std::filesystem::equivalent` が真のもの）
  - 雛形は合成した `_start` が参照するシンボル（`_estack`・`_sdata`・`_edata`・`_sidata`・`_sbss`・`_ebss`）を全て定義し、位置独立コードが読む `.got` をフラッシュへ置く

## 実装箇所

| ファイル | 役割 |
|---|---|
| `src/internal/codegen/llvm/core/context.hpp` | BuildTarget enumとTargetConfig（ターゲット別triple/cpu/features既定値） |
| `src/internal/codegen/llvm/core/context.cpp` | LLVMContext初期化（triple/DataLayout設定・std/no_stdランタイム宣言） |
| `src/internal/codegen/llvm/native/target.cpp` / `target.hpp` | TargetManager（ターゲット初期化・TargetMachine生成・emit入口・変換後のモジュールの仕上げ・リンカスクリプトの雛形）と `getNative()` |
| `src/internal/codegen/llvm/native/codegen/driver.cpp` | compile()の段階（初期化・IR生成と仕上げ・検証・最適化・出力）とモジュール分割のコンパイル |
| `src/internal/codegen/llvm/native/safe_codegen.hpp` | SafeCodeGenerator（fork隔離・タイムアウト・SIGKILL回収・スレッドフォールバック・複雑度チェック） |
| `src/internal/codegen/llvm/native/loop_detector.hpp` / `loop_detector.cpp` | PreCodeGenValidator（生成前の無限ループ/複雑度検査） |
| `src/internal/codegen/llvm/native/pass_debugger.hpp` | 最適化パスのデバッグ支援 |
| `src/internal/codegen/llvm/native/codegen/emit.cpp` | emit()分岐・emitObjectFile/emitAssembly/emitLLVMIR/emitBitcode/emitExecutable |

## 落とし穴とケア

- fork隔離はコード生成が単一スレッドで走ることを前提とする。並列モジュールコンパイルのワーカ内では隔離なしの `emitObjectFileDirect`（`target.cpp:182-201`）を使う設計になっており、fork経路を並列コンテキストへ持ち込んではならない。
- CPU機能は+/-両方を渡す不変条件を守ること（`target.cpp:387-396`）。加算のみに戻すと、機能マスクされたVM上で既定機能命令が生成されて実行時SIGILLになるバグのクラスが再発する。調査時は `CM_DUMP_TARGET=1` と `CM_TARGET_CPU`/`CM_TARGET_FEATURES` で切り分けられる。
- 子プロセスは必ず `_exit` で終了する（`safe_codegen.hpp:90-105`）。`exit` に変えると親から引き継いだatexitハンドラやLLVMのグローバルデストラクタが二重実行される。
- タイムアウト後の子プロセスは `SIGKILL`→`waitpid` の順で必ずゾンビ回収する（`safe_codegen.hpp:121-127`）。
- モジュールのDataLayoutはTargetMachineから設定する（`target.cpp:156-159`）。これを怠るとMIR→LLVM変換時のサイズ判定（構造体値渡し/sret閾値）と実レイアウトがずれ、ABI不一致を起こす。
- PreCodeGenValidatorのベアメタル/UEFIスキップ条件（triple文字列判定、`safe_codegen.hpp:278-281`）を変更する際は、意図的無限ループを持つカーネル/UEFIサンプルが誤検知されないことを確認する。
- ターゲットの仕上げ（`finalizeModule`）はMIRからの変換の後に呼ぶこと。変換の前に `_start` を作ると、`main` がまだ無いため呼び出しが抜け、利用者の `_start` の本体が合成した `_start` の後ろへ到達できないブロックとして連結される。
- MIRからの変換の中で関数を作る処理を足しても、`noredzone` は `finalizeModule` がモジュールの全ての関数定義へまとめて付けるため、個別に付ける必要は無い。変換の後（計装や最適化の前後）に関数定義を作る処理を足す場合は、`finalizeModule` より後になるため、その関数にも付けること。回帰テストは `tests/regression/baremetal/codegen_test.cpp`（ケースは `tests/regression/cases/baremetal/`）。
- 合成した `_start` が呼ぶ関数（`main`・`memcpy`・`memset`）の形を変える場合は、型検査の `main` の検査（`src/internal/types/checking/decl/function.cpp`）と、`callRuntimeFunction` のエラーで示す期待の形を合わせて直すこと。型検査で止めずにコード生成まで進むと、ソースの位置を示せないエラーになる。
- 回帰テスト: バックエンドスイート（`make test-llvm`）が生成オブジェクトの実行まで検証し、タイムアウト経路は `CM_CODEGEN_TIMEOUT` を小さく設定して検証できる（`safe_codegen.hpp:47-49`）。
- デバッグ情報オプション（`--debug`/`-d` 由来の `config.debugInfo`）はオプション配管とキャッシュキーへの反映のみで実体を持たない: ドライバが `opts.debug` を転写し（`src/cmd/cm/backend/llvm.cpp:86`）、`TargetConfig` への反映とキャッシュキーへの算入までは行われる（`src/internal/codegen/llvm/native/codegen.cpp:196, 215`）が、`LLVMContext` の `debugBuilder`（DIBuilder、`core/context.hpp:100`）は宣言のみで使用箇所がなく、DWARF等のデバッグ情報は生成されない。

## 関連資料

- [MIR→LLVM IR変換の構造](mir-to-llvm.md)
- [リンクとランタイム解決](linking-and-runtime.md)
- 差分ビルド・モジュール並列コード生成の設計: [../../archive/v0.17.0/optimizer-codegen/incremental-build-and-parallel-codegen.md](../../archive/v0.17.0/optimizer-codegen/incremental-build-and-parallel-codegen.md)
