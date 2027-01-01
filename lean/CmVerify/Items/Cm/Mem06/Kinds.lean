import CmVerify.Item
import CmVerify.Spec.Int
import CmVerify.Spec.Nested.Test

/-!
# CM-MEM-06 の内側の要素の型と、入れ子の形

- 要素の型ごとに、番号（`0` 以上の自然数）で決まる値の作り方と、出力の書き方を1つの表（`Kind`）にする
  - 要素には、位置から決まる番号の値を入れるので、行や位置を取り違えると、違う値が出る
  - 番号 `0` から `3` の整数は、型の境界の値である
- 入れ子の形は、型の段の並び（`Spec.Nested.Level` の並び。外側から数える）で表し、Cmの型の表記と、全体を1行の文字列にする関数を作る
-/

namespace CmVerify.Items.Cm.Mem06

open CmVerify.Gen (dedup)
open CmVerify.Spec
open CmVerify.Spec.Nested (Level Tree)

/-- 要素の型1つ分の表 -/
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
  deriving Inhabited

/-- 番号から値を作る関数と、値を文字列にする関数を含む、要素の型の宣言 -/
def Kind.base (k : Kind) : List String := k.uses ++ [
  "\n".intercalate ([k.ty ++ " gen_" ++ k.tag ++ "(int k) {"] ++ k.gen.map ("    " ++ ·) ++ ["}"]),
  "\n".intercalate (["string show_" ++ k.tag ++ "(" ++ k.ty ++ " v) {"] ++ k.view.map ("    " ++ ·) ++ ["}"])]

/-! ## 要素の型 -/

/-- 整数の型の値の決め方（番号 `4` からの値は `k * mul + base`） -/
structure Num where
  name : String
  ty : IntTy
  mul : Nat
  base : Int
  deriving Inhabited

def nums : List Num := [
  ⟨"tiny", .tiny, 3, -120⟩, ⟨"utiny", .utiny, 3, 100⟩, ⟨"short", .short, 211, -30001⟩, ⟨"ushort", .ushort, 211, 40001⟩,
  ⟨"int", .int, 7000003, -1750000763⟩, ⟨"uint", .uint, 4000037, 3000000000⟩,
  ⟨"long", .long, 30000000000000019, -4500000000000002857⟩, ⟨"ulong", .ulong, 30000000000000019, 10000000000000000000⟩]

/-- 番号 `k` の値（番号 `0` から `3` は、最小値、最大値、最上位のバイトだけに1がある値に1を足した値、符号付きは `-1` で符号なしは `0`） -/
def Num.value (n : Num) (k : Nat) : Int :=
  [n.ty.minVal, n.ty.maxVal, 2 ^ (n.ty.width - 8) + 1, if n.ty.signed then -1 else 5].getD k ((k : Int) * n.mul + n.base)

def Num.kind (n : Num) : Kind :=
  let wide := if n.ty.signed then "long" else "ulong"
  let base := if n.base < 0 then s!" - ({n.base.natAbs} as {wide})" else s!" + ({n.base} as {wide})"
  { tag := n.name, ty := n.name
    gen := (List.range 4).map (fun i => s!"if (k == {i}) \{ return {n.value i}; }") ++
      [s!"{wide} v = (k as {wide}) * ({n.mul} as {wide}){base};", if n.name == wide then "return v;" else s!"return v as {n.name};"]
    view := ["return \"{v}\";"]
    lit := fun k => toString (n.value k), shown := fun k => toString (n.value k) }

def tiny : Kind := (nums[0]!).kind
def int : Kind := (nums[4]!).kind
def long : Kind := (nums[6]!).kind

def boolValue (k : Nat) : Bool := (k * 7 + 3) % 5 < 2

def bool : Kind :=
  { tag := "bool", ty := "bool", gen := ["return ((k * 7 + 3) % 5) < 2;"], view := ["return \"{v}\";"]
    lit := fun k => toString (boolValue k), shown := fun k => toString (boolValue k) }

/-- `char` は、番号に `60` を足した文字コードにする（使う番号は `60` より小さいので、ASCIIの範囲に入る） -/
def char : Kind :=
  { tag := "char", ty := "char", gen := ["return (k + 60) as char;"], view := ["return \"{v as int}\";"]
    lit := fun k => if k == 32 then "'\\\\'" else "'" ++ String.singleton (Char.ofNat (k + 60)) ++ "'", shown := fun k => toString (k + 60) }

/-- 浮動小数の、番号 `k` のビット列（値は、`float` が `2^22 + (k + 1) * 2^15 + 0.5`、`double` が `2^51 + (k + 1) * 2^44 + 0.5`） -/
def floatBits (double : Bool) (k : Nat) : Nat :=
  if double then (1023 + 51) * 2 ^ 52 + (k + 1) * 2 ^ 45 + 1 else (127 + 22) * 2 ^ 23 + (k + 1) * 2 ^ 16 + 1

