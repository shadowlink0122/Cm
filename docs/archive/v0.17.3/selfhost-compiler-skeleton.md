# セルフホストコンパイラ骨格（selfhost/src・MIR/LIR/Codegenレイヤー分離）

## 目的

Cmだけで書いたCmコンパイラの土台を `selfhost/src` に作る。
セルフホスト素振り（examples/07_selfhost_drill）とセルフホストパーサ（examples/08_selfhost_parser）の実証を、実行まで通るコンパイラパイプラインへ発展させる。
将来SVバックエンドを追加できるよう、最初からMIR・LIR・Codegenのレイヤーを分離する。

## スコープ（第1段）

C++コンパイラの全機能の移植ではなく、既存テスト（tests/common/basic）の一部をそのまま通せる実行可能なサブセットコンパイラを作る。

対応する言語サブセット:

- 関数定義（int/long/bool/void戻り値・数値パラメータ）、`return`
- 変数宣言（`[const] <数値型|bool> name [= expr];`）と代入（`=` と複合代入 `+= -= *= /= %=`、`++`/`--` 文）
- 制御構文: `if/else`・`while`・`for(init; cond; step)`・`break`/`continue`・ブロックスコープ
- 式: 整数リテラル（10進・`_`区切り・0x/0b）・bool・文字列リテラル、単項 `-`/`!`、二項 `+ - * / % == != < <= > >= && || & | ^ << >>`（&&/||は短絡）、関数呼び出し
- `println(数値式|bool式|文字列リテラル)` と文字列補間 `"{expr}"`（補間内は同じ字句・構文解析器を再帰適用）
- `module`宣言・`import`文は受理して無視する（対象テストが自己完結なため）

実行時の値は全てlong（boolは0/1で型タグにより `true`/`false` 表示）。構造体・スライス・ジェネリクス・グローバル変数・文字列変数は第1段では対象外で、未対応構文は位置付き診断で明示的に拒否する。

## レイヤー構成

```
selfhost/src/
  main.cm            CLI（読込→字句→構文→MIR→LIR→実行。--emit=mir|lir でIRダンプ）
  diag/messages.cm   診断メッセージ（本体と同じ enum MsgId×Lang テンプレート表・msgf 1本）
  frontend/
    token.cm         トークン種別とトークン列（パラレルスライス）
    lexer.cm         字句解析（例08ベース+2文字演算子の融合）
    ast.cm           ASTアリーナ（インデックス参照のパラレルスライス。ポインタ木を作らない）
    parser.cm        構文解析（宣言・文・式の再帰下降+優先順位法、補間の再帰解析）
  mir/
    inst.cm          MIR定義: 仮想レジスタ・基本ブロック（ラベル）・分岐/呼び出し/印字命令
    lower.cm         AST→MIR lowering（スコープ解決・短絡評価・ループのラベル解決）
    printer.cm       --emit=mir 用テキストダンプ
  lir/
    inst.cm          LIR定義: ラベル解決済みの線形命令列（ジャンプ先は命令インデックス）
    lower.cm         MIR→LIR lowering（ブロック平坦化・ラベルのアドレス解決）
    printer.cm       --emit=lir 用テキストダンプ
  codegen/
    backend.cm       バックエンド選択の入口（現状は run のみ。SV等はここに追加する）
    run.cm           runバックエンド: LIR評価器（native/jitで動く実行系）
```

- **MIR**: ターゲット非依存の基本ブロック表現。ジャンプ先はブロックid（ラベル）で、構造情報を保つためSVバックエンドはこの層を入力にできる。
- **LIR**: ラベルをアドレス（命令インデックス）に解決した線形表現。逐次実行系・機械語系バックエンドの入力。
- **Codegen**: バックエンド名で分岐する入口。第1段はLIR評価器（run）のみで、SVバックエンド追加時はMIRを入力とする `codegen/sv/` を足す。

IR・ASTはすべてインデックス参照のパラレルスライス（スライスバック構造・dtorなし）で持ち、プログラム全体で1つの命令アリーナ+関数ごとの範囲として管理する（ポインタ木・ネスト構造体スライスの既知の罠を避ける）。

## テスト（既存 Cm/tests を使用）

- 対応済みテストの一覧を `selfhost/tests.list`（tests/からの相対パス）に置く。
- `scripts/ci/check_selfhost.sh` がselfhostコンパイラをnativeビルドし、一覧の各テストを実行して既存の `.expect` と突き合わせる（jitでも1件スポット実行）。
- `make test-selfhost` で同スクリプトを起動し、CIの examples 検証と同じジョブで実行する。
- 専用のテストコーパスは作らない（既存テストの.cm/.expectのみを使う）。

## 第2段以降（本書のスコープ外）

- SVバックエンド（codegen/sv・MIR入力）、文字列変数・スライス・構造体、型検査の充実、self適用（selfhostコンパイラ自身のソースを通す）
