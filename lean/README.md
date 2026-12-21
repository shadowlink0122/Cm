# Leanによるバックエンドの検証

`cm` が実際に出した出力が、Cmの意味論どおりに動くことを確かめる仕組みである。
設計は [Leanによるバックエンドの検証](../docs/design/v0.18.1/lean-backend-verification.md)、nativeの実装は [nativeバックエンドの検証の実装](../docs/design/v0.18.1/lean-native.md) にある。
今はnativeバックエンドの整数、`bool`、`char` の演算と変換を対象にしている。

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
make verify-native
```

- `make verify-proofs`: Leanのソースをビルドし、Cmの意味論が仕様書の例を再現すること（`CmVerify/Proof/SpecExamples.lean`）と、検証の仕組みの規則を確かめる
- `make verify-native`: nativeバックエンドを検証する
- `make verify`: 検証できる全てのバックエンドを検証する

CIでは、他のテストと同じ条件（`main` 向けのPRなど）で、LinuxとmacOSの両方で `make verify-native` を動かす。
報告はジョブのサマリーとアーティファクト（`lean-verify-native-<OS>`）に出る。

`make verify-native` には次の変数を渡せる。

| 変数 | 既定 | 意味 |
|---|---|---|
| `LEVEL` | `quick` | 実行の照合の量（`quick` は境界の値だけ、`full` は疑似乱数の値も足す） |
| `SEED` | `1` | 疑似乱数の種 |
| `VERIFY_OPT` | `0,3` | 最適化レベル |
| `VERIFY_JOBS` | `4` | 同時に動かす数 |
| `VERIFY_FLAGS` | 空 | `cmverify native` へそのまま渡す指定（`--check-issues` など） |

報告は `.tmp/verify/native/report.md` に書く。
生成したCmのプログラム、LLVM IR、定理のファイルも `.tmp/verify/native/` の下に残る。

## 検証の方法

1. 全ての入力についての証明
   - 演算1つだけの関数を並べたCmのプログラムを `cm compile --lir-opt` でLLVM IRにする
   - IRの関数をLeanの定義に変換し、Cmの意味論と比べる定理を作り、`bv_decide` で全ての入力について証明する
   - 反例が出たら、その値で実行して確かめる
2. 実行の照合
   - 演算 × 型 × 境界の値の表から、番号付きの検査を並べたプログラムを作る
   - 期待値はLeanのCmの意味論で計算する
   - 実行ファイルを作って動かし、標準出力と終了コードを比べる
3. わざと壊した出力の検出（`mutants/native.json`）
   - IRの一部を書き換え、証明が通らなくなることを確かめる
   - 検出できない変異があれば失敗にする

## ディレクトリ

| 場所 | 内容 | 書き方の規則 |
|---|---|---|
| `CmVerify/Spec/` | Cmの意味論 | AIは下書きだけ。人がレビューする |
| `CmVerify/Target/` | LLVM IRの読み込み、命令の意味論、Leanの定義への変換 | AIは下書きだけ。人がレビューする |
| `CmVerify/Gen/` | 演算の表、値、Cmのプログラムの生成 | AIが書いてよい |
| `CmVerify/Proof/` | 定理の生成と確認、仕様書の例の証明 | AIが書いてよい |
| `CmVerify/Backend/` | コマンドの実行、nativeの実行と照合 | AIが書いてよい |
| `CmVerify/Report/` | 結果の集計と報告 | AIが書いてよい |
| `known-failures/` | 既知の失敗 | issueと対応づける |
| `mutants/` | わざと壊した出力 | 全て検出できること |

## 証明の規則

`make verify-proofs` が `cmverify meta` で確かめる。

- 書いてはいけない: `sorry`、`admit`、`axiom`、`native_decide`、`decide +native`、`unsafe`、`implemented_by`、`extern`
- `Spec/` と `Target/` では `partial` も書いてはいけない
- 生成した定理が依存してよい公理は、`propext`、`Classical.choice`、`Quot.sound` と、`bv_decide` が定理ごとに足す公理（`<定理>._native.bv_decide.ax_<番号>`）だけである
  - 後者は、SATソルバの出したLRATの証明を、Leanで証明済みの検査器をコンパイルして動かして確かめた結果であり、Leanのコンパイラを信頼することにあたる
  - 報告の根拠の欄に、その公理の数を出す

## 既知の失敗の登録

`known-failures/native.json` に1件ずつ書く。

```json
{
  "backend": "native",
  "entries": [
    { "item": "CM-OP-02", "case": "mod_int", "opt": [0, 3], "issue": 123 }
  ]
}
```

- `item` は検証項目、`case` は生成した関数の名前、`opt` は最適化レベル、`issue` は不具合のissueの番号である
- 1件が隠すのは、書いた組み合わせだけである
- 登録した組み合わせが成功すると、予期しない成功として失敗にする（直ったら登録を消す）
- どの組み合わせにも当たらない登録も失敗にする
- `cmverify native --check-issues` を付けると、閉じたissueを指す登録を失敗にする