def floating (name : String) (double : Bool) : Kind :=
  let bits := if double then "ulong" else "uint"
  let whole := fun k => if double then 2 ^ 51 + (k + 1) * 2 ^ 44 else 2 ^ 22 + (k + 1) * 2 ^ 15
  { tag := name, ty := name
    gen := [s!"double v = {if double then 2 ^ 51 else 2 ^ 22}.5 + ((k + 1) as double) * {if double then 2 ^ 44 else 2 ^ 15}.0;",
      if double then "return v;" else "return v as float;"]
    view := [s!"{bits}* p = (&v) as {bits}*;", s!"{bits} b = *p;", "return \"{b}\";"]
    lit := fun k => s!"{whole k}.5", shown := fun k => toString (floatBits double k) }

#guard [0, 1, 20, 59].all fun k => floatBits true k == ((2 ^ 51 + (k + 1) * 2 ^ 44).toFloat + 0.5).toBits.toNat
#guard [0, 1, 20, 59].all fun k => floatBits false k == ((2 ^ 22 + (k + 1) * 2 ^ 15).toFloat32 + 0.5).toBits.toNat

/-- `string` の値（空の文字列、2バイト以上の文字、長さの違う文字列） -/
def word (k : Nat) : String := if k == 0 then "" else if k % 5 == 1 then s!"あ{k}" else s!"w{k * k * k}"

def text : Kind :=
  { tag := "string", ty := "string"
    gen := ["if (k == 0) { return \"\"; }", "if (k % 5 == 1) { return \"あ{k}\"; }", "return \"w{k * k * k}\";"]
    view := ["return \"'{v}'\";"], lit := fun k => "\"" ++ word k ++ "\"", shown := fun k => "'" ++ word k ++ "'" }

/-- `int` のポインタ（番号ごとに違う要素を指し、指す先の値を出力する） -/
def ref : Kind :=
  { tag := "ref", ty := "int*", uses := ["int[64] pool = [" ++ ", ".intercalate ((List.range 64).map fun i => toString (5000 + i * 3)) ++ "];"]
    gen := ["return &pool[k];"], view := ["int n = *v;", "return \"{n}\";"]
    lit := fun k => s!"&pool[{k}]", shown := fun k => toString (5000 + k * 3) }

/-- 構造体の型（フィールドは、同じ番号の値にする） -/
def record (tag name : String) (fs : List (Kind × String)) : Kind :=
  { tag, ty := name
    uses := fs.flatMap (·.1.base) ++ [s!"struct {name} \{ " ++ " ".intercalate (fs.map fun (k, f) => s!"{k.ty} {f};") ++ " }"]
    gen := [s!"return {name}\{" ++ ", ".intercalate (fs.map fun (k, f) => s!"{f}: gen_{k.tag}(k)") ++ "};"]
    view := ["string s = \"(\";"] ++ fs.map (fun (k, f) => s!"s = s + show_{k.tag}(v.{f}) + \"/\";") ++ ["return s + \")\";"]
    lit := fun i => name ++ "{" ++ ", ".intercalate (fs.map fun (k, f) => s!"{f}: {k.lit i}") ++ "}"
    shown := fun i => "(" ++ String.join (fs.map fun (k, _) => k.shown i ++ "/") ++ ")" }

/-- 3バイトの構造体 -/
def rgb : Kind := record "rgb" "Rgb" [((nums[1]!).kind, "r"), (tiny, "g"), (char, "b")]
/-- 詰め物と `string` の入る構造体（32バイト） -/
def mixed : Kind := record "mixed" "Mixed" [(tiny, "a"), (long, "b"), (text, "c"), ((nums[2]!).kind, "d")]

/-- ペイロード付きenum（使う値の構造体は、`gen_…` の中で作る） -/
def opt : Kind :=
  { tag := "opt", ty := "Opt", uses := long.base ++ ["enum Opt { None, Some(long) }"]
    gen := ["if (k % 3 == 1) { return Opt::None; }", "long n = gen_long(k);", "return Opt::Some(n);"]
    view := ["match (v) {", "    Opt::None => { return \"none\"; }", "    Opt::Some(n) => { return \"some:{n}\"; }", "}", "return \"?\";"]
    lit := fun k => if k % 3 == 1 then "Opt::None" else s!"Opt::Some(gen_long({k}))"
    shown := fun k => if k % 3 == 1 then "none" else s!"some:{long.shown k}" }

/-- `typedef` のユニオン（`int | string`） -/
def value : Kind :=
  { tag := "value", ty := "Value", uses := int.base ++ text.base ++ ["typedef Value = int | string;"]
    gen := ["if (k % 2 == 0) { int p = gen_int(k); return p as Value; }", "string q = gen_string(k);", "return q as Value;"]
    view := ["if (v is int) { int p = v as int; return \"i:{p}\"; }", "string q = v as string;", "return \"s:{q}\";"]
    lit := fun k => if k % 2 == 0 then s!"gen_int({k}) as Value" else s!"\"{word k}\" as Value"
    shown := fun k => if k % 2 == 0 then s!"i:{int.shown k}" else s!"s:{word k}" }

