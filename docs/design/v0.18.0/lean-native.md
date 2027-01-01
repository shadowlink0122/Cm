# nativeバックエンドの検証の実装

[Leanによるバックエンドの検証](lean-backend-verification.html) のうち、nativeバックエンド（#908）の検証を動かすための実装である。
共通の仕組み（#902〜#906）は、nativeに要る最小限だけを作った。

## 文書の構成

| 文書 | 内容 |
|---|---|
| [LLVM IRの扱いと証明](lean-native/proofs.html) | Cmの意味論、LLVM IRの変換、ポインタの値、全ての入力についての証明、公理 |
| [実行の照合](lean-native/exec.html) | 検査の書き方、検査の終わり方、Cのソースとのリンク、生成するプログラムと値 |
| [わざと壊した出力](lean-native/mutants.html) | 検証が誤りを見逃さないことの確認 |
| [証明の外部の検査](lean-native/gates.html) | `lake check`、`lake comparator` による確認と、命題の変更の警告 |
| [検証項目の一覧](lean-verification-items.html) | 検証項目の番号と内容 |

## 対象

- `cm` がnativeバックエンドに出したLLVM IRが、Cmの意味論どおりに動くことを、Leanの証明と実行の照合で確かめる
- 対象は、[検証項目の一覧](lean-verification-items.html)の共通の項目と、nativeに固有の項目で、全て実装した（`lean/CmVerify/Items/`）
  - `make verify-native` の報告には、一覧の項目が全て出る（モジュールの無い項目は「未実装」になる）
- `feature/v0.18.0` に実装し、v0.18.0 に含める
  - 他のバックエンド（jit、wasm、js、sv、baremetal、uefi）の検証は、v0.18.1 で進める
- `docs/bnf/` と構文の検査（#902）は、BNFのうちnativeの分（Cmの共通の文法、nativeが受け付ける構文の文法、nativeが出力するLLVM IRの文法）がそろった（ほかのバックエンドの文法は、無い）
  - 作ったもの: BNFの読み込みと検査、字句への分け方、構文解析、Cmの字句と構文の文法（`docs/bnf/common/`）、nativeが受け付ける構文の文法（`docs/bnf/native/source.bnf`）、最適化なしのLLVM IRの出力の文法（`docs/bnf/llvm/` と `docs/bnf/native/`）
  - 文法がリポジトリの `.cm` を全て読めることと、文法の選択肢ごとの最小のプログラムを `cm check` が構文エラーにしないことを、毎回確かめる
  - `tests/common` の `.cm` を `cm` が出力したLLVM IRを、出力の文法で全て読めることと、文法の形が全て出力に現れることも、毎回確かめる
  - nativeの文法が `@reject` で受け付けないとした選択肢だけを、`cm compile` が決めた診断で拒否することと、`@reject` がバックエンドの対応表と食い違わないこと、nativeで動かすテストを `@reject` を付けたままの文法で全て読めることも、毎回確かめる（[`docs/bnf/native/README.md`](../../bnf/native/README.html)）
  - まだ作っていないもの: native以外のバックエンドの文法、文法から生成するファイル

## 構成

`lean/` に、外部のパッケージに依存しないLeanのプロジェクトを置いた。

| 場所 | 内容 |
|---|---|
| `CmVerify/Spec/` | Cmの意味論（`Int.lean` は整数、`bool`、`char`） |
| `CmVerify/Target/Llvm/` | LLVM IRの読み込み（`Parse`）、命令の意味論（`Sem`）、Leanの定義への変換（`Translate`） |
| `CmVerify/Item.lean` | 検証項目の枠組み（検査、証明の対象、項目の型） |
| `CmVerify/Items/` | 検証項目ごとのモジュール（`Cm/` は共通の項目、`Nat/` はnativeに固有の項目） |
| `CmVerify/Gen/` | 演算の表（`Case`）、演算の検査の生成（`Program`）、検査をプログラムにまとめる処理（`Compose`） |
| `CmVerify/Proof/` | 定理の生成（`Emit`）と確認（`Run`）、証明の前の書き換え（`Norm`）、仕様書の例の証明（`SpecExamples`） |
| `CmVerify/Backend/` | コマンドの実行（`Process`）、nativeの実行と照合（`Native/Exec`）、証明（`Native/Proof`） |
| `CmVerify/Report/` | 検証項目の一覧の読み込み（`Catalog`）、結果、既知の失敗、報告 |
| `CmVerify/Bnf/` | `docs/bnf/` の文法の読み込み（`Read`）、取り込みと合成（`Load`）、検査（`Check`）、字句への分け方（`Lex`）、予約語の照合（`Keyword`）、コーパスでの確認（`Corpus`）、構文解析（`Parse`）、字句に分ける前の書き換え（`Prepare`）、最小のプログラム（`Program`）、`@reject` の確認（`Source`、`Diagnostic`）、対応表との照合（`Matrix`） |
| `CmVerify/Meta.lean` | 検証の仕組みのソースの規則の検査 |
| `Main.lean` | `cmverify` コマンド |
| `BnfMain.lean` | `cmbnf` コマンドの入口（`docs/bnf/` の文法の検査。検証項目を取り込まないので、すぐ始まる。中身は `CmVerify/Bnf/Cli.lean`） |
| `known-failures/native/` | 既知の失敗（`<検証項目>.json`。原因ごとに分けるときは `<検証項目>.<名前>.json`） |
| `mutants/native/` | わざと壊した出力（ファイル名の付け方は同じ） |

