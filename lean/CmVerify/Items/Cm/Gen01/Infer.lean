import CmVerify.Items.Cm.Gen01.Shapes
import CmVerify.Spec.Generic.Test

/-!
# CM-GEN-01 の、型引数の推論の検査

- `place_`: 型パラメータが、仮引数の型の内側（`T*`、`T[]`、`Box<T>`、関数ポインタのシグネチャなど）に現れる
- `bind_`: 型パラメータそのものの位置の、2つ目の実引数が、1つ目の実引数の型へ変換される
- `convert_`: 明示した型引数へ、全ての実引数が変換される
- `literal_`: 数値リテラルと、他の実引数の組
- `context_`: `null`、無名の構造体リテラル、配列リテラル
- `target_`: 戻り値の型だけに現れる型パラメータを、代入先の型から決める
- `only_`: 型パラメータが仮引数に現れない関数に、型引数を明示する

束縛される型は、`Spec/Generic.lean` の `infer` で求める。
束縛した型は、戻り値の値と、関数の中の `__sizeof__(T)` で見分ける。
-/

namespace CmVerify.Items.Cm.Gen01

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec
open CmVerify.Spec.Generic

def paramT : Ty := .param "T"

/-! ## 型の内側の位置 -/

/-- 型パラメータの現れる位置 -/
structure Place where
  tag : String
  /-- 仮引数の型（`T` に当てはめる型から作る） -/
  formal : Ty → Ty
  /-- 仮引数 `p` から、`T` の値を読む式 -/
  read : String
  uses : List String := []
  /-- 値の変数 `x`（読まれる値）と `y`（別の値）から、実引数を作る文 -/
  make : Kind → List String := fun _ => []
  /-- 実引数の式 -/
  arg : Kind → String := fun _ => "arg"

/-- `int` の型 -/
def tyInt : Ty := .named "int"

/-- 変数の宣言 -/
def var (t : Ty) (name : String) : String := s!"{t.text} {name};"

/-- 2つの要素を持つスライスの変数 `list` を作る文（2つ目の要素が `x`） -/
def makeList (k : Kind) (name : String := "list") : List String := [var (.slice k.spec) name, s!"{name}.push(y);", s!"{name}.push(x);"]

def places : List Place := [
  { tag := "value", formal := id, read := "p", arg := fun _ => "x" },
  { tag := "pointer", formal := .pointer, read := "*p", arg := fun _ => "&x" },
  { tag := "pointer2", formal := fun t => .pointer (.pointer t), read := "**p"
    make := fun k => [s!"{(Ty.pointer k.spec).text} hop = &x;"], arg := fun _ => "&hop" },
  { tag := "slice", formal := .slice, read := "p[1]", make := fun k => makeList k "arg" },
  { tag := "slice_pointer", formal := fun t => .pointer (.slice t), read := "(*p)[1]"
    make := fun k => makeList k, arg := fun _ => "&list" },
  { tag := "slice2", formal := fun t => .slice (.slice t), read := "p[0][1]"
    make := fun k => makeList k ++ [var (.slice (.slice k.spec)) "arg", "arg.push(list);"] },
  { tag := "fixed", formal := (.array · 2), read := "p[1]", make := fun k => [var (.array k.spec 2) "arg", "arg[0] = y;", "arg[1] = x;"] },
  { tag := "box", formal := .app "Box", read := "p.v", uses := [boxDecl], make := fun k => [var (.app "Box" k.spec) "arg", "arg.v = x;"] },
  { tag := "box_pointer", formal := fun t => .pointer (.app "Box" t), read := "p->v", uses := [boxDecl]
    make := fun k => [var (.app "Box" k.spec) "room", "room.v = x;"], arg := fun _ => "&room" },
  { tag := "box_slice", formal := fun t => .slice (.app "Box" t), read := "p[0].v", uses := [boxDecl]
    make := fun k => [var (.app "Box" k.spec) "room", "room.v = x;", var (.slice (.app "Box" k.spec)) "arg", "arg.push(room);"] },
  { tag := "slice_box", formal := fun t => .app "Box" (.slice t), read := "p.v[1]", uses := [boxDecl]
    make := fun k => makeList k ++ [var (.app "Box" (.slice k.spec)) "arg", "arg.v = list;"] },
  { tag := "box_box", formal := fun t => .app "Box" (.app "Box" t), read := "p.v.v", uses := [boxDecl]
    make := fun k => [var (.app "Box" k.spec) "room", "room.v = x;", var (.app "Box" (.app "Box" k.spec)) "arg", "arg.v = room;"] },
  { tag := "pair_first", formal := (.app2 "Pair" · tyInt), read := "p.first", uses := [pairDecl]
    make := fun k => [var (.app2 "Pair" k.spec tyInt) "arg", "arg.first = x;", "arg.second = 5;"] },
  { tag := "pair_second", formal := .app2 "Pair" tyInt, read := "p.second", uses := [pairDecl]
    make := fun k => [var (.app2 "Pair" tyInt k.spec) "arg", "arg.first = 5;", "arg.second = x;"] },
  { tag := "returned", formal := (.func · tyInt), read := "p(7)"
    arg := fun k => s!"give_{k.tag}" } ]

