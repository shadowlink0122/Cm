import CmVerify.Gen.Basic
import CmVerify.Report.Result

/-!
# 検証項目の枠組み

検証項目（`docs/design/v0.18.0/lean-verification-items.md` の1行）ごとに、1つの `Item` を定義する。
項目は次の3つの方法を、必要なものだけ持つ。

- 全ての入力についての証明（`proof`）: 演算1つだけの関数を `cm` でコンパイルし、出たIRがCmの意味論と一致することを証明する
- 実行の照合（`exec`）: Cmのプログラムを生成し、Leanで求めた期待値と、実行した結果を比べる
- 道具を使う検査（`tool`）: `cm` や外部の道具を動かして、出力の形を調べる

どの方法でも、検証が誤りを見逃さないことを、わざと壊した出力で確かめる（証明と実行は `lean/mutants/` に登録し、道具を使う検査は `negative` に書く）。

項目を足すときは、`CmVerify/Items/` に新しいファイルを置き、その中で `def item : Item` を定義する。
項目の一覧（`CmVerify/Items/All.lean`）は `scripts/lean/registry.sh` が作るので、他のファイルを直す必要は無い。
同じ番号の `Item` を複数のモジュールで定義すると、1つにまとめて検証する（既にある項目に検査を足すときも、新しいファイルを置くだけで済む）。
-/

namespace CmVerify

open CmVerify.Gen CmVerify.Report

/-- 標準出力に出るはずの1行 -/
structure Line where
  /-- 期待する表記（`accept` が無ければ、この文字列と完全に一致することを求める） -/
  text : String
  /-- 値を規定しないときの受け付け方（説明と、受け付けるかどうかの判定） -/
  accept : Option (String × (String → Bool)) := none
  /-- 何の結果か（不一致の説明に使う） -/
  what : String := ""
  deriving Inhabited

namespace Line

/-- この表記と完全に一致する行 -/
def exact (s : String) (what : String := "") : Line := { text := s, what }

/-- 値を規定しない行（`ok` が受け付ける表記であればよい） -/
def unspec (desc : String) (ok : String → Bool) (what : String := "") : Line :=
  { text := "", accept := some (desc, ok), what }

/-- 実際の行が期待に合うかどうか -/
def accepts (l : Line) (actual : String) : Bool :=
  match l.accept with
  | some (_, ok) => ok actual
  | none => actual == l.text

/-- 期待の説明 -/
def describe (l : Line) : String :=
  match l.accept with
  | some (d, _) => d
  | none => l.text

/-- 値を規定しない行かどうか -/
def isUnspec (l : Line) : Bool := l.accept.isSome

end Line

/-- 検査の終わり方 -/
inductive Ending where
  /-- 最後まで実行して、次の検査へ進む -/
  | normal
  /-- 検査の途中でプロセスが終わる（終了コードと、標準エラー出力に含まれるはずの文字列） -/
  | stop (code : Nat) (stderrHas : List String := [])
  /--
  検査の途中でプロセスが異常終了する（標準エラー出力に含まれるはずの文字列）。
  終了コードは、`0` でないことだけを確かめる。
  シグナルで止まるときの終了コードは機械によって違うので、値を決められない異常終了（`panic`、`--sanitize=bounds` の検出など）に使う。
  -/
  | abort (stderrHas : List String := [])
  /--
  コンパイラがプログラムを拒否する（`expect` は空にする）。
  診断を出して、`0` でない終了コードで終わることを確かめる。
  診断に含まれるはずの文字列を1つ以上書く（書かないと、指定の誤りや別の誤りで失敗しても成功になってしまう）。
  -/
  | reject (diagHas : List String)
  /--
  コンパイラがプログラムを拒否するか、受理するなら、`expect` のとおりに最後まで動く。
  受理するかどうかを文書が決めていない書き方に使う（受理したうえで、誤った値になるか異常終了すれば、どちらに決めても誤りである）。
  拒否したときの条件は `.reject` と同じである（診断に含まれるはずの文字列を1つ以上書く）。
  -/
  | rejectOr (diagHas : List String)
  deriving Repr, BEq, Inhabited

/--
実行して照合する1つの検査（報告と既知の失敗の「組み合わせ」にあたる）。

