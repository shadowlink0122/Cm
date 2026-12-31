import CmVerify.Item
import CmVerify.Spec.Int
import CmVerify.Spec.Place.Test
import CmVerify.Str

/-!
# CM-MEM-11 の、値の型と、値の作り方

- 葉（スカラ）の型ごとに、番号から値を作るCmの関数（`gen_int(k)` など）と、出力の書き方と、同じ値を求めるLeanの式を、1つの表に置く
- 構造体と固定長配列の型（`Ty`）から、宣言、全ての葉へ違う番号の値を入れて作る関数（`make_`）、全ての葉を出力する関数（`show_`）を作る
- 同じ型と番号から、意味論の値（`Spec.Place.Val`）も作る（葉は、出力の表記で持つ）

作る関数は、構造体と配列のリテラルだけを使い、確かめたい代入を使わない。
-/

namespace CmVerify.Items.Cm.Mem11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Place (Val Step Path)

/-- 葉の型 -/
inductive Kind where
  | num (t : IntTy)
  | bool
  | float
  | ufloat
  | double
  | udouble
  | text
  | ref
  | tone
  | opt
  | value
  | fn
  deriving Repr, BEq, Inhabited

/-- 補間の中に式 `e` を書く（`{e}`） -/
def hole (e : String) : String := "{" ++ e ++ "}"

namespace Kind

/-- 名前（`char` は、`num .char` である） -/
def tag : Kind → String
  | num t => t.name
  | bool => "bool"
  | float => "float"
  | ufloat => "ufloat"
  | double => "double"
  | udouble => "udouble"
  | text => "string"
  | ref => "ref"
  | tone => "tone"
  | opt => "opt"
  | value => "value"
  | fn => "fn"

/-- Cmのソースでの型の名前 -/
def cm : Kind → String
  | ref => "int*"
  | tone => "Tone"
  | opt => "Opt"
  | value => "Value"
  | fn => "Fn"
  | k => k.tag

/-- 番号 `k` の値（数のほかは、出力の表記を決める数） -/
def num? (k : Nat) : Kind → Int
  | num .tiny => (k * 7 % 251 : Nat) - 125
  | num .utiny => (k * 7 % 253 : Nat) + 1
  | num .short => (k * 331 % 65521 : Nat) - 32760
  | num .ushort => (k * 331 % 65521 : Nat) + 7
  | num .int => (k * 7000003 : Nat) - 1750000763
  | num .uint => (k * 4000037 : Nat) + 2200000011
  | num .long | num .isize => (k * 12000000000000007 : Nat) - 4300000000000000123
  | num .ulong | num .usize => (k * 12000000000000007 : Nat) + 0x8100000000000003
  | num .char => (65 + k % 26 : Nat)
  | bool => (k % 2 : Nat)
  | float => (8388609 + k * 1003 : Nat) * (if k % 2 == 1 then -1 else 1)
  | ufloat => (8388609 + k * 1003 : Nat)
  | double => (4503599627370497 + k * 2000003 : Nat) * (if k % 2 == 1 then -1 else 1)
  | udouble => (4503599627370497 + k * 2000003 : Nat)
  | text => k
  | ref => (5000 + 3 * (k % 64) : Nat)
  | tone => [-7, 300, 70000, 5].getD (k % 4) 0
  | opt | value => (k * 12000000000000007 : Nat) - 4300000000000000123
  | fn => (k % 3 : Nat)

/-- 番号 `k` の値を返す関数の本体 -/
def body : Kind → String
  | num .tiny => "return ((k * 7 % 251) - 125) as tiny;"
  | num .utiny => "return ((k * 7 % 253) + 1) as utiny;"
  | num .short => "return ((k * 331 % 65521) - 32760) as short;"
  | num .ushort => "return ((k * 331 % 65521) + 7) as ushort;"
  | num .int => "return ((k as long) * (7000003 as long) - (1750000763 as long)) as int;"
  | num .uint => "return ((k as long) * (4000037 as long) + (2200000011 as long)) as uint;"
  | num .long => "return (k as long) * 12000000000000007 - 4300000000000000123;"
  | num .ulong => "return (k as ulong) * (12000000000000007 as ulong) + 0x8100000000000003;"
  | num .isize => "return (k as isize) * (12000000000000007 as isize) - (4300000000000000123 as isize);"
  | num .usize => "return (k as usize) * (12000000000000007 as usize) + (0x8100000000000003 as usize);"
  | num .char => "return (65 + k % 26) as char;"
  | bool => "return k % 2 == 1;"
  | float => "return ((8388609 + k * 1003) * (1 - 2 * (k % 2))) as float;"
  | ufloat => "return (8388609 + k * 1003) as ufloat;"
  | double => "return ((4503599627370497 + (k as long) * (2000003 as long)) * ((1 - 2 * (k % 2)) as long)) as double;"
  | udouble => "return (4503599627370497 + (k as long) * (2000003 as long)) as udouble;"
  | text => "return \"s{k}x\";"
  | ref => "return &pool[k % 64];"
  | tone => "if (k % 4 == 0) { return Tone::Red; } if (k % 4 == 1) { return Tone::Green; } if (k % 4 == 2) { return Tone::Blue; } return Tone::Gray;"
  | opt => "if (k % 5 == 0) { return Opt::None; } long v = (k as long) * 12000000000000007 - 4300000000000000123; return Opt::Some(v);"
  | value => "if (k % 2 == 0) { string s = \"s{k}x\"; return s as Value; } long v = (k as long) * 12000000000000007 - 4300000000000000123; return v as Value;"
  | fn => "if (k % 3 == 0) { return fn_add; } if (k % 3 == 1) { return fn_sub; } return fn_mul;"