## 検証項目の枠組み

検証項目ごとに、`lean/CmVerify/Items/` のモジュールで1つの `Item` を定義する。

```lean
def item : Item :=
  { id := "CM-OP-02"
    minCases := 60
    proof := ...      -- 全ての入力について証明する関数
    exec := ...       -- 実行して照合する検査
    tool := ...       -- 道具を使う検査
    negative := ... } -- 道具を使う検査に、わざと壊した出力を渡す確認
```

- 項目は、証明、実行の照合、道具を使う検査のうち、要るものだけを持つ
- `id` は検証の項目の一覧の番号で、一覧に無い番号は失敗にする
- `cmverify` は、検証の項目の一覧の文書の表を読み、報告に全ての項目を出す
  - 一覧を文書とLeanの両方に書くとずれるので、文書だけを元にした

### 件数の下限

- `minCases` は、1つの最適化レベルで検証する組み合わせの数の下限で、下回れば失敗にする
  - 生成の誤りで検査が減り、1件も検証せずに成功になるのを防ぐ
  - 生成する数から計算せず、項目のモジュールに数で書く

### 項目の一覧の生成

項目のモジュールを取り込む一覧（`lean/CmVerify/Items/All.lean`）は、`scripts/lean/registry.sh` がビルドの前に作り、gitでは管理しない（ビルドをしない `make verify-native-run` も、検証の仕組みのソースの検査が取り込みをたどれるように、初めに作る）。

- 一覧をgitで管理すると、項目を足すPRの全てが同じファイルを変えることになり、マージのたびに衝突する
- 一覧に入るのは `Items/<グループ>/<項目>.lean` で、補助のモジュールは `Items/<グループ>/<項目>/` の下に置く
- 同じ番号の `Item` を複数のモジュールで定義すると、1つの項目にまとめる（証明の対象と検査をつなぎ、件数の下限は足し合わせる）
  - 既にある項目に検査を足すPRも、新しいファイルを置くだけで済む
  - 既知の失敗と、わざと壊した出力のファイルも、`<検証項目>.<名前>.json` の形で分けられる

## 証明と実行の照合の要点

- 証明は、`cm compile --lir-opt -O<n>` が出すIRの関数をLeanの定義に変換し、全ての引数の値で意味論と一致することを `bv_decide` で確かめる
  - 対応していない形は変換を止め、時間切れと合わせて「証明していない」と報告する
  - 反例が出たら、その値を引数にしたプログラムを実行し、`cm` の不具合か、意味論か変換の誤りかを報告に書く
- 実行の照合は、検査をまとめたCmのプログラムを動かし、標準出力と終了コードを、Leanの意味論で求めた期待値と比べる
- 仕様に規則が無い動作は、値を規定しないものとし、未定義の動作と異常終了だけを許さない
- どの方法でも、わざと壊した出力を検出できることを毎回確かめ、1件も登録が無い項目は失敗にする

## 項目の文書

検証項目ごとの文書は、`docs/design/v0.18.0/lean-items/` に、項目の番号を小文字にした名前（`cm-op-07.md` の形）で置く。

- 書くのは次のものだけで、80行ほどまでにする
  - 対象
  - 期待値の根拠
  - 定義で決めた点（仕様に明記が無いもの）
  - 組み合わせの表
  - 対象にしないもの
  - 既知の失敗の表