- 通常は、`decls` をトップレベルに、`body` を検査ごとの関数の中に置いて、同じまとまりの他の検査と1つのプログラムにする
- `whole` を指定すると、そのソースをそのまま1つのプログラムとして動かす（`main` の戻り値を確かめる場合など）
- `ending` が `.normal` でない検査は、単独のプログラムにして動かす
-/
structure ExecCase where
  /-- 組み合わせの名前 -/
  name : String
  /-- `std::io::println` 以外に要るimport（`std::core::panic` の形。まとまりの `modules` に置いたモジュールは、`./shop::*` の形） -/
  imports : List String := []
  /-- トップレベルの宣言（同じまとまりの他の検査と名前が重ならないようにする。同じ文字列は1回だけ出力する） -/
  decls : List String := []
  /-- 検査の本体の文 -/
  body : List String := []
  /-- プログラムの全体（指定したら `imports`、`decls`、`body` は使わない） -/
  whole : Option String := none
  /-- 標準出力に出るはずの行 -/
  expect : List Line
  ending : Ending := .normal
  deriving Inhabited

/-- 単独のプログラムにして動かす検査かどうか -/
def ExecCase.alone (c : ExecCase) : Bool := c.whole.isSome || c.ending != .normal

/-- 受理するかどうかを文書が決めていない書き方の検査を作る（拒否するなら、位置の付いた診断を出す） -/
def ExecCase.undecided (name : String) (decls body : List String) (expect : List Line) : ExecCase :=
  { name := "undecided_" ++ name, decls, body, expect, ending := .rejectOr ["error: ", " --> "] }

/-- 1つのプログラムにまとめる検査の並び -/
structure Batch where
  /-- ファイル名（拡張子なし） -/
  name : String
  cases : List ExecCase
  /-- `cm compile` に足す指定（`--sanitize=bounds` など。最適化レベルは足さない） -/
  flags : List String := []
  /-- `cm compile` を動かすときに足す環境変数（`CM_CODEGEN_TIMEOUT` など。実行ファイルを動かすときには足さない） -/
  env : List (String × String) := []
  /--
  一緒にリンクするCのソース（`.c` で終わるファイル名と、内容）。
  `extern "C"` で宣言した関数の相手側をCで書いて、Cの呼び出し規約どおりに値が渡るかどうかを確かめるときに使う。
  -/
  cSources : List (String × String) := []
  /--
  一緒に置くCmのモジュール（`shop.cm` や `util/area.cm` の形の相対パスと、内容）。
  検査のプログラムからは、`imports` に `./shop` や `./util/area::{size}` と書いて取り込む。
  モジュールのあるまとまりのプログラムは、専用のフォルダに置く（ほかのまとまりのモジュールと、名前が重ならないようにするため）。
  -/
  modules : List (String × String) := []
  /--
  `cm compile` を動かすフォルダ（`modules` を置くフォルダからの相対パス。無ければ、検証を動かしたフォルダのままにする）。
  プロジェクトのルートと設定ファイルは、このフォルダから上へ探される。
  -/
  start : Option String := none
  deriving Inhabited

/--
全ての入力について証明する1つの関数。

定理は、`cm` が出したIRの関数について、次の4つを全ての引数の値で主張する。

1. 未定義の動作にならず、poison を返さない
2. 実行時エラーで止まるのは、`panic` が真のときだけである
3. 実行時エラーのときは、終了コードが `1` で、ゼロ除算のメッセージだけを出力する
4. それ以外のときは何も出力せず、`unspec` が偽なら戻り値が `val` に等しい
-/
structure ProofCase where
  /-- 生成する関数の名前（IRでの名前と同じ。組み合わせの名前になる） -/
  name : String
  /-- Cmの宣言（関数の定義と、それが使う宣言） -/
  decls : List String
  /-- `main` の中で関数を1回呼ぶ文（IRに関数を残すため） -/
  call : String
  /-- 定理の仮引数の名前と型（`x0 : BitVec 32` の形） -/
  binders : List (String × String)
  /-- IRの関数に渡す引数のLeanの式 -/
  irArgs : List String
  /-- 実行時エラーになるかどうかのLeanの式 -/
  panic : String := "false"
  /-- 値を規定しないかどうかのLeanの式 -/
  unspec : String := "false"
  /-- 値のLeanの式 -/
  val : String
  /-- 定理が使うLeanのモジュール（`CmVerify.Spec.Int` と `CmVerify.Target.Llvm.Sem` 以外） -/
  imports : List String := []
  /-- 反例の割り当て（変数の名前と値の表記）から、実行で確かめる検査を作る -/
  confirm : List (String × String) → Option ExecCase := fun _ => none
  deriving Inhabited

