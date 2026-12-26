import CmVerify.Items.Cm.Flow03.Tables

/-!
# CM-FLOW-03 の枝の形

`case` の並びの表を、整数の型と、枝の中身の形に当てはめて、検査を作る。

- `give`: 枝で定数を返す（境目の値と、続いた値の全部を渡す）
- `pass`: 枝で、もう1つの仮引数を使った式を返す（全ての入力についての証明の対象にもする）
- `keep`: 枝で変数に代入して、`switch` の後で返す
- `tell`: 枝で出力する（`switch` の後の文も出力する）
- `tally`: 実行した枝の番号を、変数に1桁ずつ書き足す（続けて次の `case` を実行すると、桁が増える）
-/

namespace CmVerify.Items.Cm.Flow03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Switch

/-- `k` 番目の `case` が返す定数（枝ごとに違い、並びから計算できない値にする） -/
def code (k : Nat) : Int := ((k * k * 13 + k * 37 + 11) % 9973 : Nat)

/-- `else` が返す定数 -/
def otherCode : Int := 20000

/-- どの枝も実行しなかったときに返す定数 -/
def afterCode : Int := 30000

#guard (dedup ((List.range 700).map code)).length == 700

/-- 選ばれた枝の定数 -/
def codeOf (t : Table) (x : Int) : Int :=
  match t.pick x with
  | some k => code k
  | none => if t.other then otherCode else afterCode

/-- 枝で定数を返す関数 -/
def giveSource (ty fn : String) (text : Int → String) (t : Table) : String :=
  "\n".intercalate ([s!"int {fn}({ty} v) \{"] ++
    (switchLines "v" text t (fun k => [s!"return {code k};"]) [s!"return {otherCode};"]).map ("    " ++ ·) ++
    [s!"    return {afterCode};", "}"])

/-- 戻り値の並びを1つの数にまとめる -/
def mix (h r : Int) : Int := (h * 31 + r) % 1000003

/-- 続いた値を順に渡す範囲（始まりと個数。個数は32の倍数にする） -/
def sweepRange (t : IntTy) : Int × Nat :=
  match t with
  | .tiny => (-128, 256)
  | .utiny | .char => (0, 256)
  | _ => if t.signed then (-32, 352) else (0, 352)

/-- 続いた値の全てを渡して、32個ごとに、まとめた数を出力する文 -/
def sweepLines (t : IntTy) (fn : String) : List String :=
  let (lo, n) := sweepRange t
  let value := if lo == 0 then "i" else s!"(i - {-lo})"
  [ "int h = 7;",
    s!"for (int i = 0; i < {n}; i++) \{",
    s!"    h = (h * 31 + {fn}({value} as {t.name})) % 1000003;",
    "    if (i % 32 == 31) {",
    "        println(\"{h}\");",
    "    }",
    "}" ]

/-- 続いた値の全てを渡したときの出力 -/
def sweepExpect (t : IntTy) (tb : Table) : List Line :=
  let (lo, n) := sweepRange t
  let step := fun (acc : Int × List Line) (i : Nat) =>
    let h := mix acc.1 (codeOf tb (lo + i))
    (h, if i % 32 == 31 then acc.2 ++ [Line.exact (toString h) s!"{lo} から {lo + i} までの値をまとめた数"] else acc.2)
  ((List.range n).foldl step (7, [])).2

/-- 枝で定数を返す検査 -/
def giveCase (t : IntTy) (tb : Table) : ExecCase :=
  let fn := s!"give_{t.name}_{tb.name}"
  let ps := probes t tb
  { name := fn
    decls := [giveSource t.name fn (valueText t) tb]
    body := (ps.map fun v => s!"println(\"\{{fn}({argText t v})}\");") ++ sweepLines t fn
    expect := (ps.map fun v => Line.exact (toString (codeOf tb v)) s!"{fn}({v})") ++ sweepExpect t tb }

/-- 枝で返す式（Cmのソース、整数の値、証明の項） -/
structure Give where
  src : String
  val : Int → Int
  term : String