/-- 番号 `k` の値の、出力の表記 -/
def shown (k : Nat) (kind : Kind) : String :=
  match kind with
  | text => s!"s{k}x"
  | bool => if k % 2 == 1 then "true" else "false"
  | opt => if k % 5 == 0 then "none" else s!"some:{kind.num? k}"
  | value => if k % 2 == 0 then s!"text:s{k}x" else s!"long:{kind.num? k}"
  | fn => ["110", "90", "1000"].getD (k % 3) ""
  | _ => toString (kind.num? k)

/-- 値の式 `e` を、出力の表記にする補間の中身 -/
def view (e : String) : Kind → String
  | num .char | tone => s!"({e}) as int"
  | .float => s!"whole_float({e})"
  | .ufloat => s!"whole_ufloat({e})"
  | .double => s!"whole_double({e})"
  | .udouble => s!"whole_udouble({e})"
  | ref => s!"*({e})"
  | opt => s!"view_opt({e})"
  | value => s!"view_value({e})"
  | fn => s!"view_fn({e})"
  | _ => e

/--
型と関数の宣言。
浮動小数から整数への変換は、単独の関数に置く（変換を含む関数の中で、小さい構造体を値で渡すと、arm64の `-O0` で、渡した値の後ろのほうが失われることがある）。
-/
def decls (k : Kind) : List String :=
  (match k with
    | float | ufloat => [s!"int whole_{k.tag}({k.tag} v) \{ return v as int; }"]
    | double | udouble => [s!"long whole_{k.tag}({k.tag} v) \{ return v as long; }"]
    | ref => ["int[64] pool = [" ++ ", ".intercalate ((List.range 64).map fun i => toString (5000 + 3 * i)) ++ "];"]
    | tone => ["enum Tone { Red = -7, Green = 300, Blue = 70000, Gray = 5 }"]
    | opt => ["enum Opt { None, Some(long) }",
        "string view_opt(Opt o) { match (o) { Opt::Some(v) => { return \"some:{v}\"; } Opt::None => { return \"none\"; } } return \"?\"; }"]
    | value => ["typedef Value = long | string;",
        "string view_value(Value u) { if (u is long) { long n = u as long; return \"long:{n}\"; } string s = u as string; return \"text:{s}\"; }"]
    | fn => ["typedef Fn = int*(int);", "int fn_add(int x) { return x + 10; }", "int fn_sub(int x) { return x - 10; }", "int fn_mul(int x) { return x * 10; }",
        "int view_fn(Fn f) { return f(100); }"]
    | _ => []) ++ [s!"{k.cm} gen_{k.tag}(int k) \{ {k.body} }"]

/-- 整数の型の全て（`char` は数の型ではない） -/
def intTypes : List IntTy := IntTy.arith ++ IntTy.sized

/-- 整数の葉の型 -/
def ints : List Kind := intTypes.map num

/-- 構造体のフィールドに並べる、文書に出てくる葉の型 -/
def basic : List Kind := ints ++ [num .char, bool, float, ufloat, double, udouble, text, ref, tone]

/-- 全ての葉の型 -/
def all : List Kind := basic ++ [opt, value, fn]

/-- `start` 以上で、出力の表記が `old` と違う、いちばん小さい番号 -/
def fresh (k : Kind) (start : Nat) (old : String) : Nat :=
  ((List.range 8).map (start + ·)).find? (fun n => k.shown n != old) |>.getD start

end Kind

/-- 検査に使う値の型 -/
inductive Ty where
  | leaf (k : Kind)
  | struct (name : String) (fields : List (String × Ty))
  | array (elem : Ty) (len : Nat)
  /-- スライス（検査では、要素の数を変えない） -/
  | slice (elem : Ty) (len : Nat)
  /-- `typedef` の別名 -/
  | alias (name : String) (target : Ty)
  deriving Repr, Inhabited

/-- 番号 `1` から使える番号の上限（整数の値が、型の範囲に入る） -/
def maxNum : Nat := 520

/-- 添字の変数の名前を、入れ子の深さから作る -/
def loopVar (depth : Nat) : String := s!"k{depth}"

namespace Ty

/-- Cmのソースでの型の名前（配列のサフィックスは、内側から順に書く） -/
def cm : Ty → String
  | leaf k => k.cm
  | struct n _ => n
  | array e n => s!"{e.cm}[{n}]"
  | slice e _ => s!"{e.cm}[]"
  | alias n _ => n

