import CmVerify.Item
import CmVerify.Spec.Int
import CmVerify.Spec.Pointer.Test

/-!
# CM-MEM-07 の、ポインタが指す型と値

ポインタが指す型ごとに、番号（`0` 以上の自然数）で決まる値の作り方と、出力の書き方を1つの表（`Kind`）にする。

- 並びの要素には、位置から決まる番号の値を入れるので、刻みを取り違えると、違う値が出る
- 番号 `0` から `5` の整数は、型の境界の値と、上位のビットだけが違う値である
- Cmでは、番号から値を作る関数（`gen_…`）と、値を文字列にする関数（`show_…`）を型ごとに宣言する
- Leanでは、同じ番号から、リテラルの表記（`lit`）と、出力の表記（`shown`）を求める
- 浮動小数はビット列で、ポインタは指す先の値で、集約の型は全てのフィールドで出力する
-/

namespace CmVerify.Items.Cm.Mem07

open CmVerify.Gen
open CmVerify.Spec

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 指す型1つ分の表 -/
structure Kind where
  /-- 検査と補助の関数の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- 型の宣言と、`gen_…`、`show_…` が使う宣言 -/
  uses : List String := []
  /-- `gen_…` の本体（仮引数は `int k`） -/
  gen : List String
  /-- `show_…` の本体（仮引数は `v`） -/
  view : List String
  /-- 番号の値を、リテラルで書いた式 -/
  lit : Nat → String
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  /-- 添字の読み出し（`p[n]`）を、他の検査に混ぜるか（今の `cm` で誤る型は、別の検査に分ける） -/
  index : Bool := true
  deriving Inhabited

namespace Kind

/-- 番号から値を作る関数の宣言 -/
def genDecl (k : Kind) : String := "\n".intercalate ([k.ty ++ " gen_" ++ k.tag ++ "(int k) {"] ++ k.gen.map ("    " ++ ·) ++ ["}"])

/-- 値を文字列にする関数の宣言 -/
def showDecl (k : Kind) : String := "\n".intercalate (["string show_" ++ k.tag ++ "(" ++ k.ty ++ " v) {"] ++ k.view.map ("    " ++ ·) ++ ["}"])

/-- 値を作って出力するのに要る宣言 -/
def base (k : Kind) : List String := k.uses ++ [k.genDecl, k.showDecl]

/-- 値の並びを、配列リテラルにする -/
def arr (k : Kind) (ns : List Nat) : String := "[" ++ ", ".intercalate (ns.map k.lit) ++ "]"

/-- 番号 `n` の値を作る式 -/
def make (k : Kind) (n : Nat) : String := s!"gen_{k.tag}({n})"

/-- 式 `e` の値を文字列にする式 -/
def text (k : Kind) (e : String) : String := s!"show_{k.tag}({e})"

end Kind

/-! ## 整数 -/

/-- 整数の型の値の決め方（番号 `6` からの値は `k * mul + base`） -/
structure Num where
  name : String
  ty : IntTy
  mul : Nat
  base : Int
  deriving Inhabited

/-- 整数の8つの型と、`isize`、`usize` -/
def nums : List Num := [
  ⟨"tiny", .tiny, 2, -101⟩, ⟨"utiny", .utiny, 2, 1⟩, ⟨"short", .short, 211, -30001⟩, ⟨"ushort", .ushort, 211, 1001⟩,
  ⟨"int", .int, 7000003, -1750000763⟩, ⟨"uint", .uint, 4000037, 2147000000⟩,
  ⟨"long", .long, 30000000000000019, -4500000000000002857⟩, ⟨"ulong", .ulong, 30000000000000019, 9000000000000000000⟩,
  ⟨"isize", .long, 30000000000000019, -4500000000000002857⟩, ⟨"usize", .ulong, 30000000000000019, 9000000000000000000⟩]

/-- 番号 `0` から `5` の値（最小値か最上位のビットだけの値、最大値、全てのビットが1の値かその隣の値、最上位のバイトだけに1がある値に1を足した値、`0`、`1`） -/
def Num.edges (n : Num) : List Int :=
  let w := n.ty.width
  [if n.ty.signed then n.ty.minVal else 2 ^ (w - 1), n.ty.maxVal, if n.ty.signed then -1 else n.ty.maxVal - 1,
    2 ^ (w - 8) + (if w > 8 then 1 else 4), 0, 1]

