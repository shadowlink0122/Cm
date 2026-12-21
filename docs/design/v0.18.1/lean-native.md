# nativeバックエンドの検証の実装

[Leanによるバックエンドの検証](lean-backend-verification.html) のうち、nativeバックエンド（#908）の検証を動かすための実装である。
共通の仕組み（#902〜#906）は、nativeに要る最小限だけを作った。

## 目的

- `cm` がnativeバックエンドに出したLLVM IRが、Cmの意味論どおりに動くことを、Leanの証明と実行の照合で確かめる
- 最初は、全ての入力について証明できる整数、`bool`、`char` の演算と変換から始める
- 検証の仕組み自体が誤りを見逃さないことを、わざと壊した出力で毎回確かめる

## 対象の検証項目

[検証の項目の一覧](lean-verification-items.html) の共通の項目のうち、次の9項目を対象にした。

| 検証項目 | 内容 | 関数の数 |
|---|---|---:|
| `CM-OP-01` | 整数の `+`、`-`、`*` | 24 |
| `CM-OP-02` | 整数の `/`、`%` | 16 |
| `CM-OP-03` | `&`、`\|`、`^`、`~` | 32 |
| `CM-OP-04` | `<<`、`>>` | 16 |
| `CM-OP-05` | 整数、`char`、`bool` の比較 | 56 |
| `CM-OP-06` | 単項の `-`、`bool` の `!` | 9 |
| `CM-CONV-01` | 整数から整数への `as` | 56 |
| `CM-CONV-03` | `bool` との `as` | 18 |
| `CM-CONV-04` | `char` との `as` | 16 |

- 型は `tiny`、`utiny`、`short`、`ushort`、`int`、`uint`、`long`、`ulong`、`char`、`bool` である（`char` は算術ができないので、比較と変換だけ）
- 1つの関数に1つの演算を書き、全部で243個の関数を、`-O0` と `-O3` の両方で検証する
- nativeに固有の項目（`NAT-*`）と、残りの共通の項目は、後の段階で足す

## 構成

`lean/` に、外部のパッケージに依存しないLeanのプロジェクトを置いた。

| 場所 | 内容 |
|---|---|
| `CmVerify/Spec/Int.lean` | Cmの整数、`bool`、`char` の意味論 |
| `CmVerify/Target/Llvm/` | LLVM IRの読み込み（`Parse`）、命令の意味論（`Sem`）、Leanの定義への変換（`Translate`） |
| `CmVerify/Gen/` | 演算の表（`Case`）、値とプログラムの生成（`Program`） |
| `CmVerify/Proof/` | 定理の生成（`Emit`）と確認（`Run`）、仕様書の例の証明（`SpecExamples`） |
| `CmVerify/Backend/` | コマンドの実行（`Process`）、nativeの実行と照合（`Native`） |
| `CmVerify/Report/` | 結果、既知の失敗、報告 |
| `CmVerify/Meta.lean` | 検証の仕組みのソースの規則の検査 |
| `Main.lean` | `cmverify` コマンド |
| `known-failures/native.json` | 既知の失敗 |
| `mutants/native.json` | わざと壊した出力 |

## Cmの意味論

整数の値は型の幅の `BitVec` で表し、符号の有無は演算の引数で区別する。
`CANONICAL_SPEC.md` の10.1節、10.3節、10.8節、10.10節から10.12節に合わせた。

```lean
@[cm_spec] def binop (op : BinOp) (s : Bool) (a b : BitVec w) : Res (BitVec w) :=
  match op with
  | .div =>
    { panic := b == 0#w
      unspec := false
      -- 最小値を -1 で割ると、商は被除数自身になる（10.10節）
      val := if s && a == BitVec.intMin w && b == -1#w then a
             else if s then a.sdiv b else a.udiv b }
  ...
```

- 結果は「実行時エラーで止まる」「値を規定しない」「値」の3つの組で表す
- 仕様に規則が無い次の動作は、値を規定しないものとした（[設計](lean-backend-verification.html) の「先に決める仕様」）
  - `+`、`-`、`*` のあふれ
  - 負のシフト量
- 規定しない場合も、未定義の動作と異常終了は許さない
- 仕様書の例（`-INT_MIN == INT_MIN`、`322 as char` が `66` など）を、`CmVerify/Proof/SpecExamples.lean` でLeanのカーネルの計算により確かめる

