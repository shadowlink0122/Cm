# セルフホストコンパイラ（selfhost/src）

Cmだけで書いたCmコンパイラの土台です。
セルフホスト素振り（examples/07_selfhost_drill）とセルフホストパーサ（examples/08_selfhost_parser）を、実行まで通るコンパイラパイプラインへ発展させたもので、将来のSVバックエンド追加を見据えてMIR・LIR・Codegenのレイヤーを最初から分離しています。

## 使い方

```bash
# コンパイルして実行（jit上で動かす場合）
cm run selfhost/src/main.cm -- tests/common/basic/misc/hello_world.cm

# nativeビルドして使う場合
cm compile selfhost/src/main.cm -o /tmp/selfhost_cm
/tmp/selfhost_cm tests/common/basic/misc/arithmetic.cm

# 中間表現のダンプ
/tmp/selfhost_cm tests/common/basic/misc/arithmetic.cm --emit=mir
/tmp/selfhost_cm tests/common/basic/misc/arithmetic.cm --emit=lir
```

## レイヤー構成

```
src/
  main.cm            CLI（読込→字句→構文→MIR→LIR→実行。--emit=mir|lir でIRダンプ）
  diag/
    messages.cm      診断メッセージ（本体と同じ enum MsgId×Lang 対訳表・msgf 1本）
    iface.cm         Diagnosticインターフェース（各ステージの失敗診断の共通契約）
  frontend/          字句解析・ASTアリーナ（タグ付きユニオン）
    parser/          構文解析（state=状態と基本操作 / expr=式 / stmt=文 / decl=宣言）
  mir/
    inst.cm          MIR定義（基本ブロック・仮想レジスタ）
    lower/           AST→MIR lowering（builder=状態 / expr=式 / stmt=文 / program=全体）
    printer.cm       --emit=mir 用ダンプ
  lir/               ラベルをアドレス解決した線形表現と MIR→LIR lowering
  sema/              型検査・ジェネリクス・所有権・lint・呼び出し解決・コンパイル時評価の契約骨格（定義のみ）
  frontend/walk.cm   AST走査契約（AstVisitor。定義のみ）
  frontend/modules.cm モジュール解決契約（ModuleResolver/ModuleGraph。定義のみ）
  frontend/preproc.cm プリプロセッサ・マクロ契約（ConditionalEval/PreprocState/MacroDef。定義のみ）
  frontend/attributes.cm 属性契約（AttributeSink/AttributeNode/TestEntry。定義のみ）
  frontend/patterns.cm  matchパターン表現（束縛・is判別。定義のみ）
  frontend/desugar.cm   構文糖の脱糖契約（defer/with/must/?演算子。定義のみ）
  frontend/lowlevel.cm  低水準構文（__asm__/ビットスライス/リダクション。定義のみ）
  mir/opt/           MIR最適化（共通契約MirPass+種類ごとのinterface: constfold/copyprop/deadcode/sccp/programdce/inlining。定義のみ）
  mir/verify.cm      IR検証契約（IrVerifier。定義のみ）
  graph/             有向グラフ契約（トポロジカルソート・強連結成分・到達可能性。import解決と未使用除去が共有。定義のみ）
  driver/            CLIオプション契約（OptionParser/CompilerOptions。定義のみ）
  diag/sink.cm       診断収集・キャレット表示契約（DiagnosticSink/SourceView。定義のみ）
  runtime/           実行時サービス契約（HostRuntime/ForeignCall/MemoryService/ThreadService・組み込みAPI表。定義のみ）
  codegen/native.cm  nativeコード生成骨格（IrEmitter/NativeBackend。定義のみ）
  codegen/           バックエンド入口（現状はrun=LIR評価器）
    iface.cm         Backendインターフェースの骨格（TODO: 動的ディスパッチへ移行）
    sv.cm            SVバックエンドの骨格（TODO: MIR入力の構造的生成を実装）
```

- ASTとIRはインデックス参照のパラレルスライス（スライスバック構造・dtorなし）で保持し、ポインタ木を作りません。
- 実行時の値は全てlongで、bool/stringはレジスタの型タグ（print時の表示・strtab参照）で区別します。
- グローバル変数は共有スロットに置き、mainの入口で宣言順に初期化します（M_GLOAD/M_GSTORE）。

## 対応サブセット

- 関数定義・再帰呼び出し・`return`、トップレベルの`const`/変数宣言（グローバルは共有スロット）
- 変数宣言と代入（`arr[i] = v`・`p.f = v`を含む。複合代入・`++`/`--`文）、ブロックスコープ
- `if/else`・`while`・`for`・`for-in`・`switch/case/else`・`break`/`continue`
- **文字列**: 連結`+`/`+=`（数値は自動文字列化）・内容比較・`len()/byte_len()/byte_at()`・変数/引数/返却
- **スライス**: リテラル`[...]`・添字読み書き・`len()/push()/pop()`（ディスクリプタ複製=値渡し挙動）
- **構造体**: 宣言・リテラル・フィールド読み書き・ネスト（代入・引数・返却は深いコピー=値意味論）
- 整数リテラル（10進・`_`区切り・0x/0b）・bool・文字リテラル、`as`による符号付き幅キャスト
- 単項`- ! ~`、二項`+ - * / % == != < <= > >= && || & | ^ << >>`（&&/||は短絡）
- `println(値|文字列|補間文字列)`（補間内は任意の式。集約型の直接整形は本家と同じく診断で拒否）
- 添字範囲外・空popは実行時トラップ（診断メッセージ+終了コード1）

C++実装で誤コンパイルになる `case(const変数)` はif-else連鎖への展開により正しく動作します。
enum・match・メソッド・ジェネリクス・浮動小数・ポインタ等は未対応で、位置付き診断で明示的に拒否します（[全体計画](../docs/design/selfhost-roadmap.md)）。

## テスト（既存のCm/testsをそのまま使用）

対応済みテストの一覧が `selfhost/tests.list`（リポジトリルートからの相対パス）です。

```bash
make test-selfhost   # scripts/ci/check_selfhost.sh を実行
```

nativeビルドしたselfhostコンパイラで一覧の各テストを実行して既存の `.expect` と比較し、jitでのスポット実行と `--emit=mir/lir` の煙テストも行います（CIのexamples検証と同じジョブで実行されます）。
サブセットを広げたら、通るようになった既存テストを `tests.list` に追記します。