/-- 番号 `k` の値 -/
def Num.value (n : Num) (k : Nat) : Int := (n.edges[k]?).getD ((k : Int) * n.mul + n.base)

def Num.kind (n : Num) : Kind :=
  let wide := if n.ty.signed then "long" else "ulong"
  let base := if n.base < 0 then s!" - ({n.base.natAbs} as {wide})" else s!" + ({n.base} as {wide})"
  { tag := n.name, ty := n.name
    gen := n.edges.zipIdx.map (fun (v, i) => s!"if (k == {i}) \{ return {v}; }") ++
      [s!"{wide} v = (k as {wide}) * ({n.mul} as {wide}){base};", if n.name == wide then "return v;" else s!"return v as {n.name};"]
    view := ["return \"{v}\";"]
    lit := fun k => toString (n.value k)
    shown := fun k => toString (n.value k) }

def int : Kind := (nums[4]!).kind
def long : Kind := (nums[6]!).kind
def tiny : Kind := (nums[0]!).kind

/-! ## `bool`、`char`、浮動小数、`string` -/

def boolValue (k : Nat) : Bool := (k * 7 + 3) % 5 < 2

def bool : Kind :=
  { tag := "bool", ty := "bool", gen := ["return ((k * 7 + 3) % 5) < 2;"], view := ["return \"{v}\";"]
    lit := fun k => toString (boolValue k), shown := fun k => toString (boolValue k) }

/-- `char` は、番号の順の英小文字にする -/
def char : Kind :=
  { tag := "char", ty := "char", gen := ["return (k % 26 + 97) as char;"], view := ["return \"{v as int}\";"]
    lit := fun k => "'" ++ String.singleton (Char.ofNat (k % 26 + 97)) ++ "'", shown := fun k => toString (k % 26 + 97) }

/-- 浮動小数の、番号 `k` の値の整数の部分（小数の部分は、いつも `0.5`。仮数部の一番下のビットまで使う） -/
def floatWhole (double : Bool) (k : Nat) : Nat := if double then 2 ^ 51 + (k + 1) * 2 ^ 44 else 2 ^ 22 + (k + 1) * 2 ^ 15

/-- 負の値にする番号かどうか（`ufloat` と `udouble` は、負の値を使わない） -/
def floatNeg (unsigned : Bool) (k : Nat) : Bool := !unsigned && k % 2 == 1

/-- 番号 `k` の値のビット列（`1.f * 2^51` か `1.f * 2^22`） -/
def floatBits (double unsigned : Bool) (k : Nat) : Nat :=
  let sign := if floatNeg unsigned k then 1 else 0
  if double then sign * 2 ^ 63 + (1023 + 51) * 2 ^ 52 + (k + 1) * 2 ^ 45 + 1
  else sign * 2 ^ 31 + (127 + 22) * 2 ^ 23 + (k + 1) * 2 ^ 16 + 1

def floatLit (double unsigned : Bool) (k : Nat) : String :=
  (if floatNeg unsigned k then "-" else "") ++ toString (floatWhole double k) ++ ".5"

#guard [0, 1, 20, 110].all fun k => floatBits true false k == ((floatWhole true k).toFloat * (if k % 2 == 1 then -1 else 1) +
  (if k % 2 == 1 then -0.5 else 0.5)).toBits.toNat
#guard [0, 1, 20, 110].all fun k => floatBits false false k == ((floatWhole false k).toFloat32 * (if k % 2 == 1 then -1 else 1) +
  (if k % 2 == 1 then -0.5 else 0.5)).toBits.toNat