/-- 葉の数 -/
partial def size : Ty → Nat
  | leaf _ => 1
  | struct _ fs => (fs.map (·.2.size)).sum
  | array e n | slice e n => e.size * n
  | alias _ t => t.size

/-- 最初の葉の番号が `k` の値（葉は、宣言の順と添字の順に、続く番号の値を持つ） -/
partial def value (k : Nat) : Ty → Val String
  | leaf kind => .leaf (kind.shown k)
  | struct _ fs =>
    .struct (fs.foldl (fun (acc, k) (n, t) => (acc ++ [(n, t.value k)], k + t.size)) ([], k)).1
  | array e n | slice e n => .array ((List.range n).map fun i => e.value (k + i * e.size))
  | alias _ t => t.value k

/-- 最初の葉の番号が `k + off` の値を作る式（`k` は、番号の先頭を表すCmの式） -/
partial def make (k : String) (off : Nat) : Ty → String
  | leaf kind => s!"gen_{kind.tag}({k} + {off})"
  | struct n _ => s!"make_{n}({k} + {off})"
  | alias _ t => t.make k off
  | array e n | slice e n => "[" ++ ", ".intercalate ((List.range n).map fun i => e.make k (off + i * e.size)) ++ "]"

/-- 式 `e` の全ての葉を、空白を後ろに付けて出力する文 -/
partial def print (e : String) (depth : Nat) : Ty → String
  | leaf k => "print(\"" ++ hole (k.view e) ++ " \");"
  | struct n _ => s!"show_{n}({e});"
  | alias _ t => t.print e depth
  | array t n | slice t n =>
    let v := loopVar depth
    s!"for (int {v} = 0; {v} < {n}; {v}++) \{ {t.print s!"{e}[{v}]" (depth + 1)} }"

/-- 型と、作る関数と、出力する関数の宣言（内側の型が先） -/
partial def decls : Ty → List String
  | leaf k => k.decls
  | array e _ | slice e _ => e.decls
  | alias n t => t.decls ++ [s!"typedef {n} = {t.cm};"]
  | struct n fs =>
    dedup (fs.flatMap (·.2.decls)) ++
    [s!"struct {n} \{ " ++ " ".intercalate (fs.map fun (f, t) => s!"{t.cm} {f};") ++ " }",
     s!"{n} make_{n}(int k) \{ return {n}\{" ++
       ", ".intercalate (fs.foldl (fun (acc, off) (f, t) => (acc ++ [s!"{f}: {t.make "k" off}"], off + t.size)) (([] : List String), 0)).1 ++ "}; }",
     s!"void show_{n}({n} v) \{ " ++ " ".intercalate (fs.map fun (f, t) => t.print s!"v.{f}" 0) ++ " }"]

/-- 1段だけ内側の型 -/
def child? : Ty → Step → Option Ty
  | alias _ t, s => t.child? s
  | struct _ fs, .field n => fs.lookup n
  | array e n, .index i | slice e n, .index i => if i < n then some e else none
  | _, _ => none

/-- 経路の先の型 -/
def at? : Ty → Path → Option Ty
  | t, [] => some t
  | t, s :: rest => (t.child? s).bind (at? · rest)

/-- 全ての葉の経路 -/
def paths (t : Ty) : List Path := (Place.leaves (t.value 1)).map (·.1)

end Ty

/-- 値の全ての葉を、空白を後ろに付けて並べた表記（`print` の出力と同じ） -/
def flat (v : Val String) : String := String.join ((Place.leaves v).map fun (_, s) => s ++ " ")

/-- 経路を、先頭の式 `base` に続けて書く（`base` は `a.` や `p->` の形。`index` は、何段目の、どの添字かから、添字の式を決める） -/
def writePath (index : Nat → Nat → String) (base : String) (p : Path) : String :=
  (p.foldl (fun (acc, first, i) s =>
    match s with
    | .field n => (acc ++ (if first then "" else ".") ++ n, false, i)
    | .index k => ((if first then Str.dropLast acc 1 else acc) ++ s!"[{index i k}]", false, i + 1)) (base, true, 0)).1

-- 整数の型の値は、使う番号の全てで型の範囲に入り、続く番号の値と違う
#guard IntTy.all.all fun t => (List.range maxNum).all fun k =>
  t.minVal ≤ (Kind.num t).num? k && (Kind.num t).num? k ≤ t.maxVal && (Kind.num t).num? k != (Kind.num t).num? (k + 1)
-- `float` と `double` に入れる整数は、どちらの型でも正確に表せる（仮数の幅に収まる）
#guard (List.range maxNum).all fun k => (Kind.float.num? k).natAbs < 2 ^ 24 && (Kind.double.num? k).natAbs < 2 ^ 53
-- 経路の書き方の例
#guard writePath (fun _ k => s!"i{k}") "a." [.field "b", .index 1, .field "c", .index 0] == "a.b[i1].c[i0]"
#guard writePath (fun _ k => toString k) "p->" [.field "b", .index 1, .index 2, .field "x"] == "p->b[1][2].x"
#guard writePath (fun _ k => toString k) "m." [.index 1, .index 2, .index 0] == "m[1][2][0]"

end CmVerify.Items.Cm.Mem11
