# 証明の外部の検査

[nativeバックエンドの検証の実装](../lean-native.html)のうち、AIが書いた証明を、Leanのビルドとは別の道具で確かめる検査の実装を示す。

## 確かめること

| 番号 | 確かめること | 道具 |
|---|---|---|
| `GATE-05` | ビルドした全ての宣言が、別に動くカーネルでも通り、標準の3つの公理だけを使っている | `lake check` |
| `GATE-06` | 証明した定理の命題が、`lean/Challenge/` に書いた命題と同じである | `lake comparator` |
| `GATE-08` | 前提の付いた全ての定理に、前提を満たす具体例がある | `witness`（`lean/CmVerify/Witness.lean` の命令） |
| `GATE-09` | 既にある命題を書き換えたか消した変更に、人の確認を求める警告を出す | `git diff` |

- `lake check` と `lake comparator` は、確かめるコードを隔離する仕組み（`bwrap`）がLinuxにしか無いので、Linuxでしか動かない
  - 他のOSと、`bwrap` を入れていないLinuxの `make verify-proofs` は、実行しなかったことを表示する
  - CIは、Linuxのジョブ「Leanの証明の外部の検査」で `LEAN_GATE=require` を指定し、動かせなければ失敗にする
  - 公理の検査だけは、どのOSでも `scripts/lean/gate/axioms.sh` が確かめる（`sorry` と書かずに公理に頼る証明を、`lake check` の無い環境でも見つける）
- 命題の変更の警告は、`lean/Challenge/` を変えたPRで動くワークフロー（`.github/workflows/lean-statements.yml`）が出す
  - 変わった行に注釈を付ける（命題を足すだけのPRには出さない）
- 全入力の証明（`bv_decide` が専用の公理を作る）は、既定のビルドに入らないので、ここでは確かめない（使った公理は、検証のときに一覧と照合する）

## 命題の照合

設計では、命題を `Spec/` に、証明を `Proof/` に分けることにしていたが、実装では、定理を定義と同じファイル（`Spec/`）に書いた。
`lake comparator` は、命題のモジュールと証明のモジュールにある、同じ名前の定理を比べるので、次の形にした。

| 場所 | 内容 |
|---|---|
| `lean/Challenge/<パス>.lean` | `lean/CmVerify/<パス>.lean` の定理の命題。名前の後ろに `.stmt` を付け、証明は `sorry` にする |
| `lean/Solution.lean` | `CmVerify` の全ての定理を、同じ `.stmt` の名前で宣言し直す（型は、定理からそのまま取る） |

- 命題のファイルは、定義と一緒に定理も取り込むので、定理と同じ名前を使えない（そのため、名前に `.stmt` を付ける）
- 対象は、`theorem` で宣言した全ての定理である（`private` の定理は、証明の中だけで使う補題として対象にしない）
- `scripts/lean/gate/compare.sh` は、照合の前に、定理と命題を突き合わせる
  - 命題の無い定理、定理の無い命題、型の違う命題を、どのOSでも見つける
  - 照合の設定（`lean/comparator.json`）は、このとき全ての定理の名前から作る（名前の一覧を手で書かないので、照合から漏れる定理は無い）
- 命題の中に、`match` と、組を分解する `fun (a, b) => …` は書けない
  - Leanが定理ごとに別の名前の補助の定義を作るので、同じ書き方でも型が一致しない
  - 射影（`p.1`、`p.2`）や `Option.bind` で書く

## 前提を満たす具体例

前提（命題の仮引数）の付いた定理は、前提が互いに矛盾していると、どんな結論でも証明できてしまう。
そこで、前提の付いた定理の直後に、その定理を具体的な値に当てはめた式を書く。

```lean
theorem load_eq_read (m : Memory α) (p x : Nat) (hp : m[p]? = some (.ref x)) (hx : x < m.length) :
    step m (.load p 1) = step m (.read x) := by
  simp [step, follow, hp, hx]

witness load_eq_read [.ref 1, .value (7 : Nat)] 0 1 rfl (by decide)
```

