# LLVM IRの扱いと証明

[nativeバックエンドの検証の実装](../lean-native.html)のうち、Cmの意味論、LLVM IRの変換、全ての入力についての証明を示す。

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
- 仕様に規則が無い次の動作は、値を規定しないものとした（[設計](../lean-backend-verification.html) の「先に決める仕様」）
  - `+`、`-`、`*` のあふれ
  - 負のシフト量
- 規定しない場合も、未定義の動作と異常終了は許さない
- 仕様書の例（`-INT_MIN == INT_MIN`、`322 as char` が `66` など）を、`CmVerify/Proof/SpecExamples.lean` でLeanのカーネルの計算により確かめる
- 意味論は、検証項目が確かめる規則ごとに `Spec/` のモジュールとして足す

## LLVM IRの扱い

`cm compile --lir-opt -O<n>` が出すIR（LLVMの最適化の後のIR）から、関数の定義と文字列の定数を読む。

- 対応する命令
  - 整数の二項演算（`nsw`、`nuw`、`exact` を含む）、`icmp`、`select`、`trunc`、`zext`、`sext`
  - `alloca`、`load`、`store`（アドレスが `load` と `store` にしか使われない場所だけ）
  - ポインタの値の計算（下の「ポインタの値」）
  - `phi`、`br`、`switch`、`ret`、`unreachable`
  - `call`（`puts`、`exit`、同じモジュールで定義した関数）
- 値は「式」と「poison かどうかの条件」の組で追い、未定義の動作になる条件を経路に沿って積み上げる
- 同じモジュールの関数の呼び出しは、本体をその場に展開する（`-O3` では、同じ本体の関数が別の関数の呼び出しに併合されるため）
- ループ、対応していない命令、アドレスのそれ以外の使い方があれば変換を止め、「証明していない」と報告する

### ポインタの値

ポインタは、64ビットのアドレスを持つ整数として扱う（nativeのターゲットは、どれも64ビットである）。
メモリの中身は扱わないので、証明できるのは、アドレスの計算だけである。

- 対応する形
  - ポインタの仮引数と戻り値、`alloca` の変数に入れたポインタの読み書き
  - 添字が1つの `getelementptr`（アドレスの計算は、2の補数で折り返す）
  - `ptrtoint`、`inttoptr`、ポインタどうしの `icmp`、`select`、`phi`
- 次の形は、値を決められないか、条件を確かめられないので、変換を止める
  - ポインタを通した `load` と `store`
  - `alloca` の場所のアドレスを、値として使う形（アドレスの計算、比較、関数の実引数、戻り値）
  - `inbounds` の付いた `getelementptr`（指している領域の範囲の外に出ると poison になるが、範囲はアドレスだけからは分からない）
  - 添字が2つ以上の `getelementptr`（配列と構造体の中の位置）
  - `nonnull`、`dereferenceable`、`align` の付いた仮引数、戻り値、実引数（条件に合わない値は poison になる。定数のアドレスを渡す実引数だけは、条件に合うので受け付ける）
- 変換を止める形は、`CmVerify/Target/Llvm/Translate/Test.lean` で、ビルドのときに確かめる

### 変換の結果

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
  try dsimp +instances only [cm_spec, llvm_sem]
  repeat' split
  all_goals (try simp only [Proof.mulNegLit, Proof.signExtend_setWidth_srem, BitVec.reduceSignExtend, Nat.reduceMul, Nat.reduceLeDiff]) <;>
    bv_decide (config := { acNf := true, timeout := 60 })
```

- `bool` の引数は `Bool` で量化し、IRには `i8` の `0` か `1` にして渡す
- 証明は、両方の定義を展開し、`if` の条件で場合を分けてから `bv_decide` に渡す
  - 場合を分けないと、`select` で除数を差し替える形と仕様の形とで別々の除算の回路ができ、64ビットの除算がSATソルバで時間切れになった
  - `-O3` は乗算の被演算子の順を入れ替えるので、`acNf` を有効にした
  - `-O3` は、定数の倍数を引く計算（`p - n * 12`）を、負の定数の倍数を足す計算（`p + n * -12`）に変えるので、乗算の符号を先に外へ出す（`CmVerify/Proof/Norm.lean` の `mulNegLit`）
    - 負の定数は上位のビットがほとんど立っているので、64ビットの幅では、そのまま渡すとSATソルバで時間切れになった
  - `int % isize` は、余りを32ビットへ切り詰めてから64ビットへ戻すIRになり、そのまま渡すと時間切れになったので、切り詰めと符号拡張を先に取り除く（同じファイルの `signExtend_setWidth_srem`）
- 反例が出たら、その値を引数にしたプログラムを作って実行し、実行でも違うか（`cm` の不具合）、実行では一致するか（意味論か変換の誤り）を報告に書く
- 時間切れは「証明していない」として報告する

### 公理

- 生成した定理が依存してよい公理は、`propext`、`Classical.choice`、`Quot.sound` と、`bv_decide` が定理ごとに足す `<定理>._native.bv_decide.ax_<番号>` だけである
- `bv_decide` は、SATソルバの出したLRATの証明を、Leanで証明済みの検査器をコンパイルして動かして確かめ、その結果を公理にする
  - これはLeanのコンパイラを信頼することにあたる（[設計](../lean-backend-verification.html) の「信頼する範囲」）
  - 報告の根拠の欄に、その公理の数を出す
- `CmVerify/Proof/SpecExamples.lean` の証明は `decide` だけを使い、標準の公理にも依存しない
