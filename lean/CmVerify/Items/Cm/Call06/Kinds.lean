import CmVerify.Items.Cm.Call06.Base
import CmVerify.Spec.Float.Cast
import CmVerify.Str

/-!
# CM-CALL-06 の引数、戻り値、フィールドの型

型ごとに、番号で決まる値の、Cmの式と出力の表記を1つの表（`Kind`）にする。

- 整数は、番号 `0` から `2` が最小値、最大値、`-1`（符号なしの型は、最大値の1つ前）で、番号 `3` からは幅の全体を使う違う値である
- 浮動小数は、丸めの入らない値にして、ビット列で出力する
- ポインタとインターフェース値は、指す先の値で出力する
- 集約の型は、中の全ての値を `/` で区切って出力する
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec

/-- 型1つ分の表 -/
structure Kind where
  /-- 検査と宣言の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- 仮引数の型の書き方 -/
  param : String := ty
  /-- 型の宣言と、出力に使う補助の宣言 -/
  uses : List String := []
  /-- 番号の値を、リテラルで書いた式 -/
  lit : Nat → String
  /-- 式を出力するときの、補間の書き方 -/
  view : String → String := hole
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  /-- 検査に使う番号 -/
  picks : List Nat := [0, 1, 3]
  deriving Inhabited

namespace Kind

/--
番号から値を作る関数の宣言。
自分を呼ぶ枝（使う番号では通らない）を持つので、最適化でインライン展開されず、値は実行時に決まる。
-/
def genDecl (k : Kind) : String :=
  block s!"{k.ty} gen_{k.tag}(int k)" (
    [s!"if (k > 999) \{ return gen_{k.tag}(k - 1000); }"] ++ (k.picks.dropLast.map fun n => s!"if (k == {n}) \{ return {k.lit n}; }") ++
    [s!"return {k.lit (k.picks.getLastD 0)};"])

/-- 型の宣言と、番号から値を作る関数 -/
def all (k : Kind) : List String := k.uses ++ [k.genDecl]

/-- 番号の値を作る呼び出し -/
def gen (k : Kind) (n : Nat) : String := s!"gen_{k.tag}({n})"

/-! ## 数値、`bool`、`char`、`string` -/

/-- 整数（番号 `3` からの値は `k * mul + base`） -/
def integer (name : String) (t : IntTy) (mul : Nat) (base : Int) : Kind :=
  let value := fun (k : Nat) => (([t.minVal, t.maxVal, if t.signed then -1 else t.maxVal - 1] : List Int)[k]?).getD ((k : Int) * mul + base)
  let lit := fun (k : Nat) =>
    let v := value k
    if name == "int" then toString v
    else if v > IntTy.long.maxVal then s!"(0x{String.ofList (Nat.toDigits 16 v.toNat)} as {name})"
    else s!"(({v}) as {name})"
  { tag := name, ty := name, lit, shown := fun k => toString (value k), picks := [0, 1, 2, 3] }

def tiny : Kind := integer "tiny" .tiny 3 (-121)
def utiny : Kind := integer "utiny" .utiny 3 197
def short : Kind := integer "short" .short 1211 (-32001)
def ushort : Kind := integer "ushort" .ushort 1211 40001
def int : Kind := integer "int" .int 77000003 (-2050000763)
def uint : Kind := integer "uint" .uint 40000037 2947000000
def long : Kind := integer "long" .long 170000000000000019 (-4500000000000002857)
def ulong : Kind := integer "ulong" .ulong 170000000000000019 9500000000000000000
def isize : Kind := integer "isize" .long 170000000000000019 (-4300000000000002857)
def usize : Kind := integer "usize" .ulong 170000000000000019 9600000000000000000

def bool : Kind := { tag := "bool", ty := "bool", lit := fun k => toString (k % 2 == 1), shown := fun k => toString (k % 2 == 1), picks := [0, 1] }

def char : Kind :=
  { tag := "char", ty := "char", lit := fun k => s!"'{Char.ofNat (97 + k % 26)}'", shown := fun k => String.singleton (Char.ofNat (97 + k % 26)) }