- `witness` は、当てはめた結果を、定理の名前の後ろに `.witness` を付けた名前で宣言する
  - 値と、前提の証明を、全て渡す（決まらない値や、変数が残るとエラーにする）
  - 標準の3つの公理以外を使った証明は、エラーにする
- `scripts/lean/gate/witness.sh` が、前提の付いた全ての定理に具体例があることを確かめる（どのOSでも動く）
  - 具体例の名前の宣言が、その定理を当てはめた形でなければ、失敗にする
- 対象は、`theorem` で宣言した定理のうち、型の先頭に命題の仮引数を持つものである（`→` で書いた前提と、命題のクラスの引数を含む）
- 具体例は、前提を同時に満たす値が1組あることだけを示す（結論が正しいことの確認ではない）
- 検査の対象から外れる書き方があれば、失敗にする（名前空間 `CmVerify` の外の定理、`private` の定理、`def` で書いた証明）

## 定理を足すとき

1. 定理を `lean/CmVerify/` に、名前空間 `CmVerify` の中の `theorem` として書く（`private` は付けない）
2. 前提の付いた定理なら、直後に `witness` で具体例を書く
3. 同じ命題を、`lean/Challenge/` の同じパスのファイルに、名前に `.stmt` を付けて書く（証明は `:= sorry`）
4. `make verify-proofs` で確かめる

既にある命題を変えるときは、その変更だけのPRにする（CIが警告を出すので、命題を弱めていないことを人が確かめる）。

## 制限

- 定義（意味論）を変えると、命題の文字が同じでも意味が変わる
  - これは命題の照合では分からないので、`Spec/` と `Target/` の変更は人がレビューする
- 最初の命題のファイルは、そのときの定理から機械的に書き写したもので、人が確かめた命題ではない
  - これ以降の命題の変更が、レビューで見えるようになる

## 失敗するはずの入力

検査が誤りを見逃さないことを、失敗するはずの入力で確かめる（検証の結果を失敗にする条件の `GATE-07`、`GATE-10` から `GATE-13` を含む）。

| 検査 | 入力 | 確かめる場所 |
|---|---|---|
| `GATE-01` から `GATE-04` | 禁止した書き方を1つずつ含むソース | `lean/CmVerify/Meta/Test.lean`（ビルドのとき） |
| `GATE-05` | 許可していない公理を使った証明 | `scripts/lean/gate/selftest.sh`（Linuxだけ） |
| `GATE-05` の公理の検査 | 証明の無い値（`sorryAx`）で証明した定理と、それを使う定理 | `lean/CmVerify/Axioms/Test.lean`（ビルドのとき） |
| `GATE-06` | 弱めた命題の証明、許可していない公理を使った証明 | `scripts/lean/gate/selftest.sh`（Linuxだけ） |
| `GATE-06` の前の突き合わせ | 弱めた命題、命題の無い定理、定理の無い命題 | `lean/Solution/Test.lean`（ビルドのとき） |
| `GATE-07` | 許していない公理を使った証明、公理の一覧の無い出力 | `lean/CmVerify/Proof/Run/Test.lean`（ビルドのとき） |
| `GATE-08` | 具体例の無い定理、前提が成り立たない定理、`witness` を使わずに書いた具体例、検査の対象から外れる書き方 | `lean/CmVerify/Witness/Test.lean`（ビルドのとき） |
| `GATE-09` | 命題を書き換えた変更、命題のファイルを消した変更 | `scripts/lean/gate/selftest.sh` |
| `GATE-10` | 検出できなかった壊した出力、壊した出力を1件も試していない検証項目 | `lean/CmVerify/Report/Coverage/Test.lean`（ビルドのとき） |
| `GATE-11` | 検証した組み合わせの数が、下限を下回る結果 | `lean/CmVerify/Report/Coverage/Test.lean`（ビルドのとき） |
| `GATE-12` | 既知の失敗に登録の無い失敗 | `lean/CmVerify/Report/Coverage/Test.lean`（ビルドのとき） |
| `GATE-13` | 登録したのに成功した組み合わせ、閉じたissueの登録、どの結果にも当たらない登録 | `lean/CmVerify/Report/Coverage/Test.lean`（ビルドのとき） |
