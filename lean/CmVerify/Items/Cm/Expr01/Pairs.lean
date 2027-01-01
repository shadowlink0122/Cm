import CmVerify.Items.Cm.Expr01.Forms

/-!
# CM-EXPR-01 の、2つの演算子を括弧なしで並べた式

- `pair_`: 二項演算子の全ての組（`a + b * c` の形）
- `front_`: 単項演算子を付けた値が、二項演算子の左にある式（`-a * b` の形）
- `back_`: 単項演算子を付けた値が、二項演算子の右にある式（`a * -b` の形）
- `stack_`: 単項演算子を重ねた式（`- -a`、`-~a` の形）
- `cast_front_`、`cast_back_`: `as` で変換した値が、二項演算子の左と右にある式（`a as long + b`、`a + b as utiny` の形）
- `cast_of_`: 単項演算子と `as` の組、`as` を続けた式（`~a as ulong` の形）
- `if_front_`: 三項演算子の条件が、二項演算子の式である形（`a < b ? c : d`）
- `if_back_`: 三項演算子の最後の枝が、二項演算子の式である形（`a ? b : c + d`）
- `if_nested_`: 三項演算子を入れ子にした形

`reject_` が付く検査は、次の式が、コンパイルエラーになることを確かめる。

- 文書の結び付きでは型が合わず、別の結び付きなら型が合う式（`a & b == c` など）
- どちらの結び付きでも型が合わない、二項演算子の組（`a < b < c`、`a + b && c` など）
-/

namespace CmVerify.Items.Cm.Expr01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant
open CmVerify.Spec.Precedence

/-- 変数の字句 -/
def var (s : String) : Tok := .atom s (.ref s)

/-- 二項演算子の字句 -/
def op (o : Infix) : Tok := .sym o.symbol

/-- 型の組の名前 -/
def lettersOf (ks : List Kind) : String := String.join (ks.map (·.letter))

/-- 字句の並びと別の読み方から、型の組ごとの式を作る -/
def formsOf (stem : String) (kindSets : List (List Kind)) (toks : List Tok) (other : Option Expr) (setup decls : List String := []) : List Form :=
  kindSets.map fun ks => { name := s!"{stem}_{lettersOf ks}", kinds := ks, toks, other, setup, decls }

/--
型の合う式と、別の結び付きでだけ型の合う式に分けて、検査にする。
どちらも無ければ、最初の式の拒否を確かめる（型の組は、演算子が求める型の組を先頭に置いて渡すので、型の合わない所は1か所になる）。
-/
def casesOf (stem : String) (fs : List Form) : List ExecCase :=
  let good := fs.filter (·.ty.isSome)
  let bad := fs.filter fun f => f.ty.isNone && f.otherTyped
  if good.isEmpty && bad.isEmpty then (fs.take 1).map refusedCase
  else (if good.isEmpty then [] else [formCase stem good]) ++ bad.map refusedCase

/-- 型の組 `first` を先頭に移す -/
def leading (first : List Kind) (sets : List (List Kind)) : List (List Kind) := first :: sets.filter (· != first)

/-- 二項演算子が求める、被演算子の型 -/
def wanted (o : Infix) : Kind := if o == .land || o == .lor then bool else int

/-- `int` と `bool` の、長さ `n` の全ての並び -/
def mixes : Nat → List (List Kind)
  | 0 => [[]]
  | n + 1 => [int, bool].flatMap fun k => (mixes n).map (k :: ·)

/-- 二項演算子の組 -/
def pairForms (o p : Infix) : List Form :=
  let (a, b, c) := (Expr.ref "a", Expr.ref "b", Expr.ref "c")
  let other := if o.level ≥ p.level then o.join a (p.join b c) else p.join (o.join a b) c
  let kinds := leading [wanted o, wanted (if o.level ≥ p.level then o else p), wanted p] (mixes 3)
  formsOf s!"pair_{o.name}_{p.name}" kinds [var "a", op o, var "b", op p, var "c"] (some other)

def pairs : List (Infix × Infix) := Infix.all.flatMap fun o => Infix.all.map fun p => (o, p)

/-- 単項演算子（名前、記号、木を作る関数） -/
def prefixes : List (String × String × (Expr → Expr)) := [("neg", "-", .un .neg), ("bnot", "~", .un .bnot), ("lnot", "!", .lnot)]

/-- 単項演算子が求める、被演算子の型 -/
def wantedBy (u : String × String × (Expr → Expr)) : Kind := if u.1 == "lnot" then bool else int

def frontForms (u : String × String × (Expr → Expr)) (o : Infix) : List Form :=
  formsOf s!"front_{u.1}_{o.name}" (leading [wantedBy u, wanted o] (mixes 2)) [.sym u.2.1, var "a", op o, var "b"] (some (u.2.2 (o.join (.ref "a") (.ref "b"))))

def backForms (u : String × String × (Expr → Expr)) (o : Infix) : List Form :=
  formsOf s!"back_{o.name}_{u.1}" (leading [wanted o, wantedBy u] (mixes 2)) [var "a", op o, .sym u.2.1, var "b"] none

/-- 名前と、型の組ごとの式の並び -/
abbrev Stems := List (String × List Form)

/-- 名前ごとに、1つの検査（と、拒否の検査）にする -/
def casesOfAll (all : Stems) : List ExecCase := all.flatMap fun (stem, fs) => casesOf stem fs

