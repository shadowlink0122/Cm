# セルフホストコンパイラ 全構文対応ロードマップ

selfhost/src のCm製コンパイラをnative/jit向けCm構文の全対応へ広げるための機能領域別の計画（living document）。
対応を広げたら、通るようになった既存テストを `selfhost/tests.list` へ追記して `make test-selfhost` で検証する（専用テストコーパスは作らない）。
実装はC++コンパイラの意味論（[CANONICAL_SPEC](CANONICAL_SPEC.html)）に合わせ、既知バグの記録（[archive/v0.17.2/](../archive/v0.17.2/)）を再発防止の設計材料として使う。

## 完了済み

### 骨格: パイプラインとレイヤー分離（v0.17.3）

関数・再帰・グローバル変数・if/while/for・break/continue・整数/bool/文字列リテラル・`as`幅キャスト・短絡評価・println補間。
frontend→MIR→LIR→codegen（run=LIR評価器）のレイヤー分離、`--emit=mir/lir`、既存テスト27件。

### データ型と制御構文: 文字列・スライス・構造体・switch・for-in（v0.17.3）

- **文字列の一級値化**: 連結（`+`・`+=`、数値・boolは自動で文字列化）・内容比較（`==`/`!=`）・`len()/byte_len()/byte_at()`・文字列変数/引数/返却。実体は文字列ヒープ（値はヒープ添字）
- **スライス**: リテラル `[...]`・添字の読み書き・`len()/push()/pop()`・for-inの対象。ディスクリプタ（start/len/cap）+共有データアリーナで実装し、代入・引数はディスクリプタ複製（データ共有）としてC++実装のスライス値渡しと同じ挙動にする
- **構造体**: 宣言・リテラル（型名付き/文脈推論）・フィールドの読み書き・ネスト構造体。代入・引数・返却はレイアウト表に従う深いコピー（RCOPY）で値意味論を保証する（dtorが無いため二重解放系のハザードは構造的に存在しない）
- **switch文**: if-else連鎖として展開し、case値は実行時比較。**C++実装で誤コンパイルになる `case(const変数)` もここでは正しく動く**（バグ記録の再発防止）。文字列switchも内容比較で対応
- **for-in**: `for (auto|型 x in スライス)` を添字ループへ脱糖
- **文字リテラル**: バイト値の整数として評価（`'a' as int` パターン）
- **一般化した代入先**: `arr[i] = v`・`p.field = v`・複合代入（`&= |= ^= <<= >>=` を含む）・`++/--`
- **実行時トラップ**: 添字範囲外・空pop を診断メッセージ付きで停止（終了コード1）
- 集約型のprintln/補間直接整形はC++実装と同じく診断で拒否する（G3と同等）

既存テスト50件（misc/const/global-var/control-flow/functions/strings/structs/types等）が通る。

### AST・演算子のタグ付きユニオン化（v0.17.3）

ASTノードを「全種別共通の幅広い行（未使用フィールド含む）」から、ペイロード付きenum（`enum Expr { Num(NumLit), Binary(BinaryEx), ... }` / `enum Stmt`）へ移行し、種別ごとに必要な情報だけを持つ表現にした。
演算子コードも `enum OpCode` として型付けされ、matchによる網羅的な分解でloweringを書く。
子ノード参照はアリーナ添字のままで、位置情報（行・桁）は全種別共通のためパラレルスライスに保持する。
この移行の検証で発見したペイロード付きenumのスライス格納バグ（要素ストライド不足）はC++側を修正済み（bugfix-union-slice-elem-size）。

### enum・impl/メソッド・match（v0.17.3）

- **enum（値なし/値付き）**: 宣言（自動インクリメント・`= 値`・負値）・`Enum::Member` 定数・型としての使用。実行時値はlong
- **impl/メソッド/コンストラクタ**: メソッドは「第0引数selfを持つ `Type::名前` の関数」へ正規化。selfはレコードハンドル渡しで参照挙動になり、C++実装のフィールドレシーバコピーバグ（`w.c.bump()`）を構造的に避ける。`Type v(args);` / `Type v;`（引数なしctorの暗黙呼び出し）に対応
- **match式**（`pattern => expr,`。整数・enum・文字列・`_`）と**match文**（ブロック腕・`_`はelse相当）。等価比較の連鎖として展開する
- トップレベルの `export` 修飾は読み飛ばし（単一ファイル処理では無意味なため）

既存テストは69件（match/enum/メソッド/構造体リテラル系を追加）。

## 健全性評価（2026-08-18時点）

