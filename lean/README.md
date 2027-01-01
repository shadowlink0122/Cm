# Leanによるバックエンドの検証

`cm` が実際に出した出力が、Cmの意味論どおりに動くことを確かめる仕組みである。
設計は [Leanによるバックエンドの検証](../docs/design/v0.18.0/lean-backend-verification.md)、nativeの実装は [nativeバックエンドの検証の実装](../docs/design/v0.18.0/lean-native.md) にある。
対象はnativeバックエンドで、検証項目を1つずつ足していく形にしている。
検証項目の全て（実装していないものを含む）と結果は、`make verify-native` の報告に出る。

## 準備

Leanのバージョン管理ツールの [elan](https://github.com/leanprover/elan) と、`lean-toolchain` に固定した版のLeanを入れる。
リポジトリの直下で、CIと同じスクリプトを実行する。

```sh
scripts/ci/install_lean.sh
```

- elanが無ければ、固定したバージョンのリリースを `~/.elan` に入れるので、`~/.elan/bin` をPATHに足す
- 既にelanがあれば（`brew install elan-init` など）、Leanの版だけをそろえる

## 実行

リポジトリの直下で実行する。
`make test` には含めない。

```sh
make build
make verify-proofs
make verify-bnf
make verify-bnf-programs
make verify-bnf-output
make verify-native
```

- `make verify-proofs`: 検証項目の一覧（`CmVerify/Items/All.lean`）を作ってからLeanのソースをビルドし、Cmの意味論が仕様書の例を再現すること（`CmVerify/Proof/SpecExamples.lean`）と、検証の仕組みの規則を確かめる
  - 定理の命題が `Challenge/` に書いた命題と同じことも確かめる（Linuxでは、`lake comparator` と `lake check` でも確かめる。下の「証明の規則」）
- `make verify-bnf`: `docs/bnf/` の文法を検査し、Cmの字句の文法が、実装の予約語の表と一致すること、リポジトリの `.cm` を全て字句に分け、構文解析できること、バックエンドの対応表が、バックエンドの文法の `@reject` と食い違わないこと、nativeで動かすテストを、nativeの文法で全て構文解析できることを確かめる（検査は [docs/bnf/README.md](../docs/bnf/README.md) にある。BNFのモジュールだけをビルドするので、`make verify-proofs` を待たない）
- `make verify-bnf-programs`: ビルドをせずに、文法の選択肢ごとの最小のプログラムを作り、`./cm check` が構文エラーにしないことを確かめ、続けて、nativeの文法の `@reject` の選択肢だけを `./cm compile` が診断を出して拒否することを確かめる（先に `make verify-bnf` が要る。確認の内容は [docs/bnf/native/README.md](../docs/bnf/native/README.md) にある）
- `make verify-bnf-output`: ビルドをせずに、`tests/common` の `.cm` を `./cm` が最適化なしで出力したLLVM IRを、出力の文法で全て読めることと、文法の形が全て出力に現れることを確かめる（先に `make verify-bnf` が要る。CIでは、1番目の組のジョブが動かす。確認の内容は [docs/bnf/llvm/README.md](../docs/bnf/llvm/README.md) にある）
- `make verify-native`: nativeバックエンドを検証する
- `make verify-native-run`: ビルドをせずに、nativeバックエンドの検証だけを動かす（Leanのソースを変えた後は、`make verify-native` を使う。検証項目の一覧は、ここでも作る）
- `make verify`: BNFを検査し、検証できる全てのバックエンドを検証する

CIでは、他のテストと同じ条件（`main` 向けのPRなど）で、LinuxとmacOSの両方で検証する。
OSごとに1回だけビルドし、検証項目を4つの組に分けて、組ごとのジョブで `make verify-native-run` を動かす（1番目の組のジョブは、`make verify-bnf-programs` と `make verify-bnf-output` も動かす）。
件数にまとめた概要（`summary.md`）はジョブのサマリーに、組み合わせごとの報告（`report.md`）はアーティファクト（`lean-verify-native-<OS>-<組の番号>`）に出る。

`make verify-native` と `make verify-native-run` には次の変数を渡せる。

| 変数 | 既定 | 意味 |
|---|---|---|
| `LEVEL` | `quick` | 実行の照合の量（`quick` は境界の値だけ、`full` は疑似乱数の値も足す） |
| `SEED` | `1` | 疑似乱数の種 |
| `VERIFY_OPT` | `0,3` | 最適化レベル |
| `VERIFY_JOBS` | `4` | 同時に動かす数 |
| `VERIFY_FLAGS` | 空 | `cmverify native` へそのまま渡す指定（`--check-issues` など） |
| `ITEM` | 空 | 検証する項目の番号（`ITEM=CM-OP-01,CM-OP-02` の形。空なら実装した全ての項目） |
| `SHARD` | 空 | 検証する組（`SHARD=2/4` は、項目を重さが同じくらいの4つの組に分けた2番目。どの項目がどの組に入ったかは、ログの初めに出る） |
| `VERIFY_LIMIT` | 空 | 検証の全体の時間の上限（分。過ぎたら、残りを未実施にして報告を書き、失敗で終わる。空なら上限は無い） |

報告は `.tmp/verify/native/report.md` に書く。
件数にまとめた概要は `.tmp/verify/native/summary.md` に書く（ジョブのサマリーは1つのステップで1MiBまでなので、CIはこちらを出す）。
生成したCmのプログラム、LLVM IR、定理のファイルも `.tmp/verify/native/<検証項目>/` の下に残る。

動いている間は、進み具合を1行ずつ出す（行の先頭は、始めてからの `[分:秒]`）。

- 段階の始めと終わり、項目の終わり、新しい失敗、時間切れなどの上限に達したことは、起きたときに出る
- 30秒の間なにも出なければ、`動いている:` の行に、動いているコマンドと秒数が、長いものから並ぶ
- 止まったように見えるときは、その行の名前のプログラムを、`.tmp/verify/native/<検証項目>/` の下で探して動かす

`lake build` を直接動かすときは、先に `scripts/lean/registry.sh` で検証項目の一覧を作る（`make verify-proofs` は毎回作る）。

## 検証の方法

検証項目ごとに、次の方法のうち要るものを使う。

1. 全ての入力についての証明
   - 演算1つだけの関数を並べたCmのプログラムを `cm compile --lir-opt` でLLVM IRにする
   - IRの関数をLeanの定義に変換し、Cmの意味論と比べる定理を作り、`bv_decide` で全ての入力について証明する
   - 反例が出たら、その値で実行して確かめる
2. 実行の照合
   - 検査を並べたCmのプログラムを生成し、期待する出力をLeanのCmの意味論で計算する
   - 実行ファイルを作って動かし、標準出力と終了コードを比べる
   - 検査ごとに関数を1つ作り、`main` が目印の行（`#1`、`#2`、…、`#end`）を出しながら順に呼ぶので、出力を検査ごとに分けて比べられる
   - まとめたプログラムがコンパイルできないか、最後まで動かなければ、検査を半分に分けて動かし直し、原因の検査だけを失敗にする
     - 分けると全て一致するときは、そのプログラムを失敗にする（検査どうしで重なった宣言の名前などを見逃さないため）
   - 実行時エラーで止まる検査は終了コードを、コンパイラが拒否するはずの検査は診断の文字列を確かめる
   - UTF-8として読めない出力のバイトは、`\xHH` の形にして比べる
3. 道具を使う検査
   - `cm` や外部の道具を動かして、出力の形を調べる（nativeに固有の項目で使う）
4. わざと壊した出力の検出（`mutants/native/<検証項目>.json`）
   - `kind` が `ir` のものは、IRの一部を書き換え、証明が通らなくなることを確かめる
   - `kind` が `source` のものは、生成したCmのプログラムの一部を書き換えて、誤ってコンパイルされた出力の代わりにし、実行の照合が不一致になることを確かめる
   - 道具を使う検査は、項目の定義の `negative` で、壊した出力を検査に渡して検出できることを確かめる
   - 検出できないものが1件でもあれば失敗にする
   - 1件も無い検証項目も失敗にする

## ディレクトリ

| 場所 | 内容 | 書き方の規則 |
|---|---|---|
| `CmVerify/Spec/` | Cmの意味論 | AIは下書きだけ。人がレビューする |
| `CmVerify/Target/` | LLVM IRの読み込み、命令の意味論、Leanの定義への変換 | AIは下書きだけ。人がレビューする |
| `CmVerify/Item.lean` | 検証項目の枠組み（検査、証明の対象、項目の型） | AIが書いてよい |
| `CmVerify/Items/` | 検証項目ごとのモジュール（`Cm/` は共通の項目、`Nat/` はnativeに固有の項目） | AIが書いてよい |
| `CmVerify/Gen/` | 演算の表、値、Cmのプログラムの生成 | AIが書いてよい |
| `CmVerify/Proof/` | 定理の生成と確認、仕様書の例の証明 | AIが書いてよい |
| `CmVerify/Backend/` | コマンドの実行、nativeの実行と照合 | AIが書いてよい |
| `CmVerify/Report/` | 検証項目の一覧の読み込み、結果の集計と報告 | AIが書いてよい |
| `CmVerify/Witness.lean`、`CmVerify/Theorems.lean` | 前提の付いた定理の具体例を書く命令と、その検査 | AIが書いてよい |
| `CmVerify/Axioms.lean` | 全ての宣言が使う公理と、実装の差し替えの検査 | AIが書いてよい |
| `Challenge/` | 定理の命題（証明は書かない） | 定理と同じ命題を書く。既にある命題の変更は、人が確かめる |
| `Solution.lean`、`Solution/` | 命題の照合のために、証明した定理を宣言し直す仕組み | AIが書いてよい |
| `CmVerify/Bnf/`、`BnfMain.lean` | `docs/bnf/` の文法の読み込み、検査、字句への分け方、構文解析、最小のプログラムの確認、出力の文法での確認（`Output/`）、バックエンドの文法の `@reject` の確認（`Source/`）、対応表との照合（`Matrix.lean`）と、それを動かす `cmbnf` コマンド | AIが書いてよい |
| `known-failures/` | 既知の失敗 | issueと対応づける |
| `mutants/` | わざと壊した出力 | 全て検出できること |

## 検証項目の足し方

検証項目の番号と内容は、[検証の項目の一覧](../docs/design/v0.18.0/lean-verification-items.md) で決まっている（`cmverify` はこの文書の表を読む）。
1つの検証項目は、1つのPRで足す。
他の項目のPRとどの順番でマージしても衝突しないように、新しいファイルだけを足す。

1. 期待値を求める規則を `CmVerify/Spec/` の新しいモジュールに書く
   - `docs/design/CANONICAL_SPEC.md` の節の番号を注釈に書く
   - 仕様が結果を定めていない動作は、値を規定しないものとして扱い、推測で期待値を決めない
   - 既にあるモジュール（`Spec/Int.lean` など）の定義で足りるときは、新しいモジュールは要らない
2. 項目のモジュールを `CmVerify/Items/<グループ>/<項目>.lean` に置き、`def item : Item` を定義する
   - `CM-OP-07` は `Items/Cm/Op07.lean`、`NAT-ABI-03` は `Items/Nat/Abi03.lean` のように、番号から名前を決める
   - 補助のモジュールは `CmVerify/Items/<グループ>/<項目>/` の下に置く（一覧には、2階層目のファイルだけが入る）
   - `minCases` には、1つの最適化レベルで検証する組み合わせの数の下限を、数で書く
3. わざと壊した出力を `mutants/native/<検証項目>.json` に1件以上書く（道具を使う検査だけの項目は `negative` に書く）
4. `make verify-native ITEM=<検証項目>` で確かめる
   - 不一致が出たら、まず `Spec/` の定義と仕様書を照らし、定義の誤りでなければ `cm` の不具合として扱う
   - `cm` の不具合は、既にあるissueを探し、無ければ起票してから、`known-failures/native/<検証項目>.json` に登録する
5. 項目の文書を `docs/design/v0.18.0/lean-items/` に置く
   - 書くのは、対象、期待値の根拠、定義で決めた点、組み合わせ、対象にしないもの、既知の失敗だけで、80行ほどまでにする
   - 検査の作り方はモジュールの先頭のコメントに書き、わざと壊した出力や結果は書かない

既にある項目に検査を足すときも、新しいファイルを置く。

- 同じ番号の `Item` を別のモジュール（`Items/Cm/Op05CharLiteral.lean` など）で定義すると、1つの項目にまとめて検証する（件数の下限は足し合わせる）
- 既知の失敗と、わざと壊した出力のファイルは、`<検証項目>.<名前>.json` の形で幾つにも分けられる

枠組みや、他の項目が足したモジュールを変える必要があるときは、その変更だけのPRを先に作る。

## 証明の規則

`make verify-proofs` が `cmverify meta` で確かめる。

- 書いてはいけない: `sorry`、`admit`、`axiom`、`native_decide`、`decide +native`、`unsafe`、`implemented_by`、`extern`、`debug.skipKernelTC`、ファイルの初めの `prelude`
  - 単語を書かなくても公理に頼る証明は書けるので、全ての宣言が使う公理と、実装の差し替えも、ビルドした結果から調べる（問題があれば、`make verify-proofs` が失敗にする）
  - 単語は、Leanの字句の規則で分けて調べる（`.` や `!` の直後の単語も違反になるので、列挙の値の `.unsafe` は `DefinitionSafety.unsafe` と書く）
  - `doc.verso` と `docs_to_verso` も、書いてはいけない（docコメントの中のコードを、Leanが実行する。注釈の中は、検査が読まない。`verso` を含む名前は、どれも違反になる）
- 注釈と文字列の範囲を、文面から決められない書き方も、書いてはいけない（検査は、注釈と文字列の中身を除いて調べる）
  - 生の文面や、引数を挟んだ文字列の埋め込みを読む構文（`html%`、`trace[…]`、`throwErrorAt` など。一覧は `CmVerify/Meta.lean` の `forbiddenEverywhere`）
  - `dbg_trace`（項の中では直後の文字列の埋め込みを読み、作戦の中では普通の文字列を読むので、文面からは読み方を決められない）
  - `.` の直後の `s!`、`f!`、`println!`、`r` に続けて書いた文字列（`(x).s! "…"`、`.f! "…"`、`x |>.println! "…"`。Leanは、`.` の直後を、予約語ではなく名前として読む）
  - 数や `#` の直後の `'`（`1'a'`、`#'a'`）、数や `#check` などの直後に続けて書いた文字列（`1r"…"`、`#checks!"…"`）、`<--`、`//-`
  - 文書の注釈の中には、`/` と `-` を続けて書かない（入れ子の注釈が始まる）
  - 行の終わりは `\n` か `\r\n` にする（検査は、Leanと同じに `\r\n` を `\n` に直してから読む。コードの中に残る `\r` は、Leanが字句の誤りにするので、違反にする）
  - ファイルの初めに `#lang` の行を書かない（Leanが、読む前にその行を取り除くので、次の行の `prelude` と取り込みが、ファイルの初めに書いたものとして効く）
  - NUL（U+0000）は、注釈と文字列の中にも書かない（道具によって、行の読み方が変わる）
- `Spec/` と `Target/` では `partial` も書いてはいけない
- 命令や項の処理を足す書き方（`elab`、`macro`、`notation`、`syntax`、`initialize`、`run_cmd`、構文の引用など）と、項や作戦の中で処理を動かす書き方（`by_elab`、`run_tac`）は、検査の命令を定義するファイル（`CmVerify/Witness.lean`、`CmVerify/Axioms.lean`、`Solution/Restate.lean` と、その確認）にだけ書ける
  - `m!` と `throwError` も、同じファイルにだけ書ける（Leanのモジュールを取り込むと、文字列の埋め込みを読むようになる）
- 属性は、`simp`、`cm_spec`、`llvm_sem`、`cm_spec_proc`、`inline`、`noinline`、`always_inline`、`specialize`、`reducible`、`irreducible`、`ext`、`grind`、`instance`、`match_pattern`、`inherit_doc`、`deprecated` だけを書ける
  - 処理を足す属性（`init`、`tactic`、`builtin_…` など）が多くあるので、書けるほうを並べている（足すときは、`CmVerify/Meta.lean` の `allowedAttrs` を変える）
- 命令は、宣言、名前空間、取り込みなどの、決めたものだけを書ける（一覧は `CmVerify/Meta.lean` の `allowedCommands`。検査の命令を定義するファイルには、この一覧は掛からない）
  - `#html` や `postprocess_traces` のように、`#eval` と同じに、書いた項を処理として動かす命令があるので、書けるほうを並べている（足すときは、`allowedCommands` を変える）
  - 一覧に無い命令の単語は、コンストラクタの名前や、`.` の直後の名前としても書けない（`| seal`、`.recall` など。Leanは名前として読むが、検査は単語で調べるので、名前を変える）
- `simp` の中で動く処理を足す書き方（`simproc_decl` など）は、証明の道具を定義するファイル（`CmVerify/Proof/Norm.lean`）にだけ書ける
- `#eval` は、`Test.lean` という名前のファイルにだけ書ける
- `CmVerify/` のファイルは、全て `CmVerify.lean` から取り込みをたどって届くようにする（届かないファイルは、ビルドも検査もされない）
  - `.lean` のファイルは、`CmVerify/`、`Solution/`、`Challenge/` と、決めた名前のファイルにだけ置ける
  - 取り込めるのは、`Init`、`Std`、`Lean` と、このパッケージのモジュールだけである
  - `lakefile.toml` には、ライブラリと実行ファイルの、名前と場所だけを書ける
- 生成した定理が依存してよい公理は、`propext`、`Classical.choice`、`Quot.sound` と、`bv_decide` が定理ごとに足す公理（`<定理>._native.bv_decide.ax_<番号>`）だけである
  - 後者は、SATソルバの出したLRATの証明を、Leanで証明済みの検査器をコンパイルして動かして確かめた結果であり、Leanのコンパイラを信頼することにあたる
  - 報告の根拠の欄に、その公理の数を出す

前提の付いた定理には、前提を満たす具体例を付ける（[証明の外部の検査](../docs/design/v0.18.0/lean-native/gates.md)）。

- 定理の直後に、`witness 定理 値… 前提の証明…` を書く（定理を、具体的な値に当てはめる）
- `make verify-proofs` が、前提の付いた全ての定理に具体例があることを確かめる
- 定理は、名前空間 `CmVerify` の中に、`private` を付けずに、`theorem` で書く（そうでない定理は検査の対象から外れるので、`make verify-proofs` が失敗にする）
  - 名前には、`_` で始まる部分と、Leanが自動で作る定理の名前（`foo.eq_1` など）を使わない

定理の命題は、`Challenge/` にも書く。

- `CmVerify/<パス>.lean` に定理 `foo` を足したら、`Challenge/<パス>.lean` に、同じ命題を `theorem foo.stmt … := sorry` の形で書く
  - `Challenge/` のファイルに書けるのは、取り込み、名前空間、変数の宣言（1行で書く）と、この形の命題だけである
  - 命題は、行の初めから書き、続きの行は字下げして、`:= sorry` で終わる行で閉じる
  - `universe` は書けない（宇宙の変数は、現れる順に自動で束縛されるので、証明した定理の側も、現れる順に宣言する）
  - 命題の中には、作戦（`by`）、文字列の埋め込み（`s!` など）、命令を始める単語（`variable`、`instance` など。一覧は `CmVerify/Meta.lean` の `commandWords`）を書けない
- `make verify-proofs` が、定理と命題を突き合わせ、Linuxでは `lake comparator`（命題の照合）と `lake check`（別に動くカーネルでの確認と、公理の検査）も動かす
- 既にある命題を変えるときは、その変更だけのPRにする

## 既知の失敗の登録

`known-failures/native/<検証項目>.json` に1件ずつ書く。

```json
{
  "item": "CM-OP-02",
  "entries": [
    { "case": "mod_int", "opt": [0, 3], "issue": 123 }
  ]
}
```

- `item` は検証項目の番号で、ファイル名と同じにする
- `case` は組み合わせの名前（報告の「組み合わせ」の欄）、`opt` は最適化レベル、`issue` は不具合のissueの番号である
- `"method": "exec"` のように方法（`proof`、`exec`、`tool`）を書くと、その方法の結果だけを隠す（書かなければ、全ての方法）
- `"platform": ["linux-x86_64"]` のように機械の種類を書くと、その機械で動かしたときだけ使う（書かなければ、全ての機械）
  - 書けるのは `macos-arm64`、`macos-x86_64`、`linux-x86_64`、`linux-arm64` で、今の機械の種類は報告の先頭に出る
- 登録するのは、同じ種類の機械なら、どれでも失敗する検査だけである（CPUや、メモリに残っていた値で結果が変わる検査の直し方は、`docs/design/v0.18.0/lean-native.md` の「既知の失敗」にある）
- 1件が隠すのは、書いた組み合わせだけである
- 登録した組み合わせが成功すると、予期しない成功として失敗にする（直ったら登録を消す）
- どの組み合わせにも当たらない登録も失敗にする
- `cmverify native --check-issues` を付けると、閉じたissueを指す登録を失敗にする
- 登録した検査は、他の検査と分けて動かす（コンパイルできない検査や途中で止まる検査が、他の検査の結果を隠さないようにするため）