/-- 全ての要素の型 -/
def kinds : List Kind := nums.map Num.kind ++ [bool, char, floating "float" false, floating "double" true, text, ref, rgb, mixed, opt, value]

-- 整数の値は、使う番号の範囲で、型の範囲に入る
#guard nums.all fun n => (List.range 50).all fun k => n.ty.minVal ≤ n.value k && n.value k ≤ n.ty.maxVal
-- 続く番号の値は、`bool` の他は違う
#guard kinds.all fun q => q.tag == "bool" || (List.range 49).all fun k => q.shown k != q.shown (k + 1)

/-! ## 入れ子の形 -/

/-- 型の段の並び（外側から数える） -/
abbrev Form := List Level

/-- 形の名前（外側から、スライスを `s`、大きさ `n` の固定長配列を `a<n>` と書く） -/
def Form.tag (f : Form) : String := String.join (f.map fun | .slice => "s" | .fixed n => s!"a{n}")

/-- Cmの型の表記（配列のサフィックスは左から積むので、内側の段から順に書く） -/
def Form.ty (f : Form) (elem : String) : String := elem ++ String.join (f.reverse.map fun | .slice => "[]" | .fixed n => s!"[{n}]")

/-- 入れ子の値の、出力の表記（段ごとに、要素の数と、全ての要素） -/
partial def shownTree (leaf : α → String) : Tree α → String
  | .leaf v => leaf v
  | .node xs => s!"{xs.length}[" ++ String.join (xs.map fun x => shownTree leaf x ++ ",") ++ "]"

/-- 入れ子の値の、配列リテラル -/
partial def litTree (leaf : α → String) : Tree α → String
  | .leaf v => leaf v
  | .node xs => "[" ++ ", ".intercalate (xs.map (litTree leaf)) ++ "]"

/-- 出力する要素の数の上限（壊れた長さのときは、要素を読まずに `?` と出す） -/
def bound : Nat := 99

/-- 行を変数へ取り出しながら、全体を文字列にする関数の宣言（内側の段の関数を含む） -/
def dumpDecls (k : Kind) : Form → List String
  | [] => []
  | l :: f =>
    let ty := Form.ty (l :: f) k.ty
    dumpDecls k f ++ [
      s!"string dump_{k.tag}_{Form.tag (l :: f)}({ty} r) \{\n    int n = r.len();\n    if (n < 0 || n > {bound}) \{ return \"?\"; }\n    string s = \"\{n}[\";\n" ++
      "    for (int i = 0; i < n; i++) {\n" ++
      (if f.isEmpty then s!"        s = s + show_{k.tag}(r[i]) + \",\";\n"
        else s!"        {Form.ty f k.ty} e = r[i];\n        s = s + dump_{k.tag}_{Form.tag f}(e) + \",\";\n") ++
      "    }\n    return s + \"]\";\n}"]

/-- 2段の全体を、2段の添字と、添字の式への `len()` だけで読んで文字列にする関数の宣言 -/
def gridDecl (k : Kind) (f : Form) : String :=
  s!"string grid_{k.tag}_{f.tag}({f.ty k.ty} r) \{\n    int n = r.len();\n    if (n < 0 || n > {bound}) \{ return \"?\"; }\n    string s = \"\{n}[\";\n    for (int i = 0; i < n; i++) \{\n" ++
  s!"        int m = r[i].len();\n        if (m < 0 || m > {bound}) \{ return \"?\"; }\n" ++ "        s = s + \"{m}[\";\n" ++
  s!"        for (int j = 0; j < m; j++) \{ s = s + show_{k.tag}(r[i][j]) + \",\"; }\n" ++
  "        s = s + \"],\";\n    }\n    return s + \"]\";\n}"

/-- スライスのスライス -/
def ss : Form := [.slice, .slice]
/-- 固定長配列（大きさ3）を要素とするスライス -/
def sa3 : Form := [.slice, .fixed 3]
/-- スライスを要素とする固定長配列（大きさ3） -/
def a3s : Form := [.fixed 3, .slice]

#guard ss.ty "int" == "int[][]" && sa3.ty "int" == "int[3][]" && a3s.ty "int" == "int[][3]"
#guard (Form.ty [.slice, .fixed 3, .fixed 2] "long") == "long[2][3][]" && (Form.tag [.slice, .fixed 3, .fixed 2]) == "sa3a2"
#guard shownTree toString (Nested.ofRows [[1, 2], []]) == "2[2[1,2,],0[],]" && litTree toString (Nested.ofRows [[1, 2], []]) == "[[1, 2], []]"

end CmVerify.Items.Cm.Mem06