強み: レイヤー分離（一方向依存の8モジュール構成）・タグ付きユニオンAST・既存テスト69件のCI検証・Diagnostic契約による診断統一・意図的差分の記録。
一方で健全性の主要な穴は以下で、各段の実装で塞ぐ:

- **型検査の不在**（最重要）: MIR loweringが型付けを兼ね、引数型不一致・条件式の非bool・戻り値型不一致などは検出されない。sema/iface.cmのCheckPass/TypeQuery契約で独立パス化する
- 複数エラー報告なし（最初のエラーで停止）・警告機構なし
- モジュール解決なし（importは読み飛ばし。frontend/modules.cmの契約とgraph/iface.cmのトポロジカル順・SCC循環検出で対応する）
- 対処済み: 評価器のゼロ除算を診断付きトラップ化、struct/enum/フィールド/メンバ/グローバルの重複定義を診断化、未対応構文のエラー系煙テストをCIへ追加（いずれも2026-08-18）

## 骨格ファイル（全体像のTODO）

未実装層は定義だけの骨格ファイルとしてソースツリーに置き、TODOコメントでC++実装の参照点と既知バグの注意を示す。実装の内部は持たず、interfaceによる契約を優先する。

- `selfhost/src/sema/iface.cm` — 検査パス契約（CheckPass・TypeQuery。MIR内蔵型付けの置き換え先）
- `selfhost/src/sema/types.cm` — 型検査層の表現（TypeKind/TypeInfo・enum表・メソッド表・interface定義・関数シグネチャ・derive・TypeChecker）
- `selfhost/src/sema/generics.cm` — ジェネリクス単相化契約（Monomorphizer・GenericDef/GenericInstance）
- `selfhost/src/sema/ownership.cm` — 所有権・dtor検査契約（OwnershipCheck・DtorInfo/MoveState）
- `selfhost/src/sema/lint.cm` — 警告・lint契約（LintRule・Finding・未使用変数/縮小変換の規則骨格）
- `selfhost/src/sema/calls.cm` — 呼び出し解決契約（CallResolver・OverloadSet/DefaultArg/OperatorDef）
- `selfhost/src/sema/consteval.cm` — コンパイル時評価契約（CompileTimeEval・sizeof系組み込み）
- `selfhost/src/frontend/walk.cm` — AST走査契約（AstVisitor。検査・lint・ダンプ系パスの共通基盤）
- `selfhost/src/frontend/modules.cm` — モジュール解決契約（ModuleResolver・ModuleGraph）
- `selfhost/src/frontend/preproc.cm` — プリプロセッサ・マクロ契約（ConditionalEval・PreprocState・MacroDef）
- `selfhost/src/frontend/attributes.cm` — 属性契約（AttributeSink・AttributeNode・TestEntry）
- `selfhost/src/frontend/patterns.cm` — matchパターン表現（PatternKind・束縛）
- `selfhost/src/frontend/desugar.cm` — 構文糖の脱糖契約（Desugarer・defer/with/?演算子）
- `selfhost/src/frontend/lowlevel.cm` — 低水準構文（AsmBlock・BitSlice・Reduction）
- `selfhost/src/graph/iface.cm` — 有向グラフ契約（Digraph・TopologicalSort・SccFinder・Reachability・CsrGraph。import解決と未使用除去が共有）
- `selfhost/src/mir/opt/iface.cm` — MIR最適化パスの共通契約（MirPass）
- `selfhost/src/mir/opt/{constfold,copyprop,deadcode,sccp,programdce,inlining}.cm` — 最適化の種類ごとの契約（ConstFolder・CopyPropagator・DeadCodeEliminator・BranchFolder・ProgramPruner・InlineDecider）
- `selfhost/src/mir/verify.cm` — IR検証契約（IrVerifier。最適化パス前後の整合検査）
- `selfhost/src/driver/options.cm` — CLIオプション契約（OptionParser・CompilerOptions）
- `selfhost/src/diag/sink.cm` — 診断収集・表示契約（DiagnosticSink・SourceView・キャレット表示）
- `selfhost/src/runtime/iface.cm` — 実行時サービス契約（HostRuntime・ForeignCall・MemoryService・ThreadService）
- `selfhost/src/runtime/builtins.cm` — 組み込みAPI表契約（BuiltinRegistry・BuiltinDef）
- `selfhost/src/codegen/iface.cm` — Backendインターフェース（バックエンド追加時の共通契約）
- `selfhost/src/codegen/native.cm` — nativeコード生成骨格（IrEmitter・NativeBackend。LLVM IRテキスト出力）
- `selfhost/src/codegen/sv.cm` — SVバックエンド（SvOptions/SvBackend・SV002/SV005/SV008制約の移植方針）