/-- `case` の枝の式（演算をそれぞれ別のものにして、最適化で定数の表にまとめられないようにする） -/
def gives : List Give := [
  { src := "y", val := id, term := "x1" },
  { src := "y ^ 90", val := fun y => ((y.toNat ^^^ 90 : Nat) : Int), term := "(x1 ^^^ 90#32)" },
  { src := "y & 60", val := fun y => ((y.toNat &&& 60 : Nat) : Int), term := "(x1 &&& 60#32)" },
  { src := "y | 5", val := fun y => ((y.toNat ||| 5 : Nat) : Int), term := "(x1 ||| 5#32)" } ]

/-- `else` の枝の式 -/
def giveOther : Give := { src := "~y", val := fun y => -y - 1, term := "(~~~x1)" }

/-- `switch` の後の `return` の式 -/
def giveAfter : Give := { src := "y ^ 1023", val := fun y => ((y.toNat ^^^ 1023 : Nat) : Int), term := "(x1 ^^^ 1023#32)" }

/-- `k` 番目の `case` の枝の式 -/
def giveAt (k : Nat) : Give := gives[k]?.getD giveAfter

-- 証明に使う表は、枝の式の数までの `case` を持つ
#guard IntTy.all.all fun t => (tables t).all fun tb => tb.cases.length ≤ gives.length

/-- もう1つの仮引数を使った式を返す関数 -/
def passSource (t : IntTy) (fn : String) (tb : Table) : String :=
  "\n".intercalate ([s!"int {fn}({t.name} v, int y) \{"] ++
    (switchLines "v" (valueText t) tb (fun k => [s!"return {(giveAt k).src};"]) [s!"return {giveOther.src};"]).map ("    " ++ ·) ++
    [s!"    return {giveAfter.src};", "}"])

/-- 選ばれた枝の式の値 -/
def passOf (tb : Table) (x y : Int) : Int :=
  match tb.pick x with
  | some k => (giveAt k).val y
  | none => if tb.other then giveOther.val y else giveAfter.val y

/-- もう1つの仮引数を使った式を返す検査（渡す値の組を指定する） -/
def passCaseOf (t : IntTy) (tb : Table) (name : String) (args : List (Int × Int)) : ExecCase :=
  let fn := s!"pass_{t.name}_{tb.name}"
  { name
    decls := [passSource t fn tb]
    body := args.map fun (v, y) => s!"println(\"\{{fn}({argText t v}, {y})}\");"
    expect := args.map fun (v, y) => Line.exact (toString (passOf tb v y)) s!"{fn}({v}, {y})" }

/-- もう1つの仮引数を使った式を返す検査 -/
def passCase (t : IntTy) (tb : Table) : ExecCase :=
  passCaseOf t tb s!"pass_{t.name}_{tb.name}" ((probes t tb).zipIdx.map fun (v, i) => (v, (1000 + i * 77 : Nat)))

/-- パターンを、証明の項にする -/
def patTerm (w : Nat) : Pat → String
  | .one v => s!".one {(BitVec.ofInt w v).toNat}#{w}"
  | .range lo hi => s!".range {(BitVec.ofInt w lo).toNat}#{w} {(BitVec.ofInt w hi).toNat}#{w}"

/-- 全ての入力について証明する対象 -/
def passProof (t : IntTy) (tb : Table) : ProofCase :=
  let fn := s!"pass_{t.name}_{tb.name}"
  let w := t.width
  let arms := tb.cases.zipIdx.map fun (ps, k) =>
    s!"([{", ".intercalate (ps.map (patTerm w))}], {(giveAt k).term})"
  let other := if tb.other then giveOther.term else giveAfter.term
  { name := fn
    decls := [passSource t fn tb]
    call := s!"println(\"\{{fn}({argText t 3}, 4)}\");"
    binders := [("x0", s!"BitVec {w}"), ("x1", "BitVec 32")]
    irArgs := ["x0", "x1"]
    imports := ["CmVerify.Spec.Switch"]
    val := s!"(Spec.Switch.result {t.signed} x0 {other} [{", ".intercalate arms}])"
    confirm := fun assign =>
      (counterNat assign "x0").map fun n =>
        passCaseOf t tb s!"{fn}_counter" [(toInt t (BitVec.ofNat w n), 1000)] }