/-- 浮動小数の値の、`8` を分母にした分子（`float` は24ビット、`double` は53ビットに収まる） -/
def floatNum (t : Float.FloatTy) (k : Nat) : Int :=
  let v : Nat := (k + 1) * (if t.fmt == Float.binary64 then 2 ^ 46 else 2 ^ 17) + 2 * k + 1
  if !t.nonNeg && k % 2 == 1 then -(v : Int) else v

/-- 浮動小数のリテラル（小数部は3桁で、値を正確に表す） -/
def floatLit (t : Float.FloatTy) (v : Int) : String :=
  let s := (if v < 0 then "-" else "") ++ toString (v.natAbs / 8) ++ "." ++ Str.padLeft (toString (v.natAbs % 8 * 125)) 3 '0'
  if t.name == "double" then s else s!"(({s}) as {t.name})"

def floating (t : Float.FloatTy) : Kind :=
  let bits := if t.fmt == Float.binary64 then "ulong" else "uint"
  { tag := t.name, ty := t.name
    uses := [block s!"{bits} bits_of_{t.name}({t.name} v)" [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return b;"]]
    lit := fun k => floatLit t (floatNum t k), view := fun p => hole s!"bits_of_{t.name}({p})", shown := fun k => toString (Float.ofRat t.fmt (floatNum t k) 8 false) }

def float : Kind := floating .float
def double : Kind := floating .double

/-- `string` の値（空の文字列、2バイト以上の文字、長さの違う文字列） -/
def word (k : Nat) : String := if k == 0 then "" else if k == 1 then "あい" else s!"w{k * k * k}"

def text : Kind := { tag := "string", ty := "string", lit := fun k => "\"" ++ word k ++ "\"", view := fun p => "[" ++ hole p ++ "]", shown := fun k => "[" ++ word k ++ "]" }

/-! ## ポインタと関数ポインタ -/

/-- ポインタの指す先 -/
def pool : String := "int[8] kind_pool = [" ++ ", ".intercalate ((List.range 8).map fun i => toString (5000 + i * 3)) ++ "];"

def ref : Kind := { tag := "ref", ty := "int*", uses := [pool], lit := fun k => s!"&kind_pool[{k % 8}]", view := fun p => hole s!"*({p})", shown := fun k => toString (5000 + k % 8 * 3) }

def anyRef : Kind :=
  { tag := "anyref", ty := "void*", uses := [pool], lit := fun k => s!"((&kind_pool[{k % 8}]) as void*)", view := fun p => hole s!"*({p} as int*)", shown := fun k => toString (5000 + k % 8 * 3) }

/-- 関数ポインタ（戻り値の型には、別名を書く） -/
def func : Kind :=
  { tag := "func", ty := "KindFn", param := "int*(int)", uses := (List.range 4).map (fun n => block s!"int kind_fn_{n}(int v)" [s!"return v * 10 + {n};"]) ++ ["typedef KindFn = int*(int);"]
    lit := fun k => s!"kind_fn_{k % 4}", view := fun p => hole s!"{p}(9)", shown := fun k => s!"9{k % 4}" }

/-! ## 構造体 -/

/-- 中の `j` 番目に入れる値の番号 -/
def slot (k j : Nat) : Nat := k * 3 + j + 3

/-- 構造体（フィールドごとに違う番号の値を入れる） -/
def record (tag : String) (fs : List Kind) : Kind :=
  let name := "St_" ++ tag
  let each := fun (f : Kind → Nat → String) => fs.zipIdx.map fun (k, j) => f k j
  { tag, ty := name, uses := fs.flatMap (·.uses) ++ [s!"struct {name} \{ " ++ " ".intercalate (each fun k j => s!"{k.ty} m{j};") ++ " }"]
    lit := fun k => name ++ "{" ++ ", ".intercalate (each fun f j => s!"m{j}: {f.lit (slot k j)}") ++ "}"
    view := fun p => "/".intercalate (each fun f j => f.view s!"{p}.m{j}"), shown := fun k => "/".intercalate (each fun f j => f.shown (slot k j)), picks := [0, 1] }

/-- 構造体へのポインタ -/
def recordRef : Kind :=
  let r := record "target" [long, int]
  { tag := "record_ref", ty := s!"{r.ty}*", uses := r.uses ++ [s!"{r.ty}[3] kind_targets = [" ++ ", ".intercalate ([0, 1, 2].map r.lit) ++ "];"]
    lit := fun k => s!"&kind_targets[{k % 3}]", view := fun p => hole s!"{p}->m0" ++ "/" ++ hole s!"{p}->m1", shown := fun k => r.shown (k % 3), picks := [0, 1, 2] }

/-! ## 配列とスライス -/

/-- 固定長配列（要素ごとに違う番号の値を入れる） -/
def array (tag : String) (e : Kind) (n : Nat) : Kind :=
  let each := fun (f : Nat → String) => (List.range n).map f
  { tag, ty := s!"{e.ty}[{n}]", uses := e.uses, lit := fun k => "[" ++ ", ".intercalate (each fun i => e.lit (slot k i)) ++ "]"
    view := fun p => "/".intercalate (each fun i => e.view s!"{p}[{i}]"), shown := fun k => "/".intercalate (each fun i => e.shown (slot k i)), picks := [0, 1] }

/-- スライス（長さは、番号で変わる） -/
def slice (tag : String) (e : Kind) : Kind :=
  let size := fun k => 2 + k % 2
  { tag, ty := s!"{e.ty}[]", uses := e.uses, lit := fun k => "[" ++ ", ".intercalate ((List.range (size k)).map fun i => e.lit (slot k i)) ++ "]"
    view := fun p => hole s!"{p}.len()" ++ ":" ++ e.view s!"{p}[0]" ++ "/" ++ e.view s!"{p}[{p}.len() - 1]"
    shown := fun k => s!"{size k}:" ++ e.shown (slot k 0) ++ "/" ++ e.shown (slot k (size k - 1)), picks := [0, 1] }

/-! ## enumとユニオン -/

/-- 値だけのenum -/
def tone : Kind :=
  let tones := [("Do", "3"), ("Re", "10"), ("Mi", "250"), ("Fa", "70000")]
  let at' := fun k => tones.getD (k % 4) ("Do", "3")
  { tag := "tone", ty := "Tone", uses := ["enum Tone { " ++ ", ".intercalate (tones.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    lit := fun k => "Tone::" ++ (at' k).1, view := fun p => hole s!"{p} as int", shown := fun k => (at' k).2, picks := [0, 1, 2, 3] }

/-- ペイロード付きenum -/
def shape : Kind :=
  { tag := "shape", ty := "Shape"
    uses := ["enum Shape { Dot, Circle(long), Named(string) }",
      block "string show_shape(Shape s)" ["match (s) {", "    Shape::Dot => { return \"dot\"; },", "    Shape::Circle(r) => { return \"circle({r})\"; },",
        "    Shape::Named(n) => { return \"named({n})\"; },", "}", "return \"none\";"]]
    lit := fun k => match k % 3 with | 0 => "Shape::Dot" | 1 => s!"Shape::Circle({long.lit (k + 3)})" | _ => s!"Shape::Named({text.lit (k + 3)})"
    view := fun p => hole s!"show_shape({p})"
    shown := fun k => match k % 3 with | 0 => "dot" | 1 => s!"circle({long.shown (k + 3)})" | _ => s!"named({word (k + 3)})"
    picks := [0, 1, 2] }

/-- `Option<int>`（`None` は `-77` と出力する） -/
def option : Kind :=
  { tag := "option", ty := "Option<int>", lit := fun k => if k % 2 == 0 then "Option::None" else s!"Option::Some({int.lit (k + 3)})", view := fun p => hole s!"{p}.unwrap_or(-77)"
    shown := fun k => if k % 2 == 0 then "-77" else int.shown (k + 3), picks := [0, 1] }

/-- `typedef` のユニオン -/
def either : Kind :=
  { tag := "either", ty := "Either"
    uses := ["typedef Either = long | string;",
      block "string show_either(Either u)" ["if (u is long) { long v = u as long; return \"long({v})\"; }", "string t = u as string;", "return \"string({t})\";"]]
    lit := fun k => if k % 2 == 0 then s!"({long.lit (k + 3)} as Either)" else s!"({text.lit (k + 3)} as Either)"
    view := fun p => hole s!"show_either({p})", shown := fun k => if k % 2 == 0 then s!"long({long.shown (k + 3)})" else s!"string({word (k + 3)})", picks := [0, 1] }

/-! ## インターフェース -/

/-- 引数と戻り値に使う、別のインターフェースと、その実装 -/
def badgeDecls : List String := [
  "interface Badge { int code(); }", "struct Pin { int n; }", "struct Medal { long pad; int n; }", block "impl Pin for Badge" [block "int code()" ["return 7000 + self.n;"]],
  block "impl Medal for Badge" [block "int code()" ["return 8000 + self.n;"]], "Pin badge_pin = Pin{n: 11};", "Medal badge_medal = Medal{pad: -1, n: 22};",
  block "Badge badge_of(int k)" ["if (k == 0) { Pin made_pin = Pin{n: 1}; return made_pin; }", "Medal made_medal = Medal{pad: -1, n: k};", "return made_medal;"]]

/-- インターフェース値 -/
def badge : Kind :=
  { tag := "badge", ty := "Badge", uses := badgeDecls, lit := fun k => s!"badge_of({k})", view := fun p => hole s!"{p}.code()", shown := fun k => if k == 0 then "7001" else toString (8000 + k) }

/-- インターフェースへのポインタ -/
def badgeRef : Kind :=
  { tag := "badge_ref", ty := "Badge*", uses := badgeDecls, lit := fun k => if k % 2 == 0 then "&badge_pin" else "&badge_medal", view := fun p => hole s!"{p}->code()"
    shown := fun k => if k % 2 == 0 then "7011" else "8022", picks := [0, 1] }

/-! ## まとまり -/

/-- 整数、浮動小数、`bool`、`char`、`string` -/
def scalars : List Kind := [tiny, utiny, short, ushort, int, uint, long, ulong, isize, usize] ++ Float.FloatTy.all.map floating ++ [bool, char, text]

/-- ポインタ、関数ポインタ、スライス、値だけのenum -/
def references : List Kind := [ref, anyRef, func, recordRef, slice "ints" int, slice "texts" text, tone]

/-- 16バイトまでの構造体と、浮動小数だけの構造体（arm64では、レジスタで返る） -/
def single : Kind := record "single" [int]
def pair : Kind := record "pair" [long, ulong]
def floats : Kind := record "floats" [Kind.float, Kind.float, Kind.float]

/-- 16バイトを超える構造体 -/
def triple : Kind := record "triple" [long, long, long]
def mix : Kind := record "mix" [tiny, double, short, text]
def large : Kind := record "large" (List.replicate 16 long)

/-- 固定長配列をフィールドに持つ構造体 -/
def holder : Kind := record "holder" [array "" int 3, tiny]

def threeInts : Kind := array "three_ints" int 3

/-- 値で受け渡しする、2つ以上の値を持つ型 -/
def aggregates : List Kind := [record "byte" [tiny], single, pair, floats, holder, triple, mix, large, threeInts, shape, option, either]

/-- 型の全て -/
def every : List Kind := scalars ++ references ++ [badge, badgeRef] ++ aggregates

end Kind

-- 番号から決まる整数の値は、型の範囲に収まる（検査で使う番号は、`30` より小さい）
#guard [(IntTy.tiny, 3, -121), (.utiny, 3, 197), (.short, 1211, -32001), (.ushort, 1211, 40001), (.int, 77000003, -2050000763), (.uint, 40000037, 2947000000)].all fun (t, m, b) =>
  (List.range 12).all fun k => let v := ((k + 3 : Nat) : Int) * m + b; t.minVal ≤ v && v ≤ t.maxVal
-- 番号から決まる浮動小数の値は、丸めが入らずに、その型で表せる
#guard Float.FloatTy.all.all fun t => (List.range 30).all fun k => (Kind.floatNum t k).natAbs < 2 ^ (if t.fmt == Float.binary64 then 53 else 24)
-- 型の名前と検査の語は、1対1に対応する
#guard (dedup (Kind.every.map (·.tag))).length == Kind.every.length && (dedup (Kind.every.map (·.ty))).length == Kind.every.length
-- 番号ごとの表記は、使う番号の中で重ならない
#guard Kind.every.all fun k => (dedup (k.picks.map k.shown)).length == k.picks.length

end CmVerify.Items.Cm.Call06