def floating (name : String) (double unsigned : Bool) : Kind :=
  let bits := if double then "ulong" else "uint"
  let step := if double then 2 ^ 44 else 2 ^ 15
  { tag := name, ty := name
    gen := [s!"double v = {if double then 2 ^ 51 else 2 ^ 22}.5 + ((k + 1) as double) * {step}.0;"] ++
      (if unsigned then [] else ["if (k % 2 == 1) { v = 0.0 - v; }"]) ++
      [if name == "double" then "return v;" else s!"return v as {name};"]
    view := [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return \"{b}\";"]
    lit := floatLit double unsigned, shown := fun k => toString (floatBits double unsigned k) }

/-- `string` の値（空の文字列、2バイト以上の文字、長さの違う文字列） -/
def word (k : Nat) : String := if k == 0 then "" else if k % 5 == 1 then s!"あ{k}" else s!"w{k * k * k}"

def text : Kind :=
  { tag := "string", ty := "string"
    gen := ["if (k == 0) { return \"\"; }", "if (k % 5 == 1) { return \"あ{k}\"; }", "return \"w{k * k * k}\";"]
    view := ["return \"[{v}]\";"]
    lit := fun k => "\"" ++ word k ++ "\"", shown := fun k => "[" ++ word k ++ "]" }

/-! ## ポインタ -/

/-- `int` のポインタの指す先（番号ごとに違う要素を指す） -/
def pool : String := "int[128] pool = [" ++ ", ".intercalate ((List.range 128).map fun i => toString (5000 + i * 3)) ++ "];"

def ref : Kind :=
  { tag := "ref", ty := "int*", uses := ["typedef IntRef = int*;", pool]
    gen := ["return &pool[k];"], view := ["int n = *v;", "return \"{n}\";"]
    lit := fun k => s!"&pool[{k}]", shown := fun k => toString (5000 + k * 3) }

def anyRef : Kind :=
  { tag := "anyref", ty := "void*", uses := [pool]
    gen := ["return (&pool[k]) as void*;"], view := ["int* p = v as int*;", "int n = *p;", "return \"{n}\";"]
    lit := fun k => s!"(&pool[{k}]) as void*", shown := fun k => toString (5000 + k * 3) }

/-! ## 構造体 -/

/-- フィールドの型と名前（型は、上で定めた型か、先に並べた構造体） -/
abbrev Fields := List (Kind × String)

/-- 構造体の型（`j` 番目のフィールドは、番号に `11 * j` を足した値にする） -/
def record (tag name : String) (fs : Fields) : Kind :=
  let nf := fs.zipIdx
  { tag, ty := name
    uses := fs.flatMap (·.1.base) ++
      [s!"struct {name} \{ " ++ " ".intercalate (fs.map fun (k, f) => s!"{k.ty} {f};") ++ " }"]
    gen := [s!"return {name}\{" ++ ", ".intercalate (nf.map fun ((k, f), j) => s!"{f}: gen_{k.tag}(k + {11 * j})") ++ "};"]
    view := ["string s = \"(\";"] ++ fs.map (fun (k, f) => s!"s = s + show_{k.tag}(v.{f}) + \",\";") ++ ["return s + \")\";"]
    lit := fun i => name ++ "{" ++ ", ".intercalate (nf.map fun ((k, f), j) => s!"{f}: {k.lit (i + 11 * j)}") ++ "}"
    shown := fun i => "(" ++ String.join (nf.map fun ((k, _), j) => k.shown (i + 11 * j) ++ ",") ++ ")" }

def duo : Kind := record "duo" "Duo" [(int, "x"), (bool, "y")]
/-- 12バイトの構造体 -/
def tri : Kind := record "tri" "Tri" [(int, "a"), (int, "b"), (int, "c")]
def wide : Kind := record "wide" "Wide" [(long, "a"), (long, "b")]
/-- 24バイトの構造体 -/
def vast : Kind := record "vast" "Vast" [(long, "p"), (tiny, "q"), (long, "r")]
/-- 3バイトの構造体 -/
def rgb : Kind := record "rgb" "Rgb" [((nums[1]!).kind, "r"), (tiny, "g"), (char, "b")]
/-- 詰め物の入る構造体（40バイト） -/
def mixed : Kind := record "mixed" "Mixed" [(tiny, "a"), (long, "b"), ((nums[2]!).kind, "c"), (floating "double" true false, "d"), (tiny, "e")]
def named : Kind := record "named" "Named" [(text, "name"), (int, "age")]
/-- 入れ子の構造体 -/
def nest : Kind := record "nest" "Nest" [(tiny, "head"), (wide, "body"), (named, "tail"), (rgb, "color")]