/-- 位置の検査に使う型 -/
def placeKinds : List Kind := [tiny, ulong, float, text, record "l3" [long, ulong, long], tone, shape]

/-- 位置ごとのジェネリック関数（値を返す関数と、型の大きさを返す関数） -/
def Place.decls (p : Place) : List String := p.uses ++ [
  s!"<T> T by_{p.tag}({(p.formal paramT).text} p) \{ return {p.read}; }",
  s!"<T> ulong width_{p.tag}({(p.formal paramT).text} p) \{ return __sizeof__(T); }" ]

/-- 関数ポインタの検査で渡す関数 -/
def giveDecl (k : Kind) : String := s!"{k.ty} give_{k.tag}(int n) \{ return {k.run k.picks.2}; }"

def placeCase (p : Place) (k : Kind) : ExecCase :=
  { name := s!"place_{p.tag}_{k.tag}", decls := k.decls ++ p.decls ++ (if p.tag == "returned" then [giveDecl k] else [])
    body := [s!"{k.ty} x = {k.run k.picks.2};", s!"{k.ty} y = {k.lit k.picks.1};"] ++ p.make k ++ [
      s!"{k.ty} r = by_{p.tag}({p.arg k});", s!"ulong n = width_{p.tag}({p.arg k});", say (k.view "r" ++ " {n}") ]
    expect := lines [s!"{k.shown k.picks.2} {k.size}"] }

def placeCases : List ExecCase := places.flatMap fun p => placeKinds.map (placeCase p)

-- どの位置でも、内側の型が束縛される
#guard places.all fun p => placeKinds.all fun k =>
  match infer ⟨p.tag, ["T"], [p.formal paramT], paramT⟩ [] [.typed (p.formal k.spec)] with
  | .ok [t] => t == k.spec
  | _ => false

/-! ## 型パラメータそのものの位置の変換 -/

/-- 数値の型 -/
def numerics : List Kind := nums.map Num.kind ++ [float, double, ufloat, udouble]

/-- 数値の型の、10.3節の分類での型 -/
def scalarTy (k : Kind) : Implicit.Ty := (scalarOf k.spec).getD .bool

/-- 変換の検査に使う整数の値（どれも、型の範囲に収まる） -/
def samples (t : Implicit.Ty) : List Int :=
  match t with
  | .int t => if t.signed then [7, -3] else [7, 200]
  | .flt t => if t.nonNeg then [7, 3] else [7, -3]
  | _ => []

/-- 数値の型の値 `v` の式 -/
def numberSource (k : Kind) (v : Int) : String :=
  match scalarTy k with
  | .flt _ => if k.tag == "double" then s!"{v}.0" else s!"(({v}.0) as {k.ty})"
  | _ => intSource k.tag v

/-- 変換した値の、出力の表記（文書が値を定めていなければ `none`） -/
def converted (s d : Implicit.Ty) (v : Int) : Option String :=
  let shown {α : Type} [ToString α] (r : Res α) : Option String := if r.unspec then none else some (toString r.val)
  match s, d with
  | .int a, .int b => shown (Implicit.intToInt a b v)
  | .int a, .flt b => shown (Implicit.intToFloat a b v)
  | .flt a, .int b => shown (Implicit.floatToInt a b (Float.ofRat a.fmt v 1 false))
  | .flt a, .flt b => shown (Implicit.floatToFloat a b (Float.ofRat a.fmt v 1 false))
  | _, _ => none

/-- 2つ目の実引数の値と、その変換の後の表記の組 -/
def conversions (dst : Kind) : List (Kind × Int × String) :=
  numerics.flatMap fun src => if src.tag == dst.tag then [] else
    (samples (scalarTy src)).filterMap fun v => (converted (scalarTy src) (scalarTy dst) v).map fun t => (src, v, t)