/-- 16進の1桁の値 -/
def hexDigit (c : Char) : Option Nat :=
  if '0' ≤ c && c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c && c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c && c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

/--
反例の割り当てから、変数 `name` の値を、符号なしの数として読む。
値は、証明の道具が出した表記のまま渡される。
ビットベクタの値は `128#8` の形（10進）で出るが、`0x80#8` の形（16進）も読む。
`ProofCase.confirm` を書くときに使う。
-/
def counterNat (assign : List (String × String)) (name : String) : Option Nat :=
  (assign.lookup name).bind fun v =>
    let num := (v.splitOn "#").headD v
    if num.startsWith "0x" then
      let digits := num.toList.drop 2
      if digits.isEmpty then none
      else (digits.mapM hexDigit).map fun ds => ds.foldl (fun acc d => acc * 16 + d) 0
    else num.toNat?

-- 10進の表記は10進として読む（16進として読むと、2桁以上の値が別の値になる）
#guard counterNat [("x0", "128#8"), ("x1", "0#32")] "x0" == some 128
#guard counterNat [("x0", "128#8"), ("x1", "0#32")] "x1" == some 0
#guard counterNat [("x0", "4294967295#32")] "x0" == some 4294967295
#guard counterNat [("x0", "0x80#8")] "x0" == some 128
#guard counterNat [("x0", "0xFFff#16")] "x0" == some 65535
-- 割り当てに無い変数と、数として読めない表記は読まない
#guard counterNat [("x0", "12#32")] "x1" == none
#guard counterNat [("x0", "zz#32")] "x0" == none
#guard counterNat [("x0", "0x#8")] "x0" == none
#guard counterNat [("b0", "true")] "b0" == none

/-- 道具を使う検査に渡す設定 -/
structure ToolCtx where
  /-- `cm` の実行ファイル -/
  cm : String
  /-- 作業用のディレクトリ（項目ごとに分かれている） -/
  work : System.FilePath
  opts : List Nat
  level : Level
  seed : Nat
  jobs : Nat
  deriving Inhabited

/-- 道具を使う検査に、わざと壊した出力を渡した結果 -/
structure Negative where
  name : String
  /-- 何を壊したか -/
  why : String
  /-- 検査が誤りとして検出したかどうか -/
  detected : Bool
  detail : String
  deriving Inhabited

/-- 検証項目 -/
structure Item where
  /-- 検証項目の番号（`CM-OP-01` の形） -/
  id : String
  /-- 1つの最適化レベルで検証する組み合わせの数の下限（`quick` のとき。下回れば失敗にする） -/
  minCases : Nat
  proof : List ProofCase := []
  exec : Level → Nat → List Batch := fun _ _ => []
  /-- 道具を使う検査（結果の行の `method` は `.tool` にし、`opt` には確かめた最適化レベルを入れる） -/
  tool : Option (ToolCtx → IO (List Row)) := none
  /-- 道具を使う検査に、わざと壊した出力を渡して、検出できることを確かめる -/
  negative : Option (ToolCtx → IO (List Negative)) := none
  deriving Inhabited

/-- 2つの処理の結果をつなぐ -/
def bothIO (a b : Option (ToolCtx → IO (List α))) : Option (ToolCtx → IO (List α)) :=
  match a, b with
  | some f, some g => some fun ctx => do pure ((← f ctx) ++ (← g ctx))
  | some f, none => some f
  | none, g => g

/-- 同じ番号の2つの定義を1つにする（件数の下限は足し合わせる） -/
def Item.append (a b : Item) : Item :=
  { id := a.id
    minCases := a.minCases + b.minCases
    proof := a.proof ++ b.proof
    exec := fun level seed => a.exec level seed ++ b.exec level seed
    tool := bothIO a.tool b.tool
    negative := bothIO a.negative b.negative }

/-- 同じ番号の項目を1つにまとめる（最初に出た順を保つ） -/
def mergeItems (xs : List Item) : List Item :=
  xs.foldl (init := []) fun acc it =>
    match acc.findIdx? (·.id == it.id) with
    | some i => acc.set i (acc[i]!.append it)
    | none => acc ++ [it]

end CmVerify