/-- 固定長配列とスライスのフィールドを持つ構造体 -/
def bundle : Kind :=
  { tag := "bundle", ty := "Bundle", uses := ["struct Bundle { short k; int[3] cells; int[] more; tiny t; }"]
    gen := ["int[] m = [k, k * 100000];", "return Bundle{k: k as short, cells: [k + 1, k + 2, k * 7000000], more: m, t: (0 - k) as tiny};"]
    view := ["return \"({v.k},{v.cells[0]},{v.cells[1]},{v.cells[2]},{v.more.len()},{v.more[0]},{v.more[1]},{v.t})\";"]
    lit := fun k => s!"Bundle\{k: {k}, cells: [{k + 1}, {k + 2}, {k * 7000000}], more: [{k}, {k * 100000}], t: -{k}}"
    shown := fun k => s!"({k},{k + 1},{k + 2},{k * 7000000},2,{k},{k * 100000},{-(k : Int)})"
  }

/-- `int**`（ポインタの表の要素を指す） -/
def refRef : Kind :=
  { tag := "refref", ty := "int**"
    uses := ["typedef IntRef = int*;", pool, "IntRef[32] refs = [" ++ ", ".intercalate ((List.range 32).map fun i => s!"&pool[{31 - i}]") ++ "];"]
    gen := ["return &refs[k];"], view := ["int n = **v;", "return \"{n}\";"]
    lit := fun k => s!"&refs[{k}]", shown := fun k => toString (5000 + (31 - k) * 3) }

/-- 構造体へのポインタ（ローカル変数に書けるように、別名で書く） -/
def recRef : Kind :=
  { tag := "recref", ty := "WideRef", uses := wide.base ++ ["typedef WideRef = Wide*;", "Wide[8] wides = " ++ wide.arr (List.range 8) ++ ";"]
    gen := ["return &wides[k % 8];"], view := ["return show_wide(*v);"]
    lit := fun k => s!"&wides[{k % 8}]", shown := fun k => wide.shown (k % 8) }

/-- `cstring` -/
def cstr : Kind :=
  let words := ["ant", "bee", "cat", "dog", "emu", "fox", "gnu"]
  { tag := "cstring", ty := "cstring"
    gen := words.zipIdx.map (fun (w, i) => s!"if (k % 7 == {i}) \{ return \"{w}\"; }") ++ ["return \"?\";"]
    view := ["string s = v as string;", "return s;"]
    lit := fun k => "\"" ++ words.getD (k % 7) "" ++ "\"", shown := fun k => words.getD (k % 7) "" }

/-! ## ジェネリック構造体、配列、スライス -/

/-- ジェネリック構造体（フィールドの大きさが違う特殊化） -/
def pair : Kind :=
  { tag := "pair", ty := "Pair<tiny, long>", uses := tiny.base ++ long.base ++ ["struct Pair<A, B> { A first; B second; }"]
    gen := ["Pair<tiny, long> v;", "v.first = gen_tiny(k);", "v.second = gen_long(k + 11);", "return v;"]
    view := ["return show_tiny(v.first) + \"/\" + show_long(v.second);"]
    lit := fun k => s!"gen_pair({k})", shown := fun k => tiny.shown k ++ "/" ++ long.shown (k + 11) }

/-- 固定長配列（12バイト） -/
def row : Kind :=
  { tag := "row", ty := "int[3]", uses := int.base
    gen := ["int[3] v = [gen_int(k), gen_int(k + 11), gen_int(k + 22)];", "return v;"]
    view := ["return \"[{v[0]},{v[1]},{v[2]}]\";"]
    lit := fun k => int.arr [k, k + 11, k + 22]
    shown := fun k => "[" ++ ",".intercalate ([k, k + 11, k + 22].map int.shown) ++ "]", index := false }