def stackStems : Stems :=
  prefixes.flatMap fun u => prefixes.map fun w =>
    (s!"stack_{u.1}_{w.1}", formsOf s!"stack_{u.1}_{w.1}" (leading [wantedBy w] (mixes 1)) [.sym u.2.1, .sym w.2.1, var "a"] none)

/-- `as` の変換先（`int` より広い型、狭い型と、`bool`） -/
def castTys : List Ty := [.int .long, .int .utiny, .bool]

def castForms (t : Ty) (o : Infix) : Stems :=
  let near := if wanted o == bool then bool else big
  let sets := fun first => leading first [[big, big], [bool, big], [big, bool], [bool, bool]]
  let (a, b) := (Expr.ref "a", Expr.ref "b")
  [ (s!"cast_front_{t.name}_{o.name}", formsOf s!"cast_front_{t.name}_{o.name}" (sets [big, near]) [var "a", .asTy t, op o, var "b"] none),
    (s!"cast_back_{o.name}_{t.name}", formsOf s!"cast_back_{o.name}_{t.name}" (sets [near, big]) [var "a", op o, var "b", .asTy t] (some (.cast t (o.join a b)))) ]

def castStems : Stems :=
  (castTys.flatMap fun t => Infix.all.flatMap fun o => castForms t o) ++
  (prefixes.flatMap fun u => [Ty.int .ulong, .int .long, .int .utiny].map fun t =>
    let stem := s!"cast_of_{u.1}_{t.name}"
    (stem, formsOf stem [[uint], [bool]] [.sym u.2.1, var "a", .asTy t] (some (u.2.2 (.cast t (.ref "a")))))) ++
  ([(Ty.int .utiny, Ty.int .long), (.int .long, .int .utiny), (.bool, .int .int), (.int .uint, .int .long)].map fun (s, t) =>
    let stem := s!"cast_of_{s.name}_{t.name}"
    (stem, formsOf stem [[big]] [var "a", .asTy s, .asTy t] (some (.cast s (.cast t (.ref "a"))))))

def ifForms (o : Infix) : Stems :=
  let (a, b, c, d) := (Expr.ref "a", Expr.ref "b", Expr.ref "c", Expr.ref "d")
  let same := [[int, int], [bool, bool]]
  [ (s!"if_front_{o.name}", formsOf s!"if_front_{o.name}" ((mixes 2).flatMap fun ks => same.map (ks ++ ·))
      [var "a", op o, var "b", .sym "?", var "c", .sym ":", var "d"] (some (o.join a (.cond b c d)))),
    (s!"if_back_{o.name}", formsOf s!"if_back_{o.name}" ((mixes 3).map (bool :: ·))
      [var "a", .sym "?", var "b", .sym ":", var "c", op o, var "d"] (some (o.join (.cond a b c) d))) ]

/-- 入れ子の三項演算子（名前、字句、別の結び付き） -/
def nestedIfs : List (String × List Kind × List Tok × Option Expr) :=
  let (a, b, c, d, e) := (Expr.ref "a", Expr.ref "b", Expr.ref "c", Expr.ref "d", Expr.ref "e")
  let ask := Tok.sym "?"
  let or := Tok.sym ":"
  [ ("last", [bool, int, bool, int, int], [var "a", ask, var "b", or, var "c", ask, var "d", or, var "e"], none),
    ("last_bool", [bool, bool, bool, bool, bool], [var "a", ask, var "b", or, var "c", ask, var "d", or, var "e"], some (.cond (.cond a b c) d e)),
    ("middle", [bool, bool, int, int, int], [var "a", ask, var "b", ask, var "c", or, var "d", or, var "e"], none),
    ("neg", [bool, int, int], [var "a", ask, .sym "-", var "b", or, .sym "~", var "c"], none),
    ("not_first", [bool, int, int], [.sym "!", var "a", ask, var "b", or, var "c"], some (.un .bnot (.cond a b c))),
    ("cast_last", [bool, big, big], [var "a", ask, var "b", .asTy (.int .utiny), or, var "c", .asTy (.int .utiny)], none) ]

def ifStems : Stems :=
  Infix.all.flatMap ifForms ++
  nestedIfs.map fun (n, ks, ts, other) => (s!"if_nested_{n}", [{ name := s!"if_nested_{n}_{lettersOf ks}", kinds := ks, toks := ts, other }])

/-- `as` の型の直後が `*` になる式（受理するかどうかを、別の検査で確かめる） -/
def castStarForm (f : Form) : Bool :=
  (f.toks.zip f.toks.tail).any fun (x, y) => match x, y with | .asTy _, .sym "*" => true | _, _ => false

def pairStems : Stems := pairs.map fun (o, p) => (s!"pair_{o.name}_{p.name}", pairForms o p)

def prefixStems : Stems :=
  prefixes.flatMap fun u => Infix.all.flatMap fun o => [(s!"front_{u.1}_{o.name}", frontForms u o), (s!"back_{o.name}_{u.1}", backForms u o)]

/-- 2つの演算子を並べた式の全て -/
def allStems : Stems := (pairStems ++ prefixStems ++ stackStems ++ castStems ++ ifStems).map fun (stem, fs) => (stem, fs.filter (!castStarForm ·))

/-- 2つの演算子を並べた式の検査の全て -/
def pairAllCases : List ExecCase := casesOfAll allStems

end CmVerify.Items.Cm.Expr01