## LLVM IRの扱い

`cm compile --lir-opt -O<n>` が出すIRから、関数の定義と文字列の定数を読む。

- 対応する命令
  - 整数の二項演算（`nsw`、`nuw`、`exact` を含む）、`icmp`、`select`、`trunc`、`zext`、`sext`
  - `alloca`、`load`、`store`（アドレスが `load` と `store` にしか使われない場所だけ）
  - `phi`、`br`、`switch`、`ret`、`unreachable`
  - `call`（`puts`、`exit`、同じモジュールで定義した関数）
- 値は「式」と「poison かどうかの条件」の組で追い、未定義の動作になる条件を経路に沿って積み上げる
- 同じモジュールの関数の呼び出しは、本体をその場に展開する（`-O3` では、同じ本体の関数が別の関数の呼び出しに併合されるため）
- ループ、対応していない命令、アドレスのそれ以外の使い方があれば変換を止め、「証明していない」と報告する

変換の結果は、経路ごとの終わりから作る5つのLeanの定義になる。

| 定義 | 意味 |
|---|---|
| `bad` | 未定義の動作になるか、poison を返す |
| `exits` | `exit` で終わる |
| `code` | `exit` の終了コード |
| `printed` | 出力した文字列の並びの番号 |
| `ret` | 戻り値 |

## 全ての入力についての証明

`int` の `%` を `-O3` で証明する定理は、次のように生成される（定義の本体は省略）。

```lean
theorem correct (x0 : BitVec 32) (x1 : BitVec 32) :
    bad x0 x1 = false ∧
    exits x0 x1 = (Spec.Int.binop .mod true x0 x1).panic ∧
    ((Spec.Int.binop .mod true x0 x1).panic = true → code x0 x1 = 1#32 ∧ printed x0 x1 = 1#8) ∧
    ((Spec.Int.binop .mod true x0 x1).panic = false → printed x0 x1 = 0#8 ∧
      ((Spec.Int.binop .mod true x0 x1).unspec = false → ret x0 x1 = (Spec.Int.binop .mod true x0 x1).val)) := by
  simp only [bad, exits, code, printed, ret, cm_spec, llvm_sem]
  repeat' split
  all_goals bv_decide (config := { acNf := true, timeout := 60 })
```

- `bool` の引数は `Bool` で量化し、IRには `i8` の `0` か `1` にして渡す
- 証明は、両方の定義を展開し、`if` の条件で場合を分けてから `bv_decide` に渡す
  - 場合を分けないと、`select` で除数を差し替える形と仕様の形とで別々の除算の回路ができ、64ビットの除算がSATソルバで時間切れになった
  - `-O3` は乗算の被演算子の順を入れ替えるので、`acNf` を有効にした
- 反例が出たら、その値を引数にしたプログラムを作って実行し、実行でも違うか（`cm` の不具合）、実行では一致するか（意味論か変換の誤り）を報告に書く
- 時間切れは「証明していない」として報告する

### 公理

- 生成した定理が依存してよい公理は、`propext`、`Classical.choice`、`Quot.sound` と、`bv_decide` が定理ごとに足す `<定理>._native.bv_decide.ax_<番号>` だけである
- `bv_decide` は、SATソルバの出したLRATの証明を、Leanで証明済みの検査器をコンパイルして動かして確かめ、その結果を公理にする
  - これはLeanのコンパイラを信頼することにあたる（[設計](lean-backend-verification.html) の「信頼する範囲」）
  - 報告の根拠の欄に、その公理の数を出す
- `CmVerify/Proof/SpecExamples.lean` の証明は `decide` だけを使い、標準の公理にも依存しない

## 実行の照合

演算 × 型 × 境界の値の表から、検証項目と型ごとに1つのプログラムを作る。

```cm
// cmverify が生成したプログラム（手で直さない）
import std::io::println;

int div_int(int a, int b) { return a / b; }
int mod_int(int a, int b) { return a % b; }

int main() {
    int int_0 = 0;
    ...
    int int_8 = -2147483648;
    println("1 {div_int(int_0, int_1)}");
    ...
    return 0;
}
```