/-- 2次元の固定長配列（12バイト） -/
def grid : Kind :=
  let short := (nums[2]!).kind
  { tag := "grid", ty := "short[3][2]", uses := short.base
    gen := ["short[3][2] v;", "for (int i = 0; i < 2; i++) { for (int j = 0; j < 3; j++) { v[i][j] = gen_short(k + i * 7 + j); } }", "return v;"]
    view := ["return \"[{v[0][0]},{v[0][1]},{v[0][2]},{v[1][0]},{v[1][1]},{v[1][2]}]\";"]
    lit := fun k => "[" ++ short.arr [k, k + 1, k + 2] ++ ", " ++ short.arr [k + 7, k + 8, k + 9] ++ "]"
    shown := fun k => "[" ++ ",".intercalate ([k, k + 1, k + 2, k + 7, k + 8, k + 9].map short.shown) ++ "]", index := false }

/-- スライス（長さは、番号で変わる） -/
def list : Kind :=
  { tag := "list", ty := "long[]", uses := long.base
    gen := ["long[] v = [];", "for (int i = 0; i <= k % 3; i++) { v.push(gen_long(k + i)); }", "return v;"]
    view := ["string s = \"{v.len()}:\";", "for (int i = 0; i < v.len(); i++) { s = s + show_long(v[i]) + \",\"; }", "return s;"]
    lit := fun k => s!"gen_list({k})"
    shown := fun k => s!"{k % 3 + 1}:" ++ String.join ((List.range (k % 3 + 1)).map fun i => long.shown (k + i) ++ ","), index := false }

/-! ## enum、ユニオン、別名 -/

/-- 値だけのenum -/
def tones : List (String × Int) := [("Do", 3), ("Re", -10), ("Mi", 70000), ("Fa", 2000000000), ("So", 200)]

def tone : Kind :=
  { tag := "tone", ty := "Tone"
    uses := ["enum Tone { " ++ ", ".intercalate (tones.map fun (n, v) => s!"{n} = {v}") ++ " }"]
    gen := tones.zipIdx.map (fun ((n, _), i) => s!"if (k % 5 == {i}) \{ return Tone::{n}; }") ++ ["return Tone::Do;"]
    view := ["return \"{v as int}\";"]
    lit := fun k => "Tone::" ++ (tones.getD (k % 5) ("", 0)).1, shown := fun k => toString (tones.getD (k % 5) ("", 0)).2 }

/-- ペイロードが4バイトのenum -/
def opt : Kind :=
  { tag := "opt", ty := "Opt", uses := int.base ++ ["enum Opt { None, Some(int) }"]
    gen := ["if (k % 3 == 1) { return Opt::None; }", "int n = gen_int(k);", "return Opt::Some(n);"]
    view := ["match (v) {", "    Opt::None => { return \"none\"; }", "    Opt::Some(n) => { return \"some:{n}\"; }", "}", "return \"?\";"]
    lit := fun k => if k % 3 == 1 then "Opt::None" else s!"Opt::Some({int.lit k})"
    shown := fun k => if k % 3 == 1 then "none" else s!"some:{int.shown k}" }

/-- 大きさの違うペイロード（無し、`long`、`string`、16バイトの構造体、スライスを持つ構造体）を持つenum -/
def cmd : Kind :=
  let arms := [("Stop", none), ("Num", some long), ("Say", some text), ("Both", some wide), ("Pack", some bundle)]
  let at' := fun (k : Nat) => arms.getD (k % 5) ("", none)
  { tag := "cmd", ty := "Cmd"
    uses := long.base ++ text.base ++ wide.base ++ bundle.base ++
      ["enum Cmd { " ++ ", ".intercalate (arms.map fun (n, p) => n ++ (p.map fun q => s!"({q.ty})").getD "") ++ " }"]
    gen := arms.zipIdx.map (fun ((n, p), i) =>
        match p with
        | none => s!"if (k % 5 == {i}) \{ return Cmd::{n}; }"
        | some q => s!"if (k % 5 == {i}) \{ {q.ty} p{i} = gen_{q.tag}(k); return Cmd::{n}(p{i}); }") ++ ["return Cmd::Stop;"]
    view := ["match (v) {"] ++ arms.map (fun (n, p) =>
        match p with
        | none => s!"    Cmd::{n} => \{ return \"{n}\"; }"
        | some q => s!"    Cmd::{n}(x) => \{ return \"{n}:\" + show_{q.tag}(x); }") ++ ["}", "return \"?\";"]
    lit := fun k => match at' k with
      | (n, none) => s!"Cmd::{n}"
      | (n, some q) => s!"Cmd::{n}({q.lit k})"
    shown := fun k => match at' k with
      | (n, none) => n
      | (n, some q) => s!"{n}:{q.shown k}" }