- 次のものは、ほかの場所にあるので書かない
  - 検査の作り方 — `lean/CmVerify/Items/` の各ファイルの先頭
  - わざと壊した出力 — `lean/mutants/native/`
  - 失敗する検査の名前 — `lean/known-failures/native/`
  - 結果 — CIの報告

## PRの分け方

- 1つの検証項目につき、`feature/v0.18.0` 向けのPRを1つ作る
- 項目のPRは、新しいファイルだけを足す
  - `lean/CmVerify/Items/<グループ>/<項目>.lean`（項目の定義と検査の生成）
  - `lean/CmVerify/Spec/` の新しいモジュール（その項目の意味論）
  - `lean/mutants/native/<検証項目>.json` と `lean/known-failures/native/<検証項目>.json`
  - `docs/design/v0.18.0/lean-items/` の項目の文書（「項目の文書」）
- 新しいファイルだけを足すので、項目のPRどうしは、どの順番でマージしても衝突しない
- 既にある項目に検査を足すときは、検査を `lean/CmVerify/Items/<グループ>/<項目>/` の新しいファイルに書き、項目のモジュールから読み込む
  - 同じ項目を直すPRが他に開いているときは、同じ番号の項目を別のモジュールで定義すれば、新しいファイルだけで足せる（`cmverify` が1つにまとめる）
- 枠組み、`Target/Llvm/`、他の項目が足したモジュールを変える必要があるときは、その変更だけのPRを先に作る
- 他の項目が足したモジュールを使う項目のPRは、そのPRを前提として本文に書く
- リリースノートは、検証の全体を1つの節にまとめてあり、項目のPRでは追記しない

## 既知の失敗

`known-failures/native/<検証項目>.json` に、組み合わせの名前、最適化レベル、issueの番号を書く。

- 登録した不具合は、v0.18.0 では修正しない（v0.18.1 で修正する）
- 登録したまま成功した組み合わせと、どの組み合わせにも当たらない登録は、失敗にする
- `--check-issues` を付けると、閉じたissueを指す登録も失敗にする（`gh` を使う）
- 方法（`method`）を書くと、その方法の結果だけを隠す（証明は通り、実行だけが違う不具合のため）
- 機械の種類（`platform`）を書くと、その機械で動かしたときだけ使う（片方のOSだけで起きる不具合のため）
  - CIは `ubuntu-24.04`（`linux-x86_64`）と `macos-15`（`macos-arm64`）で動かすので、片方だけで失敗する組み合わせを登録できないと、もう片方で「予期しない成功」になる
- 登録する検査は、同じ種類の機械なら、どれでも失敗する形にする（成功する機械があると、CIがその機械に当たったときに「予期しない成功」になる）
  - 最適化のしかたは、CPUの種類で変わる（CIのUbuntuは、`generic`、`znver3`、`graniterapids` などのどれかになる）。実行するまで決まらない値（`rand` の結果など）を使い、`CM_TARGET_CPU` を変えて確かめる
  - 初期化していない値を読む不具合では、読む直前に、スタックとレジスタを決まった値で埋める（`lean/CmVerify/Gen/Leftover.lean` の `careful` と `carefulCall`）
  - 残っていた値がそのまま結果になる不具合では、正しい結果の違う演算や呼び出しを、順序を変えて並べる（例は `lean/CmVerify/Items/Cm/Flow05/Patterns.lean` の `again`）

## `make` のターゲット