/-- 変数に代入する検査 -/
def keepCase (t : IntTy) (tb : Table) : ExecCase :=
  let fn := s!"keep_{t.name}_{tb.name}"
  let ps := probes t tb
  let src := "\n".intercalate ([s!"int {fn}({t.name} v) \{", s!"    int r = {afterCode};"] ++
    (switchLines "v" (valueText t) tb (fun k => [s!"r = {code k};"]) [s!"r = {otherCode};"]).map ("    " ++ ·) ++
    ["    return r;", "}"])
  { name := fn
    decls := [src]
    body := ps.map fun v => s!"println(\"\{{fn}({argText t v})}\");"
    expect := ps.map fun v => Line.exact (toString (codeOf tb v)) s!"{fn}({v})" }

/-- 枝で出力する検査 -/
def tellCase (t : IntTy) (tb : Table) : ExecCase :=
  let fn := s!"tell_{t.name}_{tb.name}"
  let ps := probes t tb
  let src := "\n".intercalate ([s!"void {fn}({t.name} v) \{"] ++
    (switchLines "v" (valueText t) tb (fun k => [s!"println(\"arm {k}\");"]) ["println(\"other\");"]).map ("    " ++ ·) ++
    ["    println(\"after\");", "}"])
  { name := fn
    decls := [src]
    body := ps.map fun v => s!"{fn}({argText t v});"
    expect := ps.flatMap fun v =>
      (match tb.pick v with
       | some k => [Line.exact s!"arm {k}" s!"{fn}({v}) の枝"]
       | none => if tb.other then [Line.exact "other" s!"{fn}({v}) の else"] else []) ++
      [Line.exact "after" s!"{fn}({v}) の switch の後の文"] }

/-- 実行した枝の番号を書き足す検査 -/
def tallyCase (t : IntTy) (tb : Table) : ExecCase :=
  let fn := s!"tally_{t.name}_{tb.name}"
  let ps := probes t tb
  let src := "\n".intercalate ([s!"int {fn}({t.name} v) \{", "    int r = 1;"] ++
    (switchLines "v" (valueText t) tb (fun k => [s!"r = r * 10 + {k + 1};"]) ["r = r * 10 + 9;"]).map ("    " ++ ·) ++
    ["    r = r * 10;", "    return r;", "}"])
  { name := fn
    decls := [src]
    body := ps.map fun v => s!"println(\"\{{fn}({argText t v})}\");"
    expect := ps.map fun v =>
      let r : Int := match tb.pick v with
        | some k => 11 + k
        | none => if tb.other then 19 else 1
      Line.exact (toString (r * 10)) s!"{fn}({v})" }

/-- 枝の形を変える型 -/
def formTypes : List IntTy := [.int, .utiny, .ulong, .char]

/-- 枝の形を変える表 -/
def formTables : List String := ["bare", "mixed", "touch", "apart"]

/-- 全ての型と表の組 -/
def allTables : List (IntTy × Table) := IntTy.all.flatMap fun t => (tables t).map (t, ·)

/-- 整数の型の検査 -/
def typeCases : List ExecCase :=
  (allTables.map fun (t, tb) => giveCase t tb) ++ (allTables.map fun (t, tb) => passCase t tb)

/-- 枝の形を変えた検査 -/
def formCases : List ExecCase :=
  formTypes.flatMap fun t => formTables.flatMap fun n =>
    let tb := tableOf t n
    [keepCase t tb, tellCase t tb, tallyCase t tb]

/-- 証明の対象 -/
def proofs : List ProofCase := allTables.map fun (t, tb) => passProof t tb

end CmVerify.Items.Cm.Flow03