/-- `typedef` のユニオン（変種の型の値から、番号の順に選ぶ） -/
def union (tag name : String) (vs : List Kind) : Kind :=
  let n := vs.length
  let at' := fun (k : Nat) => vs.getD (k % n) int
  { tag, ty := name, uses := vs.flatMap (·.base) ++ [s!"typedef {name} = " ++ " | ".intercalate (vs.map (·.ty)) ++ ";"]
    gen := vs.zipIdx.map (fun (q, i) => s!"if (k % {n} == {i}) \{ {q.ty} p{i} = gen_{q.tag}(k); return p{i} as {name}; }") ++
      [s!"{int.ty} z = 0;", s!"return z as {name};"]
    view := vs.zipIdx.map (fun (q, i) => s!"if (v is {q.ty}) \{ {q.ty} p{i} = v as {q.ty}; return \"{q.tag}:\" + show_{q.tag}(p{i}); }") ++
      ["return \"?\";"]
    lit := fun k => s!"({(at' k).lit k} as {(at' k).ty}) as {name}"
    shown := fun k => s!"{(at' k).tag}:{(at' k).shown k}" }

/-- チュートリアルの例の形（`int | string`） -/
def value : Kind := union "value" "Value" [int, text]
/-- 組み込みのジェネリックenum -/
def maybe : Kind :=
  { tag := "maybe", ty := "Option<int>", uses := int.base
    gen := ["if (k % 3 == 1) { return Option::None; }", "int n = gen_int(k);", "return Option::Some(n);"]
    view := ["match (v) {", "    Option::None => { return \"none\"; }", "    Option::Some(n) => { return \"some:{n}\"; }", "}", "return \"?\";"]
    lit := fun k => if k % 3 == 1 then "Option::None" else s!"Option::Some({int.lit k})"
    shown := fun k => if k % 3 == 1 then "none" else s!"some:{int.shown k}" }

/-- `long` の別名 -/
def alias : Kind := { long with tag := "alias", ty := "Id", uses := ["typedef Id = long;"] }

/-- 指す型の全て -/
def kinds : List Kind :=
  nums.map Num.kind ++ [bool, char, floating "float" false false, floating "ufloat" false true, floating "double" true false,
    floating "udouble" true true, text, cstr, ref, anyRef, refRef, recRef, duo, tri, wide, vast, rgb, mixed, named, nest, bundle, pair,
    tone, opt, cmd, maybe, value, alias, row, grid, list]

-- 型の名前から作る語は重ならない
#guard (dedup (kinds.map (·.tag))).length == kinds.length
-- 整数の値は、使う番号の範囲で、型の範囲に入る
#guard nums.all fun n => (List.range 80).all fun k => n.ty.minVal ≤ n.value k && n.value k ≤ n.ty.maxVal
-- 続く番号の値は、`bool` の他は違う（隣の要素との取り違えが見える）
#guard kinds.all fun q => q.tag == "bool" || (List.range 27).all fun k => q.shown k != q.shown (k + 1)
-- 浮動小数のリテラルは、続く番号で、先頭の6桁が違う（近い値のリテラルをまとめる最適化に当たらない）
#guard [true, false].all fun d => (List.range 30).all fun k =>
  String.ofList ((floatLit d true k).toList.take 6) != String.ofList ((floatLit d true (k + 1)).toList.take 6)
#guard long.lit 0 == "-9223372036854775808" && int.shown 3 == "16777217" && tiny.shown 6 == "-89"
#guard duo.shown 1 == "(2147483647,false,)" && value.shown 0 == "int:-2147483648"

end CmVerify.Items.Cm.Mem07