| ターゲット | 内容 |
|---|---|
| `make verify-proofs` | 検証項目の一覧の生成、Leanのビルド（仕様書の例の証明を含む）、検証の仕組みの規則の検査 |
| `make verify-bnf` | `docs/bnf/` の文法の検査、実装の予約語との照合、リポジトリの `.cm` を字句に分け、構文解析できることの確認、バックエンドの対応表と `@reject` の照合、nativeで動かすテストをnativeの文法で読めることの確認（[`docs/bnf/README.md`](../../bnf/README.html)） |
| `make verify-bnf-programs` | ビルドをせずに、文法の選択肢ごとの最小のプログラムを作り、`./cm check` が構文エラーにしないことを確かめ、続けて、nativeの文法の `@reject` の選択肢だけを `./cm compile` が拒否することを確かめる（先に `make build` と `make verify-bnf` が要る。CIは、`lean-build` が `make verify-bnf` でビルドした `cmbnf` を、`lean-verify` の1番目の組のジョブで使う） |
| `make verify-bnf-output` | ビルドをせずに、`tests/common` の `.cm` を `./cm` が最適化なしで出力したLLVM IRを、出力の文法で全て読めることと、文法の形が全て出力に現れることを確かめる（先に `make build` と `make verify-bnf` が要る。CIは、`lean-verify` の1番目の組のジョブで動かす。[`docs/bnf/llvm/README.md`](../../bnf/llvm/README.html)） |
| `make verify-native` | nativeの証明と実行の照合（`LEVEL`、`SEED`、`VERIFY_OPT`、`VERIFY_JOBS`、`VERIFY_FLAGS`、`ITEM`、`SHARD`、`VERIFY_LIMIT`） |
| `make verify-native-run` | ビルドをせずに、`make verify-native` の検証だけを動かす（変数は同じ） |
| `make verify` | BNFの検査と、検証できる全てのバックエンド（今はnativeだけ） |

- `VERIFY_FLAGS` は `cmverify native` へそのまま渡す（CIは `--check-issues` を渡す）
- `ITEM=CM-OP-01,CM-OP-02` のように番号を渡すと、その項目だけを検証する
- `SHARD=2/4` のように渡すと、項目を重さが同じくらいの4つの組に分け、2番目の組だけを検証する
  - 重さは、動かすプログラム、変異、定理のファイルの数から見積もる（`lean/CmVerify/Backend/Native/Shard.lean`）
  - どの機械でも同じ分け方になり、4つの組を合わせると、全ての項目を1回ずつ検証する
- `VERIFY_LIMIT=30` のように渡すと、30分を過ぎた後は新しい仕事を始めず、残りを未実施として報告を書き、失敗で終わる
- Leanが無い環境では、`scripts/ci/install_lean.sh` で入れる
- `make verify-proofs` は、ビルドと規則の検査の後に、証明の検査（公理、前提を満たす具体例、命題との突き合わせ、Linuxでは `lake comparator` と `lake check`）も動かす（[証明の外部の検査](lean-native/gates.html)）

`cm` は、動かしている機械のCPUに合わせたコードを作るので、同じOSでも、CPUの種類によって結果が変わることがある。

- 報告の「機械」の行に、`cm` が対象にしたCPUの名前（LLVMでの名前）を書く
- `CM_TARGET_CPU=znver3 CM_TARGET_FEATURES= make verify-native` のように指定すると、別の種類のCPU向けのコードで確かめられる（機械が持たない命令を使うと、異常終了する）

実行の照合では、プログラムを、スタックの上限を8MBに決めて動かす（上限の既定が大きい機械では、スタックを使い切る不具合があっても、異常終了しないため）。

検証が止まり続けないように、動かすコマンドには上限がある（`lean/CmVerify/Backend/Process.lean`）。

- 上限は、時間（実行は20秒、コンパイルは120秒、証明の1ファイルは最長10分）と、出力の量（標準出力と標準エラー出力のそれぞれで16MiB）である
- 止めたプロセスの終わりと、残った子プロセスが持つ出力は、10秒までしか待たず、合格にしない
- 1つのまとまりで何度も上限に達したら（8個なら6回、325個なら11回）、残りの検査は動かさずに、新しい失敗にする
  - 回数は、まとめて動かす検査、単独で動かす検査、既知の失敗で分けて数え、既知の失敗は3倍まで待つ
- 証明を止めるときは、`lean` が動かすソルバ（`cadical`）も止める（ほかのコマンドの子プロセスは、残ることがある）
- 検査の生成や報告の作成など、Leanの中の計算には上限が無く、道具を使う検査は、始めた後は `VERIFY_LIMIT` を見ない

## CI

`platform.yml` の3種類のジョブが、他のテスト（C++テスト、統合テスト、Tooling）と同じ条件で動く。
`platform.yml` は1つのOSのビルドとテストをまとめたもので、`ci.yml` がOSごとに1回ずつ呼ぶ（呼び出しどうしは待ち合わせない）。