- 期待値は、Leanの意味論で計算する（`9 -2147483648` のように、番号と値を1行に出す）
- 値は、`0`、`1`、`2`、`-1`、`7`、`-7`、型の幅、最大値、最小値を使う（`LEVEL=full` では、幅の前後、`0x55...` と `0xAA...` の並び、種から作る疑似乱数の値も足す）
- 値を規定しない検査は、その型の値が出力されたことだけを確かめる
- ゼロ除算は、演算ごとに別のプログラムにし、`integer division by zero` を標準出力に出して終了コード `1` で止まることを確かめる
- 途中で止まった場合は、出力の無い最初の番号から止まった検査が分かる

## わざと壊した出力

`mutants/native.json` に、IRの関数の中の文字列の置き換えとして9個を登録した。

| 名前 | 壊した内容 |
|---|---|
| `sext-to-zext` | 符号付きの値の拡張をゼロ拡張に取り違える |
| `no-divzero-check` | ゼロ除算の検査を消す |
| `no-intmin-guard` | 最小値を `-1` で割る場合の回避を消す |
| `ashr-to-lshr` | 符号付きの右シフトを論理シフトに取り違える |
| `no-shift-mask` | シフト量を型の幅で割った余りにしない |
| `slt-to-ult` | 符号付きの比較を符号なしの比較に取り違える |
| `char-signed-compare` | `char` を符号付きとして比べる |
| `bool-inverted` | `as bool` の真偽を逆にする |
| `srem-to-urem` | 負の数の余りを符号なしで求める |

- 全ての最適化レベルで、証明が通らなくなる（反例が出る）ことを確かめる
- 置き換える文字列がIRに無ければ失敗にする（IRの形が変わったら変異を直す）

## 既知の失敗

`known-failures/native.json` に、検証項目、関数の名前、最適化レベル、issueの番号を書く。

- 登録したまま成功した組み合わせと、どの組み合わせにも当たらない登録は、失敗にする
- `--check-issues` を付けると、閉じたissueを指す登録も失敗にする（`gh` を使う）
- 今は登録は無い

## `make` のターゲット

| ターゲット | 内容 |
|---|---|
| `make verify-proofs` | Leanのビルド（仕様書の例の証明を含む）と、検証の仕組みの規則の検査 |
| `make verify-native` | nativeの証明と実行の照合（`LEVEL`、`SEED`、`VERIFY_OPT`、`VERIFY_JOBS`、`VERIFY_FLAGS`） |
| `make verify` | 検証できる全てのバックエンド（今はnativeだけ） |

- `VERIFY_FLAGS` は `cmverify native` へそのまま渡す（CIは `--check-issues` を渡す）
- Leanが無い環境では、`scripts/ci/install_lean.sh` で入れる

## CI

`ci.yml` に、ジョブ「Leanによる検証 native」を足した。
起動の条件と、使う `cm` は、他のテスト（C++テスト、統合テスト、Tooling）と同じにした。

| 項目 | 内容 |
|---|---|
| 起動 | `main` 向けのPR、`main` と `develop` へのpush、手動実行（`workflow_dispatch`） |
| 変更の検出 | `changes` の `code` に `lean/**` を足した（`lean/` だけを変えたPRでも、ビルドと全てのテストが動く） |
| 前のジョブ | `build`（OSごとにビルドした `cm` のアーティファクトを使う） |
| OS | `ubuntu-24.04`（x86_64）と `macos-15`（arm64） |
| 最適化 | `-O0` と `-O3`（統合テストと同じ） |
| 量 | `LEVEL=quick` |
| 同時に動かす数 | 3（証明は1件で1GB余りのメモリを使うので、macOSのランナーのCPUの数に合わせた） |
| 既知の失敗 | `--check-issues` で、閉じたissueを指す登録も失敗にする（ジョブに `issues: read` を許す） |
| 報告 | `report.md` をジョブのサマリーに出し、IR、定理、生成したプログラムと一緒にアーティファクトに残す |

- Leanは `scripts/ci/install_lean.sh` で入れる
  - elanは固定したバージョン（`v4.5.0`）のリリースを直接取得し、Leanは `lean/lean-toolchain` の版を入れる
  - 入れた後に `lean/` で `lake` と `lean` が動くことを確かめ、動かなければ失敗にする
  - ローカルでも同じスクリプトで入れられる（既にelanがあれば、Leanの版だけをそろえる）
