import CmVerify.Gen.Case

/-!
# 実行して照合するCmのプログラムを作る

- 値は境界の値（`0`、`1`、`-1`、最大値、最小値、型の幅など）と、種から作る疑似乱数の値を使う
- 1つのプログラムに、同じ検証項目と型の検査を番号付きで並べ、1行に1つずつ結果を出す
- 実行時エラーで止まる検査（ゼロ除算）は、1つずつ別のプログラムにする
-/

namespace CmVerify.Gen

open CmVerify.Spec

/-- 検査の量 -/
inductive Level where
  /-- PRで回す少量 -/
  | quick
  /-- 定期実行で回す全量 -/
  | full
  deriving Repr, BEq, Inhabited

/-- 64ビットの線形合同法 -/
def lcgNext (s : Nat) : Nat := (s * 6364136223846793005 + 1442695040888963407) % 2 ^ 64

/-- 種から `n` 個の疑似乱数を作る -/
def randoms (seed n : Nat) : List Nat :=
  (List.range n).foldl (fun (acc, s) _ => let s' := lcgNext s; (acc ++ [s' / 2 ^ 16], s')) ([], seed + 1) |>.1

/-- 重複を除く（最初に出たものを残す） -/
def dedup [BEq α] (xs : List α) : List α :=
  xs.foldl (fun acc x => if acc.contains x then acc else acc ++ [x]) []