- `lean-build`（OSごとに1つ）: `make verify-proofs` でビルドし、実行に要るファイルだけをまとめる（`scripts/ci/lean/pack.sh`）
- `lean-verify`（OSごとに4つ）: まとめたファイルを広げ（`scripts/ci/lean/unpack.sh`）、`make verify-native-run` で1つの組を検証する
- `lean-check`（Linuxだけ）: `bwrap` を使えるようにしてから（`scripts/ci/lean/sandbox.sh`）、`LEAN_GATE=require` で `make verify-proofs` と `scripts/lean/gate/selftest.sh` を動かす（他のジョブは、このジョブを待たない）

| 項目 | 内容 |
|---|---|
| 起動 | `main` 向けのPR、`main` へのpush、手動実行（`workflow_dispatch`） |
| 変更の検出 | `changes` の `code` に、`lean/**` と検証項目の一覧の文書を含める |
| 前のジョブ | `lean-build` は `changes` だけ（`lint` と `build` を待たない）、`lean-verify` は、同じOSの `build`（他のテストと同じ `cm` を使う）と `lean-build`（もう片方のOSは待たない） |
| OS | `ubuntu-24.04`（x86_64）と `macos-15`（arm64） |
| 最適化と量 | `-O0` と `-O3`（統合テストと同じ）、`LEVEL=quick` |
| 同時に動かす数 | Linuxは4、macOSは3（証明は1件で1GB余りのメモリを使うので、ランナーのCPUの数に合わせた） |
| 既知の失敗 | `--check-issues` で、閉じたissueを指す登録も失敗にする（ジョブに `issues: read` を許す） |
| 報告 | 概要 `summary.md` をジョブのサマリーに出し、組み合わせごとの報告 `report.md` を、IR、定理、生成したプログラムと一緒にアーティファクトに残す |

- Leanは `scripts/ci/install_lean.sh` で入れる
  - elanは固定したバージョンのリリースを直接取得し、Leanは `lean/lean-toolchain` の版を入れる
  - 入れた後に `lean/` で `lake` と `lean` が動くことを確かめ、動かなければ失敗にする
- `lean-verify` は `VERIFY_LIMIT` に45分を渡し、ジョブの上限（60分）で打ち切られる前に、報告を残して終わる（一番長い組は、macOSで25分ほどかかる）
- 組の数を変えるときは、`lean-verify` の `matrix` の `shard` と `shards` を一緒に直す（そろっていなければ、`lean-build` が失敗する）
- 既知の失敗のissueの状態は、`gh issue list` の1回のコマンドで調べる（`GITHUB_TOKEN` で問い合わせられる回数に、1時間ごとの上限があるため。失敗したときだけ、2回まで再試行する）
- LeanのツールチェーンとLeanのビルドの結果は、キャッシュに保存しない（保存と復元の時間で、短縮できる時間が打ち消される）
- ジョブのサマリーは1つのステップで1MiBまでしか出せないので、報告の全体でなく、件数にまとめた概要を出す
  - 失敗と未実施は節ごとに先頭の50件だけを出し、既知の失敗、わざと壊した出力、成功した組み合わせは件数にまとめる
  - 検証項目ごとの表と、検出するはずの不具合の表は、報告と同じものを出す
- 必須チェックにはしていない（失敗の一覧が安定してから必須にする）

## 設計からの変更

- 意味論は1つの評価器にせず、検証項目が確かめる規則ごとの定義に分けた（項目が新しいファイルだけを足せて、仕様書の節と照らしてレビューできる大きさに保てる。複数の項目が使う規則は、共有のモジュールに置く）
- そのため、設計の「機能の組」と「無作為な合成」はまだ作れず、共通の意味論（#904）とテストの生成（#905）で、構文木の評価器と一緒に実装する
- CIは、設計の `verify-proofs` と `verify-backend` にあたる `lean-build` と `lean-verify` に分け、検証項目も4つの組に分けた（1つのジョブでは、ジョブの時間の上限に収まらない。ビルドの結果を渡すので、ビルドは1回で済む）
- PRのCIは、設計のLinuxだけでなく、他のテストと同じくmacOSでも動かす
- `LEVEL=full` の定期実行は、足さないと決めた（全量は、手で `make verify-native LEVEL=full` を動かして確かめる）
- わざと壊した出力に、生成したCmのプログラムを書き換える種類を足した（設計は、`cm` の出力を直接書き換えるものだけを挙げていた）

## 未確認の点

- `LEVEL=full` は、CIでは動かしていない（`ubuntu-24.04` で1回だけ試し、登録の無い失敗は無かった）
- Linuxのarm64では動かしていない
