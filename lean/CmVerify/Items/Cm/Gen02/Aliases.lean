import CmVerify.Items.Cm.Gen02.Methods

/-!
# CM-GEN-02 の、型の別名の検査

`typedef` の別名は元の型と同じ型なので（`Spec/GenericStruct.lean` の規則4）、期待値は、元の型を書いた検査と同じである。

- `field_`、`method_` などの名前の後ろに `_alias1` が付くもの: 別名を型引数に書いた特殊化（変数と仮引数の型は、元の型で書く。`field_` と `method_` は、19種類の型の別名、ほかの形は、7種類の型の別名で確かめる）
- `_alias2` が付くもの: 別名の別名を型引数に書いた特殊化
- `same_`: 別名を書いた特殊化と、元の型を書いた特殊化の間の、代入、受け渡し、ポインタ、スライス
- `whole_name_`: 特殊化そのものに付けた別名（`typedef Longs = Cell<long>;`）を、変数、リテラル、仮引数、戻り値、ポインタ、フィールド、要素、グローバル変数に使う
- `inside_`: メソッドの仮引数と戻り値の型に書いた別名
-/

namespace CmVerify.Items.Cm.Gen02

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.GenericStruct (Aliases same)
open Build

/-- 別名を付ける型 -/
def aliased : List Kind := [
  tiny, ushort, int, long, ulong, bool, char, float, double, text, ref, record "li" [long, int], record "l3" [long, ulong, long], slice "ints" int, tone, shape, either,
  array "arr_int3" int 3, box "box_long" long ]

/-- 全ての形の検査をする、別名を付ける型 -/
def aliasedFully : List Kind := [tiny, int, long, char, float, double, shape]

def aliasOf (k : Kind) : Arg := { kind := k, nicks := [s!"Al_{k.tag}"] }
def aliasOfAlias (k : Kind) : Arg := { kind := k, nicks := [s!"Al_{k.tag}", s!"Be_{k.tag}"] }

def aliasCases : List ExecCase :=
  aliased.flatMap (fun k => let g := aliasOf k; [fieldCase g, methodCase g])
    ++ aliasedFully.flatMap (fun k => let g := aliasOf k; [literalCase g, explicitCase g, passCase g, throughCase g, refsCase g, listCase g, rowsCase g, duoCase g, selfCase g, referCase g, wholeCase g, staticCase g, madeCase g, faceCase g, fromCase g, nestCase g])
    ++ [long, text].flatMap fun k => let g := aliasOfAlias k; [fieldCase g, passCase g, methodCase g]

/-! ## 別名を書いた特殊化と、元の型を書いた特殊化が、同じ型であること -/

def sameCase (k : Kind) : ExecCase :=
  let g := aliasOf k
  let s := cell g
  let t := cell (plain k)
  let (a, b) := k.picks
  let readDecl := fn s!"{k.ty} read_{k.tag}({t.ty} c)" ["return c.v;"]
  let writeDecl := fn s!"void write_{k.tag}({t.ty}* c, {t.ty} d)" ["*c = d;"]
  check s!"same_{k.tag}" (g.decls ++ [cellDecl, openDecl, readDecl, writeDecl]) do
    declare s "c"
    fill s "c" "c." a
    copy t "d" "c"
    display t "d" "d."
    put t "d" "d." "v" b true
    assign "c" "d"
    display s "c" "c."
    emit [s!"{k.ty} r0 = read_{k.tag}(c);", s!"{k.ty} r1 = open_cell(c);"]
    value k b "r0"
    value k b "r1"
    put t "d" "d." "v" a
    emit [s!"write_{k.tag}(&c, d);"]
    store "c" (← object "d")
    display s "c" "c."
    emit [s!"{t.ty}[] xs;", "xs.push(c);", s!"{t.ty} e = xs[0];"]
    value k a "e.v"

/-! ## 特殊化に付けた別名 -/

def wholeNames : List (Kind × String) := [(long, "Longs"), (text, "Texts"), (record "l3" [long, ulong, long], "Triples")]