/-- `second(x, y)` は、`x` の型に束縛され、`y` が変換される -/
def bindCase (dst : Kind) : ExecCase :=
  let cs := conversions dst
  { name := s!"bind_{dst.tag}", decls := dst.decls ++ cs.flatMap (·.1.uses) ++ [secondDecl, pairSizeDecl]
    body := s!"{dst.ty} x = {dst.run dst.picks.1};" :: cs.zipIdx.flatMap (fun ((src, v, _), i) => [
      s!"{src.ty} y{i} = {numberSource src v};", s!"{dst.ty} r{i} = second(x, y{i});", say s!"{src.tag} {dst.view s!"r{i}"} \{pair_size(x, y{i})}" ])
    expect := lines (cs.map fun (src, _, t) => s!"{src.tag} {t} {dst.size}") }
where
  pairSizeDecl : String := "<T> ulong pair_size(T a, T b) { return __sizeof__(T); }"

/-- `second<T>(y, y)` は、明示した型に束縛され、どちらの実引数も変換される -/
def convertCase (dst : Kind) : ExecCase :=
  let cs := conversions dst
  { name := s!"convert_{dst.tag}", decls := dst.uses ++ cs.flatMap (·.1.uses) ++ [secondDecl, pickDecl]
    body := cs.zipIdx.flatMap fun ((src, v, _), i) => [
      s!"{src.ty} y{i} = {numberSource src v};", s!"{dst.ty} r{i} = second<{dst.ty}>(y{i}, y{i});", s!"{dst.ty} s{i} = pick<{dst.ty}>(true, y{i}, 1);",
      say s!"{src.tag} {dst.view s!"r{i}"} {dst.view s!"s{i}"}" ]
    expect := lines (cs.map fun (src, _, t) => s!"{src.tag} {t} {t}") }

def bindCases : List ExecCase := numerics.map bindCase
def convertCases : List ExecCase := numerics.map convertCase

/-! ## 数値リテラル -/

/-- 数値の実引数（値は、`8` を分母にした分子） -/
inductive NumArg where
  | int (v : Int)
  | real (eighths : Int)
  | typed (k : Kind) (eighths : Int)
  deriving Inhabited

namespace NumArg

def spec : NumArg → Arg
  | .int v => .int v
  | .real _ => .real
  | .typed k _ => .typed k.spec

/-- 値の `8` 倍 -/
def eighths : NumArg → Int
  | .int v => v * 8
  | .real v => v
  | .typed _ v => v

/-- 実引数の式（型の決まった実引数は、変数にする） -/
def source (i : Nat) : NumArg → String
  | .int v => toString v
  | .real v => floatLit v
  | .typed _ _ => s!"v{i}"

/-- 変数の宣言 -/
def setup (i : Nat) : NumArg → List String
  | .typed k v =>
    let value := match scalarTy k with
      | .flt _ => if k.tag == "double" then floatLit v else s!"({floatLit v} as {k.ty})"
      | _ => intSource k.tag (v / 8)
    [s!"{k.ty} v{i} = {value};"]
  | _ => []

end NumArg

/-- 値を、束縛した型で出力したときの表記（整数の型は、`0` の方向へ切り捨てる） -/
def shownAs (k : Kind) (eighths : Int) : String :=
  match scalarTy k with
  | .flt t => toString (Float.ofRat t.fmt eighths 8 false)
  | _ => toString (eighths.tdiv 8)

/-- 数値リテラルの組 -/
def literalArgs : List (String × List NumArg) := [
  ("int_int", [.int 1, .int 2]), ("int_real", [.int 1, .real 20]), ("real_int", [.real 20, .int 1]), ("int_long", [.int 1, .int 3000000000]),
  ("long_int", [.int 3000000000, .int 1]), ("real_long", [.real 20, .int 3000000000]), ("long_real", [.int 3000000000, .real 20]),
  ("int_varlong", [.int 1, .typed long 24000000000]), ("varlong_int", [.typed long 24000000000, .int 1]),
  ("real_varfloat", [.real 20, .typed float 12]), ("varfloat_real", [.typed float 12, .real 20]), ("int_varfloat", [.int 3, .typed float 12]),
  ("int_varuint", [.int 5, .typed uint 32000000000]), ("varuint_int", [.typed uint 32000000000, .int 5]), ("int_vartiny", [.int 5, .typed tiny (-24)]),
  ("varushort_int", [.typed ushort 480000, .int 7]), ("int_vardouble", [.int 5, .typed double 4]), ("real_varlong", [.real 20, .typed long 24000000000]),
  ("varulong_int", [.typed ulong 40000000000, .int 6]), ("int_varisize", [.int 6, .typed (nums[8]!).kind 40000000000]),
  ("varusize_int", [.typed (nums[9]!).kind 40000000000, .int 6]), ("real_vardouble", [.real 20, .typed double 4]), ("varshort_varlong", [.typed short 56, .typed long 24000]),
  ("vardouble_varint", [.typed double 4, .typed int 56]), ("varlong_vartiny", [.typed long 24000000000, .typed tiny (-24)]) ]

