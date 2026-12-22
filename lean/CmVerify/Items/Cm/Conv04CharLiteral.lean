import CmVerify.Item
import CmVerify.Spec.Int

/-!
# CM-CONV-04 への追加: `0x80` 以上の `char` のリテラルの変換

`'\x80'` から `'\xff'` までの、値が `0x80` 以上になる `char` のリテラルを、整数の型へ変換した結果を確かめる。
元の `CM-CONV-04` は、`char` の値を整数からの変換（`128 as char`）で作っていて、リテラルの経路を通らない。

- `char` は符号なし8ビットで、整数の型への変換はゼロ拡張である（`docs/design/CANONICAL_SPEC.md` の10.8節）
- リテラルをそのまま変換する関数は、証明と実行の照合の両方で確かめる
- 変数に入れてから変換する形、実引数として渡してから変換する形、式に直接書く形を、実行の照合で確かめる
-/

namespace CmVerify.Items.Cm.Conv04CharLiteral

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

/-- 仕様での変換の結果の表記（ゼロ拡張してから、変換先の型の値として表示する） -/
def expected (l : Lit) (t : IntTy) : String :=
  Spec.Int.format t.signed (Spec.Int.cast false t.width (BitVec.ofNat 8 l.val))

/-- リテラルと変換先の型の全ての組 -/
def combos : List (Lit × IntTy) := highs.flatMap fun l => IntTy.arith.map fun t => (l, t)

/-- リテラルをそのまま変換して返す関数 -/
def litSource (l : Lit) (t : IntTy) : String :=
  s!"{t.name} lit{l.tag}_{t.name}() \{ return {l.src} as {t.name}; }"

/-- リテラルをそのまま変換する関数を呼ぶ検査 -/
def litCase (l : Lit) (t : IntTy) : ExecCase :=
  let name := s!"lit{l.tag}_{t.name}"
  { name, decls := [litSource l t], body := [s!"println(\"\{{name}()}\");"]
    expect := [Line.exact (expected l t) s!"{l.src} as {t.name}"] }

/-- リテラルをそのまま変換する関数を、証明の対象にする -/
def litProof (l : Lit) (t : IntTy) : ProofCase :=
  let name := s!"lit{l.tag}_{t.name}"
  { name
    decls := [litSource l t]
    call := s!"println(\"\{{name}()}\");"
    binders := []
    irArgs := []
    val := s!"(Spec.Int.cast false {t.width} ({l.val}#8))" }

/-- リテラルを変数に入れてから変換する検査 -/
def varCase (l : Lit) (t : IntTy) : ExecCase :=
  { name := s!"var{l.tag}_{t.name}"
    body := [s!"char k = {l.src};", s!"{t.name} r = k as {t.name};", "println(\"{r}\");"]
    expect := [Line.exact (expected l t) s!"char k = {l.src}; k as {t.name}"] }

/-- 仮引数を変換する関数 -/
def convSource (t : IntTy) : String :=
  s!"{t.name} conv_{t.name}(char c) \{ return c as {t.name}; }"

/-- リテラルを実引数として渡してから変換する検査 -/
def argCase (l : Lit) (t : IntTy) : ExecCase :=
  { name := s!"arg{l.tag}_{t.name}"
    decls := [convSource t]
    body := [s!"println(\"\{conv_{t.name}({l.src})}\");"]
    expect := [Line.exact (expected l t) s!"conv_{t.name}({l.src})"] }

/-- リテラルの変換を、式に直接書く検査 -/
def exprCase (l : Lit) (t : IntTy) : ExecCase :=
  { name := s!"expr{l.tag}_{t.name}"
    body := [s!"println(\"\{{l.src} as {t.name}}\");"]
    expect := [Line.exact (expected l t) s!"{l.src} as {t.name}"] }

def item : Item :=
  { id := "CM-CONV-04"
    minCases := 120
    proof := combos.map fun (l, t) => litProof l t
    exec := fun _ _ => [
      { name := "char-literal-fn", cases := combos.map fun (l, t) => litCase l t },
      { name := "char-literal-var", cases := combos.map fun (l, t) => varCase l t },
      { name := "char-literal-arg", cases := combos.map fun (l, t) => argCase l t },
      { name := "char-literal-expr", cases := combos.map fun (l, t) => exprCase l t } ] }

end CmVerify.Items.Cm.Conv04CharLiteral