def wholeNameCases : List ExecCase := wholeNames.flatMap fun (k, n) =>
  let g := plain k
  let s : Special := { cell g with ty := n }
  let (a, b) := k.picks
  let decls := cellDecls g ++ [s!"typedef {n} = {applied "Cell" [g]};"]
  [ check s!"whole_name_local_{k.tag}" decls do
      declare s "c"
      display s "c" "c."
      fill s "c" "c." a
      display s "c" "c."
      emit [s!"c.set({k.run b});", s!"{k.ty} r = c.get();"]; became "c" b
      value k b "r"
      copy (cell g) "d" "c"
      display s "d" "d."
      emit [say (hole ("__sizeof__(" ++ n ++ ")"))]
      expect (toString s.size),
    check s!"whole_name_literal_{k.tag}" decls do
      literal s "p" n [outer1.1, a, outer1.2]
      literal s "q" "" [outer2.1, b, outer2.2]
      literal s "r" "Cell" [outer2.1, a, outer1.2]
      display s "p" "p."
      display s "q" "q."
      display s "r" "r.",
    check s!"whole_name_pass_{k.tag}" (decls ++ [fn s!"{n} renew_{k.tag}({n} c, {k.ty} v)" ["c.v = v;", "return c;"]]) do
      declare s "c"
      fill s "c" "c." a
      emit [s!"{n} d = renew_{k.tag}(c, {k.run b});"]
      store "d" ((← object "c").set "v" (some b))
      display s "c" "c."
      display s "d" "d.",
    check s!"whole_name_pointer_{k.tag}" (decls ++ [fn s!"void store_{k.tag}({n}* c, {n} d)" ["*c = d;"]]) do
      declare s "c"
      fill s "c" "c." a
      declare s "d"
      emit [s!"store_{k.tag}(&d, c);"]
      store "d" (← object "c")
      display s "d" "d.",
    check s!"whole_name_field_{k.tag}" (decls ++ [s!"struct Holds_{k.tag} \{ tiny first; {n} mid; long last; }"]) do
      declare s "c"
      fill s "c" "c." a
      emit [s!"Holds_{k.tag} h;", "h.last = 7000000010;", "h.mid = c;", s!"{n} d = h.mid;"]
      store "d" (← object "c")
      display s "d" "d."
      emit [say "{h.first} {h.last}"]
      expect "0 7000000010",
    check s!"whole_name_array_{k.tag}" decls do
      declare s "c"
      fill s "c" "c." b
      emit [s!"{n}[2] cs;", "cs[1] = c;", s!"{n}[] xs;", "xs.push(c);"]
      store "cs[0]" (blank s)
      store "cs[1]" (← object "c")
      display s "cs[0]" "cs[0]."
      display s "cs[1]" "cs[1]."
      display s "c" "xs[0].",
    check s!"whole_name_global_{k.tag}" (decls ++ [s!"{n} g_{k.tag} = Cell\{before: 5, v: {k.lit a}, after: 6};"]) do
      emit [say ("{g_" ++ k.tag ++ ".before} " ++ k.view s!"g_{k.tag}.v" ++ " {g_" ++ k.tag ++ ".after}"), s!"g_{k.tag}.set({k.run b});", say ("{g_" ++ k.tag ++ ".before} " ++ k.view s!"g_{k.tag}.v" ++ " {g_" ++ k.tag ++ ".after}")]
      expect s!"5 {k.shown a} 6"
      expect s!"5 {k.shown b} 6" ]

/-! ## メソッドの仮引数と戻り値の型に書いた別名 -/

def clerkDecls : List String := ["struct Clerk {}", fn "impl Clerk" ["static long twice(long v) { return v * 2; }", "static string shout(string s) { return s + \"!\"; }"]]

/-- 1つのメソッドの検査（別名とメソッドを、検査ごとの名前の構造体に置く） -/
def insideCase (name : String) (aliases : List String) (method : String) (body : List String) (expect : String) : ExecCase :=
  written s!"inside_{name}" (clerkDecls ++ aliases ++ [s!"struct Tag_{name}<A> \{ A v; }", fn s!"impl<A> Tag_{name}<A>" [method]]) (s!"Tag_{name}<int> t = Tag_{name}\{v: 1};" :: body) [expect]

def handle : String := "typedef Handle = long;"
def placeDecls : List String := ["struct Place { int x; long y; }", "typedef Position = Place;"]

def insideCases : List ExecCase := [
  insideCase "scalar" [handle] "long scalar(Handle id) { return Clerk::twice(id); }" ["long n = 3000000007;", "long r = t.scalar(n);", say "{r}"] "6000000014",
  insideCase "text" ["typedef Label = string;"] "string text(Label s) { return \"<\" + s + \">\"; }" ["string s = \"bob\";", "string r = t.text(s);", say "{r}"] "<bob>",
  insideCase "field" placeDecls "long field(Position p) { return p.y + p.x; }" ["Place p = Place{x: 5, y: 7000000000};", "long r = t.field(p);", say "{r}"] "7000000005",
  insideCase "slice" ["typedef Numbers = int[];"] "int total(Numbers xs) { int sum = 0; for (int i = 0; i < xs.len(); i++) { sum = sum + xs[i]; } return sum; }" ["int[] xs = [1, 20, 300];", "int r = t.total(xs);", say "{r}"] "321",
  insideCase "back" [handle] "Handle back(long v) { return v + 1; }" ["long r = t.back(3000000007);", say "{r}"] "3000000008",
  insideCase "back_argument" [handle] "Handle back(long v) { return v + 1; }" ["long r = Clerk::twice(t.back(3000000007));", say "{r}"] "6000000016",
  insideCase "spot" placeDecls "Position spot(long v) { Position p = Place{x: 7, y: v}; return p; }" ["Place p = t.spot(7000000003);", say "{p.x} {p.y}"] "7 7000000003",
  insideCase "spot_field" placeDecls "Position spot(long v) { Position p = Place{x: 7, y: v}; return p; }" ["long r = t.spot(7000000003).y;", say "{r}"] "7000000003",
  insideCase "static" [handle] "static long fixed(Handle id) { return Clerk::twice(id); }" ["long n = 3000000007;", "long r = Tag_static<int>::fixed(n);", say "{r}"] "6000000014",
  insideCase "local" [handle] "static long local(Handle id) { long v = id; return Clerk::twice(v); }" ["long n = 3000000007;", "long r = Tag_local<int>::local(n);", say "{r}"] "6000000014" ]

-- 規則4のとおり、別名を型引数に書いた特殊化は、元の型を書いた特殊化と同じ型である
#guard aliased.all fun k =>
  let g := aliasOf k
  let table : Aliases := (g.nicks.zip (k.spec :: g.nicks.map .named))
  same table (.app "Cell" (.named g.text)) (.app "Cell" k.spec) && !same table (.app "Cell" (.named g.text)) (.app "Cell" (.pointer k.spec))
#guard [long, text].all fun k =>
  let g := aliasOfAlias k
  same (g.nicks.zip (k.spec :: g.nicks.map .named)) (.app "Cell" (.named g.text)) (.app "Cell" k.spec)

end CmVerify.Items.Cm.Gen02
