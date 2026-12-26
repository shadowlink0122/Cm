import CmVerify.Items.Cm.Gen06.Fields

/-!
# CM-GEN-06 の、擬似乱数で作る構造体の検査

検査ごとに、1個から8個のフィールドを持つ構造体を作り、対応する全てのインターフェースを自動実装する。

- フィールドの型は、`Fields.lean` の表から選ぶ（検査の番号で、選ぶ型の範囲を変えて、どのインターフェースも使われるようにする）
- 値は2つ作り、2つ目は、途中のフィールドまでを1つ目と同じにする（辞書式の順序が、いろいろな位置で決まる）
- 浮動小数を含む構造体は、文字列にする検査をしない（桁の規則が無い）
-/

namespace CmVerify.Items.Cm.Gen06

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec
open CmVerify.Spec.Derive (Trait FieldTy Value derivable)

namespace Random

/-- 選ぶ型の範囲（全て、順序のある型、ハッシュのできる型、文字列にできる型） -/
def pools : List (List Field) :=
  let usable := ordered ++ unordered.filter (fun f => !["levels", "inners", "slice_level", "slice_inner"].contains f.tag) ++ combined.filter (fun f => ["cell_int", "cell_long", "cell_inner"].contains f.tag)
  [usable, usable.filter (·.supports .ord), usable.filter (·.supports .hash), usable.filter fun f => f.supports .debug && f.row != .real]

/-- 型 `f` の値を1つ選ぶ（整数は、表の値のほかに、乱数の値も使う） -/
def pick (f : Field) (r s : Nat) : String × Value :=
  match f.values.head? with
  | some (_, .int t _) =>
    if f.tag == "char" then (let c := 33 + s % 90; let c := if c == 34 || c == 39 || c == 92 || c == 123 || c == 125 then 65 else c; (s!"({c} as char)", .int .char c))
    else if r % 3 == 0 then f.values.getD (s % f.values.length) default
    else let v := (if t.signed then (BitVec.ofNat t.width s).toInt else ((BitVec.ofNat t.width s).toNat : Int)); (intSource f.ty v, .int t v)
  | _ => f.values.getD (s % f.values.length) default

def oneCase (n : Nat) (seed : Nat) : ExecCase :=
  let rs := randoms (seed * 1000003 + n * 7919) 64
  let r := fun (i : Nat) => rs.getD i 0
  let pool := pools.getD (n % pools.length) []
  let count := 1 + r 0 % 8
  let fs := (List.range count).map fun (i : Nat) => pool.getD (r (i + 1) % pool.length) default
  let same := r 9 % (count + 1)
  let xs := fs.zipIdx.map fun (f, i) => pick f (r (10 + 2 * i)) (r (11 + 2 * i))
  let ys := fs.zipIdx.map fun (f, i) => if i < same then xs.getD i default else pick f (r (30 + 2 * i)) (r (31 + 2 * i))
  let labels := (List.range count).map fun (i : Nat) => s!"f{i}"
  let name := s!"Rand_{n}"
  let ts := [Trait.eq, .ord, .hash, .debug, .display].filter fun t => fs.all (·.supports t) && (![Trait.debug, .display].contains t || fs.all (·.row != .real))
  let decl := derived ts ++ s!"struct {name} \{ " ++ " ".intercalate ((fs.zip labels).map fun (f, l) => s!"{f.ty} {l};") ++ " }"
  let sets := fun (vs : List (String × Value)) => (labels.zip vs).map fun (l, (e, _)) => s!"r.{l} = {e};"
  let make := fn s!"{name} rand_{n}(int k)" ([s!"if (k > 999) \{ return rand_{n}(k - 1000); }", s!"{name} r;"] ++ (fn "if (k == 0)" (sets xs)).splitOn "\n" ++ (fn "if (k == 1)" (sets ys)).splitOn "\n" ++ ["return r;"])
  let (a, b) := (Value.record name labels (xs.map (·.2)), Value.record name labels (ys.map (·.2)))
  let compare := fun (ops : List CmpOp) => let qs := ops.flatMap fun op => [("x", "y", op, a, b), ("y", "x", op, b, a), ("x", "z", op, a, a)]
    (say (" ".intercalate (qs.map fun (l, m, op, _, _) => hole s!"{l} {op.symbol} {m}")), " ".intercalate (qs.map fun (_, _, op, u, v) => verdict (Derive.cmp op u v)))
  let rows : List (String × String) := ts.flatMap fun t =>
    match t with
    | .eq => [compare [.eq, .ne]]
    | .ord => [compare [.lt, .le], compare [.gt, .ge]]
    | .hash => [(say "{x.hash()} {y.hash()}", " ".intercalate ([a, b].map fun v => ((Derive.hash v).map fun h => toString h.toInt).getD "?"))]
    | .debug => [("println(x.debug());", (Derive.debug a).getD "?"), ("println(y.debug());", (Derive.debug b).getD "?")]
    | .display => [("println(x.toString());", (Derive.display a).getD "?"), ("println(y.toString());", (Derive.display b).getD "?")]
    | .clone => []
  written s!"random_{n}" (dedup (fs.flatMap (·.uses)) ++ [decl, make]) ([s!"{name} x = rand_{n}(0);", s!"{name} y = rand_{n}(1);", s!"{name} z = rand_{n}(0);"] ++ rows.map (·.1)) (rows.map (·.2))

def cases (count seed : Nat) : List ExecCase := (List.range count).map fun (n : Nat) => oneCase n seed

end Random

end CmVerify.Items.Cm.Gen06
