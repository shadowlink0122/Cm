import CmVerify.Item
import CmVerify.Spec.Int

/-!
# CM-OP-05 への追加: `0x80` 以上の `char` のリテラルの比較

`'\x80'` から `'\xff'` までの、値が `0x80` 以上になる `char` のリテラルを使った比較を確かめる。
元の `CM-OP-05` は、`char` の値を整数からの変換（`128 as char`）で作っていて、リテラルの経路を通らない。

- `char` は符号なし8ビットで、比較は符号なしである（`docs/design/CANONICAL_SPEC.md` の10.8節）
- リテラルと仮引数の比較は、全ての入力についての証明と、実行の照合の両方で確かめる
- リテラルどうしの比較は、式に直接書く形と、変数に入れてから比べる形を、実行の照合で確かめる
-/

namespace CmVerify.Items.Cm.Op05CharLiteral

open CmVerify.Spec

/-- `char` のリテラル -/
structure Lit where
  /-- 名前に使う表記 -/
  tag : String
  /-- Cmのソースでの表記 -/
  src : String
  val : Nat
  deriving Inhabited

/-- 値が `0x80` 以上のリテラル -/
def highs : List Lit := [
  { tag := "80", src := "'\\x80'", val := 0x80 },
  { tag := "c8", src := "'\\xc8'", val := 0xc8 },
  { tag := "ff", src := "'\\xff'", val := 0xff } ]

/-- 比べる相手のリテラル -/
def others : List Lit := [
  { tag := "00", src := "'\\0'", val := 0 },
  { tag := "61", src := "'a'", val := 0x61 },
  { tag := "7f", src := "'\\x7f'", val := 0x7f } ] ++ highs

/-- 比較の演算子の全て -/
def ops : List CmpOp := [.eq, .ne, .lt, .le, .gt, .ge]

/-- 仕様での比較の結果（`char` は符号なしの8ビット） -/
def expected (op : CmpOp) (a b : Nat) : Bool :=
  Spec.Int.cmp op false (BitVec.ofNat 8 a) (BitVec.ofNat 8 b)

/-- 仮引数に渡す値 -/
def argValues : List Nat := [0, 1, 0x61, 0x7f, 0x80, 0x81, 0xc8, 0xfe, 0xff]

/-- リテラルと仮引数を比べる関数の名前（`left` は、リテラルを左に置く形） -/
def fname (op : CmpOp) (l : Lit) (left : Bool) : String :=
  s!"{op.name}_lit{l.tag}{if left then "_left" else ""}"

/-- リテラルと仮引数を比べる関数 -/
def source (op : CmpOp) (l : Lit) (left : Bool) : String :=
  let expr := if left then s!"{l.src} {op.symbol} a" else s!"a {op.symbol} {l.src}"
  s!"bool {fname op l left}(char a) \{ return {expr}; }"

/-- 関数の組（演算、リテラル、リテラルの位置） -/
def fnCombos : List (CmpOp × Lit × Bool) :=
  ops.flatMap fun op => highs.flatMap fun l => [(op, l, false), (op, l, true)]

/-- 関数を、決まった値の実引数で呼ぶ検査 -/
def fnCase (op : CmpOp) (l : Lit) (left : Bool) : ExecCase :=
  let name := fname op l left
  let decls := argValues.zipIdx.map fun (v, i) => s!"char c{i} = {v} as char;"
  let prints := argValues.zipIdx.map fun (_, i) => s!"println(\"\{{name}(c{i})}\");"
  let expect := argValues.map fun v =>
    let r := if left then expected op l.val v else expected op v l.val
    Line.exact (toString r) s!"{name}({v})"
  { name, decls := [source op l left], body := decls ++ prints, expect }

/-- 関数を、全ての入力について証明する対象にする -/
def fnProof (op : CmpOp) (l : Lit) (left : Bool) : ProofCase :=
  let name := fname op l left
  let (a, b) := if left then (s!"({l.val}#8)", "x0") else ("x0", s!"({l.val}#8)")
  { name
    decls := [source op l left]
    call := s!"println(\"\{{name}((3 as char))}\");"
    binders := [("x0", "BitVec 8")]
    irArgs := ["x0"]
    val := s!"(Spec.Int.ofBool 8 (Spec.Int.cmp .{op.name} false {a} {b}))" }

/-- リテラルどうしの組（少なくとも片方が `0x80` 以上） -/
def litPairs : List (Lit × Lit) :=
  highs.flatMap fun h => others.flatMap fun o =>
    if h.tag == o.tag then [(h, o)] else [(h, o), (o, h)]

/-- リテラルどうしを、式に直接書いて比べる検査 -/
def constCase (op : CmpOp) : ExecCase :=
  { name := s!"const_{op.name}"
    body := litPairs.map fun (a, b) => s!"println(\"\{{a.src} {op.symbol} {b.src}}\");"
    expect := litPairs.map fun (a, b) =>
      Line.exact (toString (expected op a.val b.val)) s!"{a.src} {op.symbol} {b.src}" }

/-- リテラルを変数に入れてから比べる検査 -/
def varCase (op : CmpOp) : ExecCase :=
  { name := s!"var_{op.name}"
    body := (others.map fun l => s!"char v{l.tag} = {l.src};") ++
      litPairs.map fun (a, b) => s!"println(\"\{v{a.tag} {op.symbol} v{b.tag}}\");"
    expect := litPairs.map fun (a, b) =>
      Line.exact (toString (expected op a.val b.val)) s!"v{a.tag} {op.symbol} v{b.tag}" }

/-- リテラルと、整数からの変換で作った同じ値を比べる検査 -/
def sameCase (l : Lit) : ExecCase :=
  { name := s!"same_{l.tag}"
    body := [s!"char lit = {l.src};", s!"char conv = {l.val} as char;"] ++
      ops.map fun op => s!"println(\"\{lit {op.symbol} conv}\");"
    expect := ops.map fun op =>
      Line.exact (toString (expected op l.val l.val)) s!"{l.src} {op.symbol} ({l.val} as char)" }

def item : Item :=
  { id := "CM-OP-05"
    minCases := 87
    proof := fnCombos.map fun (op, l, left) => fnProof op l left
    exec := fun _ _ => [
      { name := "char-literal-fn", cases := fnCombos.map fun (op, l, left) => fnCase op l left },
      { name := "char-literal-expr", cases := ops.map constCase ++ ops.map varCase ++ highs.map sameCase } ] }

end CmVerify.Items.Cm.Op05CharLiteral