- LeanのツールチェーンとLeanのビルドの結果は、キャッシュに保存しない
  - ツールチェーンは展開後に3.3GBあり、取得と展開は約40秒だった
  - `lean/` のビルドは何も無い状態から約21秒で、ビルドの結果は128MBあった
  - どちらもキャッシュの保存と復元の時間で、短縮できる時間が打ち消される
- 必須チェックにはしていない（失敗の一覧が安定してから必須にする）

## 設計からの変更

- 証明の対象のIRは、LLVMの最適化の後のIR（`--lir-opt`）にした
  - 設計では最適化の前のIRを出すオプションを足すとしていたが、最適化の後のIRでも対象の関数を全て証明でき、LLVMの最適化まで検証の範囲に入る
  - 最適化が対応していない命令を持ち込んだ場合に、最適化の前のIRを出すオプションを足す
- 64ビットの乗算と除算も、場合を分けることで数秒で証明できたので、対象の幅は狭めなかった
- CIは、設計の `verify-proofs` と `verify-backend` の2つのジョブに分けず、他のテストと同じ条件で、OSごとに1つのジョブにした
  - `make verify-native` は `make verify-proofs` を含むので、分けるとLeanの導入とビルドが2回になる
  - 設計ではPRのCIをLinuxだけにしていたが、他のテストと同じくmacOSでも動かす
  - `LEVEL=full` の定期実行は、まだ足していない
- 設計ではLeanのツールチェーンとビルドの結果をキャッシュするとしていたが、測った結果、保存しないことにした（「CI」の節）

## 段階の分け方

| 段階 | 内容 | 状態 |
|---|---|---|
| 1 | `lean/` の土台、整数の意味論、LLVM IRの変換、証明と実行の照合、変異、既知の失敗、`make` | 本文書 |
| 2 | CIのジョブ（他のテストと同じ条件で、LinuxとmacOSで `make verify-native` を動かす）と、Linuxでの確認 | 本文書 |
| 3 | `docs/bnf/` と構文の検査（#902） | 未着手 |
| 4 | 浮動小数、文字列、メモリ、関数の呼び出しの意味論と、実行の照合の拡張 | 未着手 |
| 5 | nativeに固有の項目（Cとの境界、リンク、ランタイム） | 未着手 |

## テストの計画と結果

macOS（arm64）で、このブランチでビルドした `cm`（`f2148a59` に `src/` の変更は無い）に対して確かめた。

- `make verify-native`（`LEVEL=quick`、`-O0` と `-O3`）
  - 証明: 486件（243個の関数 × 2つの最適化レベル）が全て成功した
  - 実行の照合: 486件の組み合わせが全て一致した
  - わざと壊した出力: 18件（9個 × 2つの最適化レベル）を全て反例で検出した
- 失敗の経路の確認
  - `Spec` に `sorry` と `partial` を書くと、`cmverify meta` が検出する
  - 意味論をわざと誤らせる（符号付きの最小値を `-1` で割った余りを被除数にする）と、仕様書の例の証明がビルドで失敗し、生成した定理は反例を出し、反例の実行は「実行では一致した」と報告する
  - 成功する組み合わせを既知の失敗に登録すると「予期しない成功」、存在しない組み合わせを登録すると「どの組み合わせにも当たらない」として失敗になる
- CI（このブランチでの手動実行）
  - ジョブ「Leanによる検証 native」は、`ubuntu-24.04`（x86_64）と `macos-15`（arm64）の両方で成功した
  - どちらのOSでも、証明486件、実行の照合486件、わざと壊した出力18件の検出の全てが成功し、証明していない組み合わせは無かった
  - Leanの導入は約20秒、`make verify-native`（Leanのビルドを含む）はLinuxで約1分30秒、macOSで約2分15秒だった
- 時間
  - `make verify-native` の全体（Leanのビルド済みの状態から）は約2分20秒だった
  - 証明の486件は約1分で、残りは実行の照合のコンパイル（主に `-O3`）だった
  - 他の重い処理と並んでいると、`-O3` のコンパイルが大きく遅くなる（同じ照合で7分余りかかったことがある）

## 未確認の点

- `LEVEL=full` は、CIでは動かしていない（定期実行は未着手）
- Linuxのarm64では動かしていない