def literalDecls : List String := [
  "<T> T left(T a, T b) { return a; }", "<T> T right(T a, T b) { return b; }", "<T> ulong both(T a, T b) { return __sizeof__(T); }" ]

/-- 束縛される型（`infer` で求める） -/
def boundKind (args : List NumArg) : Option Kind :=
  match infer ⟨"left", ["T"], args.map fun _ => paramT, paramT⟩ [] (args.map (·.spec)) with
  | .ok [t] => numerics.find? (·.spec == t)
  | _ => none

def literalCase (name : String) (args : List NumArg) : ExecCase :=
  let k := (boundKind args).getD int
  let call := fun f => s!"{f}({", ".intercalate (args.zipIdx.map fun (a, i) => a.source i)})"
  { name := s!"literal_{name}", decls := k.uses ++ args.flatMap (fun | .typed k _ => k.uses | _ => []) ++ literalDecls
    body := args.zipIdx.flatMap (fun (a, i) => a.setup i) ++ [
      s!"{k.ty} l = {call "left"};", s!"{k.ty} r = {call "right"};", s!"ulong n = {call "both"};", say s!"{k.view "l"} {k.view "r"} \{n}" ]
    expect := lines [" ".intercalate (args.map (shownAs k ·.eighths) ++ [toString k.size])] }

def literalCases : List ExecCase := literalArgs.map fun (n, as) => literalCase n as

#guard literalArgs.all fun (_, as) => (boundKind as).isSome
#guard (literalArgs.filterMap fun (n, as) => if n.startsWith "int_" && as.length == 2 then (boundKind as).map (·.tag) else none) ==
  ["int", "double", "long", "long", "float", "uint", "tiny", "double", "isize"]

/-! ## 型が文脈で決まる実引数と、代入先からの推論 -/

/-- そのまま書いた検査 -/
def written (name : String) (decls body expect : List String) : ExecCase := { name, decls, body, expect := lines expect }

def spotDecl : String := "struct Spot { int x; long y; }"

def contextCases : List ExecCase := [
  written "context_null_second" [secondDecl] ["int n = 4;", "int* p = &n;", "int* r = second(p, null);", "int* s = second(null, p);", say "{r == null} {*s}"] ["true 4"],
  written "context_anonymous" [spotDecl, secondDecl, sameDecl]
    ["Spot p = Spot{x: 9, y: 8};", "Spot q = second(p, {x: 1, y: 5000000000});", "Spot r = second({x: 3, y: 4}, p);", say "{q.x} {q.y} {r.x} {r.y}"] ["1 5000000000 9 8"],
  written "context_named" [spotDecl, secondDecl, sameDecl]
    ["Spot q = second(Spot{x: 9, y: 8}, Spot{x: 1, y: 5000000000});", "Spot r = same(Spot{x: 3, y: 4});", say "{q.x} {q.y} {r.x} {r.y}"] ["1 5000000000 3 4"],
  written "context_ints" [firstDecl, atDecl, countDecl] ["int a = first_of([10, 20]);", "int b = at([10, 20, 30], 2);", "int n = count_of([1, 2, 3, 4]);", say "{a} {b} {n}"] ["10 30 4"],
  written "context_strings" [atDecl] ["string s = at([\"ab\", \"c\"], 1);", say "{s}"] ["c"],
  written "context_wide_ints" [atDecl] ["long b = at([1, 3000000000], 1);", say "{b}"] ["3000000000"],
  written "context_reals" [atDecl] ["double b = at([1, 2.5], 1);", say "{b}"] ["2.5"],
  written "context_ints_for_longs" ["<T> T tail_of(T[] a, T[] b) { return b[b.len() - 1]; }"]
    ["long[] ls = [5000000000, 6000000000];", "long r = tail_of(ls, [1, 2]);", "long s = tail_of([1, 2], ls);", say "{r} {s}"] ["2 6000000000"],
  written "context_ints_for_value" [sameDecl, secondDecl] ["int[] xs = [1, 2];", "int[] ys = second(xs, [5, 6, 7]);", say "{ys.len()} {ys[1]}"] ["3 6"] ]