## 未対応（機能領域別）

| 領域 | 対象構文 | 実装方針・注意（C++実装の参照点） |
|---|---|---|
| enum | enum（値なし/値付き）・`Enum::Member`・enumのmatch | 値はlong+enum表。matchはswitchと同じ展開。ネスト型の`Outer::Inner`は最終セグメント規則（rfind分割。find分割はバグパターン: [[nested-type-declarations]]） |
| メソッド | impl/メソッド・コンストラクタ`self()`・`self`参照 | メソッドは第0引数selfの関数へ正規化（メソッド解決一元化の設計に倣う）。レシーバはレコードハンドル渡しで参照挙動（C++のフィールドレシーバコピーバグを作り込まない） |
| データ型 | match束縛・ペイロード付きenum（Option/Result） | タグ+ペイロードのレコード表現。パターンは分岐+束縛へ展開 |
| データ型 | 多次元配列・構造体スライス・スライスのスライス | ディスクリプタ表現の要素にハンドルを許す（要素型の再帰化） |
| ジェネリクス | 単相化（<T>・境界） | mono時の「既定int偽特殊化」バグ（bugfix-mono-generic-helper）を避けるため、総称本体はスキャン対象にせず呼び出し駆動で特殊化する |
| 数値 | 浮動小数（double/float） | 値表現をビットパターンで保持しfloat演算命令を追加 |
| 実行時 | ポインタ・`&`/`*`・use libc FFI | runバックエンドでは実アドレスでなくハンドル参照。FFIはnative実行時のみ |
| モジュール | import解決（複数ファイル） | 相対import・選択importの即時型検査の波及（bugfix-option-namespace-collision）に注意 |
| 所有権・抽象 | dtor/move/クロージャ/interface/derive | dtor導入時は暗黙コピー診断（dtor-copy-diagnostic）を最初から入れる |
| 構文糖 | defer・with（自動impl）・must・`?`演算子（Option/Result早期return） | 脱糖でAST/MIRの既存語彙へ落とす（frontend/desugar.cmの契約）。deferはbreak/continue/returnの全脱出経路で逆順実行 |
| 呼び出し解決 | overload（多重定義）・デフォルト引数・operator（演算子オーバーロード） | sema/calls.cmのCallResolver。デフォルト値式は呼び出し側文脈で評価。単独記号の演算子は型確定後に解決 |
| パターン | matchのペイロード束縛（Option::Some(v)）・is演算子の型判別腕 | frontend/patterns.cmのPattern表現。束縛は腕本体のスコープへ導入 |
| コンパイル時 | sizeof/__sizeof__/__alignof__/__typename__/__typeof__・const式畳み込み | sema/consteval.cmのCompileTimeEval。型サイズは実行系とレイアウト計算を共有する |
| 型システム | typedef（別名・リテラル型ユニオン）・ネスト型宣言（Outer::Inner）・匿名struct宣言子 | sema/types.cmのTypedefDef/NestedTypeDef。分割は最終セグメント規則（rfind）で行う |
| 組み込みAPI | string/スライスの全メソッド・高階関数（map/filter/reduce/sort）・print系 | runtime/builtins.cmのBuiltinRegistry。実装と表の二重管理はシグネチャ検査で防ぐ |
| 低水準 | インラインasm（__asm__）・ビットスライス（x[hi:lo]）・リダクション演算 | frontend/lowlevel.cm。native/jitでは整数演算へ展開、asmはnativeのみ |
| 並行 | thread・async/await | runtime/iface.cmのThreadService。評価器は未対応診断、native実行時のみ |
| バックエンド | SVバックエンド（codegen/sv・MIR入力）・nativeコード生成（codegen/native）・自己適用（selfhost自身のソースを通す） | MIRの構造情報（ラベル・分岐）から常時回路を生成 |

## 意図的な差分（記録）

- 実行時値は全てlongで、整数幅のラップは `as` キャスト時のみ再現する（演算途中のint幅ラップはlongで計算される。int_width_wrap系テストは対象外）
- 符号なし型はlongとして扱う（uint系の printf 表示差・2^63超は対象外）
- スライスのpushで容量拡張が起きた後の旧ディスクリプタはC++ランタイムの旧バッファ参照と同様に古いデータを見る
- 文字列の `len()` はバイト長（ASCIIでは本家と一致。コードポイント数の再現は未対応）