/-- 型の値の候補 -/
def values (t : VTy) (level : Level) (seed : Nat) : List Val :=
  match t with
  | .bool => [Val.mk' .bool 0, Val.mk' .bool 1]
  | .int it =>
    let w : Int := it.width
    let quick : List Int := [0, 1, 2, -1, 7, -7, w, it.maxVal, it.minVal]
    let more : List Int :=
      [3, w - 1, w + 1, 2 * w, -w, it.maxVal - 1, it.minVal + 1, 100, -100,
        2 ^ (it.width / 2), -(2 ^ (it.width / 2)),
        -- 0x55... と 0xAA... の並び
        (2 ^ it.width - 1) / 3, 2 * ((2 ^ it.width - 1) / 3)]
    let rnd : List Int := (randoms (seed * 31 + it.width) 6).map Int.ofNat
    let all := match level with
      | .quick => quick
      | .full => quick ++ more ++ rnd
    dedup (all.map (Val.mk' t))

/-- 期待する結果 -/
inductive Expect where
  /-- この表記で出力する -/
  | val (s : String)
  /-- 値を規定しない（この型の値であればよい） -/
  | unspec (t : VTy)
  /-- 実行時エラーで止まる -/
  | panic
  deriving Repr, BEq, Inhabited

/-- 1つの検査 -/
structure Check where
  id : Nat
  op : Op
  args : List Val
  expect : Expect
  deriving Repr, Inhabited

/-- 検査の説明（`div_int(-2147483648, -1)` の形） -/
def Check.describe (c : Check) : String :=
  s!"{c.op.fname}({", ".intercalate (c.args.map (·.format))})"

/-- 実行するプログラム -/
structure Program where
  /-- ファイル名（拡張子なし） -/
  name : String
  source : String
  checks : List Check
  /-- 実行時エラーで止まることを確かめるプログラムかどうか -/
  expectPanic : Bool
  deriving Inhabited

/-- 期待値を求める -/
def expectOf (op : Op) (args : List Val) : Expect :=
  let r := op.eval args
  if r.panic then .panic else if r.unspec then .unspec op.ret else .val r.val.format

/-- 引数の組の全て -/
def argTuples (op : Op) (level : Level) (seed : Nat) : List (List Val) :=
  match op.params with
  | [a] => (values a level seed).map fun x => [x]
  | [a, b] => (values a level seed).flatMap fun x => (values b level seed).map fun y => [x, y]
  | _ => []

/-- 変数の名前 -/
def varName (x : Val) (i : Nat) : String := s!"{x.ty.name}_{i}"

/-- 結果の出し方（`char` は数として出す） -/
def callExpr (op : Op) (vars : List String) : String :=
  let call := s!"{op.fname}({", ".intercalate vars})"
  match op.ret with
  | .int .char => s!"{call} as int"
  | _ => call

/-- 値の宣言を作り、値から変数の名前を引く表を返す -/
def declare (vals : List Val) : List String × List (Val × String) :=
  let vs := dedup vals
  let named := vs.zipIdx.map fun (x, i) => (x, varName x i)
  (named.map fun (x, n) => s!"    {x.ty.name} {n} = {x.literal};", named)

/-- 検査を並べたプログラム -/
def mkProgram (name : String) (ops : List Op) (checks : List Check) (expectPanic : Bool) : Program :=
  let (decls, table) := declare (checks.flatMap (·.args))
  let lookup := fun (x : Val) => ((table.find? (·.1 == x)).map (·.2)).getD "?"
  let lines := checks.map fun c =>
    s!"    println(\"{c.id} \{{callExpr c.op (c.args.map lookup)}}\");"
  let body := (if expectPanic then ["    println(\"0 start\");"] else []) ++ lines
  let source := "\n".intercalate (
    ["// cmverify が生成したプログラム（手で直さない）", "import std::io::println;", ""] ++
    (dedup (ops.map (·.source))) ++ ["", "int main() {"] ++ decls ++ body ++ ["    return 0;", "}", ""])
  { name, source, checks, expectPanic }

/-- 検証項目と型ごとにプログラムを作る -/
def programs (ops : List Op) (level : Level) (seed : Nat) : List Program :=
  let key := fun (op : Op) => s!"{op.item}-{(op.params.headD .bool).name}".toLower
  let keys := dedup (ops.map key)
  keys.flatMap fun k =>
    let group := ops.filter (key · == k)
    let all := group.flatMap fun op => (argTuples op level seed).map fun args => (op, args, expectOf op args)
    let normal := (all.filter fun (_, _, e) => e != .panic).zipIdx.map fun ((op, args, e), i) =>
      ({ id := i + 1, op, args, expect := e } : Check)
    -- 実行時エラーの検査は、演算ごとに1つを別のプログラムにする
    let panics := dedup ((all.filter fun (_, _, e) => e == .panic).map (·.1.fname))
    let panicProgs := panics.filterMap fun fname =>
      match all.find? fun (op, _, e) => op.fname == fname && e == .panic with
      | some (op, args, _) => some (mkProgram s!"{k}-{fname}-panic" [op] [{ id := 1, op, args, expect := .panic }] true)
      | none => none
    (if normal.isEmpty then [] else [mkProgram k group normal false]) ++ panicProgs

/-- 反例を実行で確かめるプログラム -/
def confirmProgram (name : String) (op : Op) (args : List Val) : Program :=
  let e := expectOf op args
  mkProgram name [op] [{ id := 1, op, args, expect := e }] (e == .panic)

/-- 証明に使うIRを作るためのプログラム（全ての関数を1回ずつ呼ぶ） -/
def proofModule (ops : List Op) : String :=
  let sample := fun (t : VTy) (i : Nat) => match t with
    | .bool => "true"
    | .int .char => s!"{3 + i} as char"
    | .int _ => toString (3 + i)
  let calls := ops.map fun op =>
    let args := op.params.zipIdx.map fun (t, i) => s!"({sample t i})"
    -- 引数を変数に入れずに渡す（`as` の付いたリテラルは関数の中へ畳み込まれない）
    s!"    println(\"\{{callExpr op args}}\");"
  "\n".intercalate (
    ["// cmverify が生成したプログラム（手で直さない）", "import std::io::println;", ""] ++
    ops.map (·.source) ++ ["", "int main() {"] ++ calls ++ ["    return 0;", "}", ""])

end CmVerify.Gen