def makeDecl : String := fn "<T> T make()" ["T z;", "return z;"]
/-- 決まった `T` の大きさも出力する（要素の幅を取り違えたときに、初期化されていない値によらず、必ず違う結果になる） -/
def zerosDecl : String := fn "<T> T[] zeros(int n)" ["println(\"{__sizeof__(T)}\");", "T[] xs;", "T z;", "for (int i = 0; i < n; i++) { xs.push(z); }", "return xs;"]
def widthDecl : String := "<T> ulong width() { return __sizeof__(T); }"
def nowhereDecl : String := fn "<T> T* nowhere()" ["T* p = null;", "return p;"]
def emptyBoxDecl : String := fn "<T> Box<T> empty_box()" ["Box<T> b;", "return b;"]
def castDecl : String := "<A, B> B turn_into(A a, B b) { return b; }"

/-- 戻り値の型だけに現れる型パラメータを、代入先の型から決める -/
def targetCases : List ExecCase := [
  written "target_value" [makeDecl] ["long a = make();", say "{a}"] ["0"],
  written "target_string" [makeDecl] ["string a = make();", say "[{a}] {a.len()}"] ["[] 0"],
  written "target_slice" [zerosDecl] ["long[] ls = zeros(4);", "ls[3] = 5000000000;", say "{ls.len()} {ls[0]} {ls[2]} {ls[3]}"] ["8", "4 0 0 5000000000"],
  written "target_strings" [zerosDecl] ["string[] ls = zeros(2);", "ls[1] = \"abc\";", say "{ls.len()} [{ls[0]}] [{ls[1]}]"] ["8", "2 [] [abc]"],
  written "target_ints" [zerosDecl] ["int[] ls = zeros(2);", "ls[1] = 7;", say "{ls.len()} {ls[0]} {ls[1]}"] ["4", "2 0 7"],
  written "target_pointer" [nowhereDecl] ["long* p = nowhere();", say "{p == null}"] ["true"],
  written "target_box" [boxDecl, emptyBoxDecl] ["Box<long> b = empty_box();", say "{b.v}"] ["0"],
  written "target_assign" [zerosDecl] ["long[] ls;", "ls = zeros(3);", "ls[2] = 5000000000;", say "{ls.len()} {ls[0]} {ls[2]}"] ["8", "3 0 5000000000"],
  written "target_return" [zerosDecl, "long[] three_zeros() { return zeros(3); }"]
    ["long[] ls = three_zeros();", "ls[2] = 5000000000;", say "{ls.len()} {ls[0]} {ls[2]}"] ["8", "3 0 5000000000"] ]

/-- 型パラメータが仮引数に現れない関数に、型引数を明示する -/
def onlyCases : List ExecCase :=
  ([tiny, short, int, long, double, text, record "l3" [long, ulong, long]].map fun k =>
    written s!"only_width_{k.tag}" (k.uses ++ [widthDecl]) [s!"ulong n = width<{k.ty}>();", say "{n}"] [toString k.size]) ++ [
  written "only_make_long" [makeDecl] ["long a = make<long>();", say "{a}"] ["0"],
  written "only_make_string" [makeDecl] ["string a = make<string>();", say "[{a}] {a.len()}"] ["[] 0"],
  written "only_zeros_long" [zerosDecl] ["long[] ls = zeros<long>(4);", "ls[3] = 5000000000;", say "{ls.len()} {ls[0]} {ls[2]} {ls[3]}"] ["8", "4 0 0 5000000000"],
  written "only_zeros_string" [zerosDecl] ["string[] ls = zeros<string>(2);", "ls[1] = \"abc\";", say "{ls.len()} [{ls[0]}] [{ls[1]}]"] ["8", "2 [] [abc]"],
  written "only_box_long" [boxDecl, emptyBoxDecl] ["Box<long> b = empty_box<long>();", "b.v = 5000000000;", say "{b.v}"] ["5000000000"],
  { written "only_size_of" [spotDecl] ["uint a = size_of<long>();", "uint b = size_of<Spot>();", "Spot s = Spot{x: 1, y: 2};", say "{a} {b} {s.y}"] ["8 16 2"] with
    imports := ["std::mem::{size_of}"] } ]

end CmVerify.Items.Cm.Gen01
