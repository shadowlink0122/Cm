import CmVerify.Items.Cm.Gen01.Shapes
import CmVerify.Spec.Generic.Test

/-!
# CM-GEN-01 の、コンパイルエラーになる呼び出しの検査

呼び出しを、ジェネリック関数の宣言（`Sig`）、明示した型引数、実引数の並びで表し、`Spec/Generic.lean` の `infer` に渡す。

- `infer` がエラーになる呼び出しは、`reject_` の検査にする（文書が文面を定めている診断は、その文面が出ることを確かめる）
- `infer` が受け付ける呼び出しは、`accept_` の検査にする（同じ関数、同じ変数を使い、拒否の理由が呼び出しの誤りだけであることを確かめる）
-/

namespace CmVerify.Items.Cm.Gen01

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec
open CmVerify.Spec.Generic

/-! ## 呼び出しに使う関数と変数 -/

/-- 関数の宣言と、その型 -/
structure Callee where
  sig : Sig
  decl : String
  deriving Inhabited

def tparam (n : String) : Ty := .param n
def named (n : String) : Ty := .named n

def secondOf : Callee := ⟨⟨"second", ["T"], [tparam "T", tparam "T"], tparam "T"⟩, secondDecl⟩
def sameOf : Callee := ⟨⟨"same", ["T"], [tparam "T"], tparam "T"⟩, sameDecl⟩
def copyOf : Callee := ⟨⟨"copy_to", ["T"], [.pointer (tparam "T"), .pointer (tparam "T")], named "void"⟩, "<T> void copy_to(T* dst, T* src) { *dst = *src; }"⟩
def putOf : Callee := ⟨⟨"put", ["T"], [.pointer (tparam "T"), tparam "T"], named "void"⟩, putDecl⟩
def frontOf : Callee := ⟨⟨"front", ["T"], [tparam "T", .slice (tparam "T")], tparam "T"⟩, "<T> T front(T v, T[] xs) { return xs[0]; }"⟩
def backOf : Callee := ⟨⟨"back", ["T"], [.slice (tparam "T"), tparam "T"], tparam "T"⟩, "<T> T back(T[] xs, T v) { return v; }"⟩
def atOf : Callee := ⟨⟨"at", ["T"], [.slice (tparam "T"), named "int"], tparam "T"⟩, atDecl⟩
def openOf : Callee := ⟨⟨"open_box", ["T"], [.app "Box" (tparam "T"), tparam "T"], tparam "T"⟩, "<T> T open_box(Box<T> b, T v) { return v; }"⟩
def boxesOf : Callee := ⟨⟨"boxes", ["T"], [.app "Box" (tparam "T"), .app "Box" (tparam "T")], tparam "T"⟩, "<T> T boxes(Box<T> a, Box<T> b) { return b.v; }"⟩
def twinsOf : Callee := ⟨⟨"twins", ["T"], [.app2 "Pair" (tparam "T") (tparam "T")], tparam "T"⟩, "<T> T twins(Pair<T, T> p) { return p.second; }"⟩
def applyOf : Callee := ⟨⟨"apply", ["T"], [.func (tparam "T") (tparam "T"), tparam "T"], tparam "T"⟩, "<T> T apply(T*(T) f, T v) { return f(v); }"⟩
def crossOf : Callee := ⟨⟨"cross", ["A", "B"], [tparam "A", tparam "B"], tparam "B"⟩, crossDecl⟩
def mapvOf : Callee := ⟨⟨"mapv", ["T", "U"], [.slice (tparam "T"), .func (tparam "U") (tparam "T")], .slice (tparam "U")⟩,
  fn "<T, U> U[] mapv(T[] xs, U*(T) f)" ["U[] out = [];", "for (int i = 0; i < xs.len(); i++) {", "    out.push(f(xs[i]));", "}", "return out;"]⟩

/-- 実引数（意味論での実引数と、ソースでの式） -/
structure Actual where
  arg : Arg
  source : String
  deriving Inhabited

def ofType (t : Ty) (name : String) : Actual := ⟨.typed t, name⟩

/-- 全ての検査で共通の変数（値は、変数ごとに違う） -/
def scope : List String := [
  "int i = 3;", "long l = 40;", "double d = 5.5;", "bool b = true;", "string s = \"six\";", "char c = 'c';", "Spot p = Spot{x: 8, y: 9};",
  "int[] xs = [10, 11];", "long[] ls = [120, 130];", "Box<int> bi;", "bi.v = 14;", "Box<long> bl;", "bl.v = 15;",
  "Pair<int, long> il;", "il.first = 16;", "il.second = 17;", "Pair<int, int> ii;", "ii.first = 18;", "ii.second = 19;" ]

def scopeDecls : List String := ["struct Spot { int x; long y; }", boxDecl, pairDecl, "int inc(int a) { return a + 1; }", "long linc(long a) { return a + 2; }", "double half(int a) { return a * 0.5; }"]

def tySpot : Ty := named "Spot"
def vi := ofType (named "int") "i"
def vl := ofType (named "long") "l"
def vd := ofType (named "double") "d"
def vb := ofType (named "bool") "b"
def vs := ofType (named "string") "s"
def vc := ofType (named "char") "c"
def vp := ofType tySpot "p"
def vxs := ofType (.slice (named "int")) "xs"
def vls := ofType (.slice (named "long")) "ls"
def vbi := ofType (.app "Box" (named "int")) "bi"
def vbl := ofType (.app "Box" (named "long")) "bl"
def vil := ofType (.app2 "Pair" (named "int") (named "long")) "il"
def vii := ofType (.app2 "Pair" (named "int") (named "int")) "ii"
def vinc := ofType (.func (named "int") (named "int")) "inc"
def vlinc := ofType (.func (named "long") (named "long")) "linc"
def vhalf := ofType (.func (named "double") (named "int")) "half"
/-- 変数のアドレス -/
def addr (a : Actual) : Actual := match a.arg with
  | .typed t => ⟨.typed (.pointer t), "&" ++ a.source⟩
  | _ => a
def one : Actual := ⟨.int 1, "1"⟩
def big : Actual := ⟨.int 3000000000, "3000000000"⟩
def realOne : Actual := ⟨.real, "1.5"⟩
def word2 : Actual := ⟨.typed (named "string"), "\"two\""⟩
def yes : Actual := ⟨.typed (named "bool"), "true"⟩
def nothing : Actual := ⟨.null, "null"⟩
def anonSpot : Actual := ⟨.anon, "{x: 1, y: 2}"⟩

/-- 呼び出し -/
structure Call where
  tag : String
  callee : Callee
  explicit : List Ty := []
  args : List Actual
  /-- 受け付ける呼び出しの、結果の出力の文（`@` を呼び出しに置き換える）と、その行 -/
  shows : List String := []
  expect : List String := []
  deriving Inhabited

namespace Call

def source (c : Call) : String :=
  let given := if c.explicit.isEmpty then "" else "<" ++ ", ".intercalate (c.explicit.map (·.text)) ++ ">"
  s!"{c.callee.sig.name}{given}({", ".intercalate (c.args.map (·.source))})"

def result (c : Call) : Except Failure (List Ty) := infer c.callee.sig c.explicit (c.args.map (·.arg))

def decls (c : Call) : List String := scopeDecls ++ [c.callee.decl]

/-- 拒否される検査（呼び出しだけの文を書く） -/
def reject (c : Call) : ExecCase :=
  let text := match c.result with
    | .error e => (e.text c.callee.sig.name).toList
    | .ok _ => []
  { name := s!"reject_{c.tag}", decls := c.decls, body := scope ++ [c.source ++ ";"], expect := [], ending := .reject (["error: ", " --> "] ++ text) }

/-- 受け付けられる検査 -/
def accept (c : Call) : ExecCase :=
  { name := s!"accept_{c.tag}", decls := c.decls, body := scope ++ c.shows.map (·.replace "@" c.source), expect := lines c.expect }

end Call

/-! ## 呼び出しの表 -/

/-- 束縛が食い違う呼び出し、束縛できない呼び出し -/
def wrongCalls : List Call := [
  -- 型パラメータそのものの位置で、変換できない
  { tag := "int_string", callee := secondOf, args := [vi, vs] }, { tag := "string_int", callee := secondOf, args := [vs, vi] },
  { tag := "int_struct", callee := secondOf, args := [vi, vp] }, { tag := "struct_int", callee := secondOf, args := [vp, vi] },
  { tag := "double_string", callee := secondOf, args := [vd, vs] }, { tag := "int_bool", callee := secondOf, args := [vi, vb] },
  { tag := "bool_int", callee := secondOf, args := [vb, vi] }, { tag := "int_char", callee := secondOf, args := [vi, vc] },
  { tag := "char_int", callee := secondOf, args := [vc, vi] }, { tag := "struct_string", callee := secondOf, args := [vp, vs] },
  -- リテラルは、変数より先に書いても、束縛の元にならない
  { tag := "one_text", callee := secondOf, args := [one, word2] }, { tag := "text_one", callee := secondOf, args := [word2, one] },
  { tag := "real_text", callee := secondOf, args := [realOne, vs] }, { tag := "true_one", callee := secondOf, args := [yes, one] },
  { tag := "one_struct", callee := secondOf, args := [one, vp] },
  -- 型の内側では、数値の型どうしでも変換しない
  { tag := "pointers", callee := copyOf, args := [addr vi, addr vl] }, { tag := "pointers_back", callee := copyOf, args := [addr vl, addr vi] },
  { tag := "pointers_double", callee := copyOf, args := [addr vd, addr vi] }, { tag := "value_slice", callee := frontOf, args := [vi, vls] },
  { tag := "value_slice_back", callee := frontOf, args := [vl, vxs] }, { tag := "slice_value", callee := backOf, args := [vxs, vs] },
  { tag := "pointer_value", callee := putOf, args := [addr vi, vs] }, { tag := "box_value", callee := openOf, args := [vbi, vs] },
  { tag := "boxes", callee := boxesOf, args := [vbi, vbl] }, { tag := "twins", callee := twinsOf, args := [vil] },
  { tag := "apply", callee := applyOf, args := [vinc, vs] }, { tag := "apply_mixed", callee := applyOf, args := [vhalf, vi] },
  { tag := "mapv_long", callee := mapvOf, args := [vls, vinc] },
  -- 明示した型引数と、実引数の食い違い
  { tag := "given_text", callee := secondOf, explicit := [named "int"], args := [one, word2] },
  { tag := "given_string", callee := secondOf, explicit := [named "string"], args := [vs, vi] },
  { tag := "given_struct", callee := sameOf, explicit := [tySpot], args := [vi] },
  { tag := "given_pointer", callee := copyOf, explicit := [named "long"], args := [addr vi, addr vi] },
  { tag := "given_slice", callee := atOf, explicit := [named "long"], args := [vxs, vi] },
  { tag := "given_box", callee := boxesOf, explicit := [named "long"], args := [vbi, vbi] },
  { tag := "given_func", callee := mapvOf, explicit := [named "int", named "double"], args := [vxs, vinc] },
  -- 束縛できない
  { tag := "null_func", callee := mapvOf, args := [vxs, nothing] }, { tag := "anonymous", callee := sameOf, args := [anonSpot] },
  -- 型パラメータの無い仮引数は、ジェネリックでない関数と同じ規則で検査する
  { tag := "plain_param", callee := atOf, args := [vxs, vs] } ]

/-- 受け付ける呼び出し（`wrongCalls` と同じ関数と変数を使う） -/
def rightCalls : List Call := [
  { tag := "same_types", callee := secondOf, args := [vs, vs], shows := ["string r = @;", say "{r}"], expect := ["six"] },
  { tag := "widen", callee := secondOf, args := [vd, vi], shows := ["double r = @;", say "{r}"], expect := ["3"] },
  { tag := "narrow", callee := secondOf, args := [vi, vl], shows := ["int r = @;", say "{r}"], expect := ["40"] },
  { tag := "literal", callee := secondOf, args := [vl, one], shows := ["long r = @;", say "{r}"], expect := ["1"] },
  { tag := "literal_first", callee := secondOf, args := [one, vl], shows := ["long r = @;", say "{r}"], expect := ["40"] },
  { tag := "anonymous", callee := secondOf, args := [vp, anonSpot], shows := ["Spot r = @;", say "{r.x} {r.y}"], expect := ["1 2"] },
  { tag := "struct", callee := secondOf, args := [vp, vp], shows := ["Spot r = @;", say "{r.x} {r.y}"], expect := ["8 9"] },
  { tag := "pointers", callee := copyOf, args := [addr vi, addr vi], shows := ["@;", say "{i}"], expect := ["3"] },
  { tag := "value_slice", callee := frontOf, args := [vi, vxs], shows := ["int r = @;", say "{r}"], expect := ["10"] },
  { tag := "slice_value", callee := backOf, args := [vls, vi], shows := ["long r = @;", say "{r}"], expect := ["3"] },
  { tag := "pointer_value", callee := putOf, args := [addr vl, vi], shows := ["@;", say "{l}"], expect := ["3"] },
  { tag := "box_value", callee := openOf, args := [vbl, vi], shows := ["long r = @;", say "{r}"], expect := ["3"] },
  { tag := "boxes", callee := boxesOf, args := [vbl, vbl], shows := ["long r = @;", say "{r}"], expect := ["15"] },
  { tag := "twins", callee := twinsOf, args := [vii], shows := ["int r = @;", say "{r}"], expect := ["19"] },
  { tag := "apply", callee := applyOf, args := [vlinc, vi], shows := ["long r = @;", say "{r}"], expect := ["5"] },
  { tag := "mapv", callee := mapvOf, args := [vxs, vhalf], shows := ["double[] r = @;", say "{r.len()} {r[0]} {r[1]}"], expect := ["2 5 5.5"] },
  { tag := "mapv_long", callee := mapvOf, args := [vls, vlinc], shows := ["long[] r = @;", say "{r.len()} {r[0]} {r[1]}"], expect := ["2 122 132"] },
  { tag := "given", callee := secondOf, explicit := [named "long"], args := [vi, vi], shows := ["long r = @;", say "{r}"], expect := ["3"] },
  { tag := "given_struct", callee := sameOf, explicit := [tySpot], args := [vp], shows := ["Spot r = @;", say "{r.x} {r.y}"], expect := ["8 9"] },
  { tag := "given_pointer", callee := copyOf, explicit := [named "int"], args := [addr vi, addr vi], shows := ["@;", say "{i}"], expect := ["3"] },
  { tag := "given_slice", callee := atOf, explicit := [named "int"], args := [vxs, one], shows := ["int r = @;", say "{r}"], expect := ["11"] },
  { tag := "given_box", callee := boxesOf, explicit := [named "int"], args := [vbi, vbi], shows := ["int r = @;", say "{r}"], expect := ["14"] },
  { tag := "given_func", callee := mapvOf, explicit := [named "int", named "double"], args := [vxs, vhalf], shows := ["double[] r = @;", say "{r.len()} {r[1]}"], expect := ["2 5.5"] },
  { tag := "given_two", callee := crossOf, explicit := [named "long", named "double"], args := [vi, vi], shows := ["double r = @;", say "{r / 2}"], expect := ["1.5"] } ]

-- 表の呼び出しは、どれも意図した結果になる
#guard wrongCalls.all fun c => match c.result with | .error _ => true | .ok _ => false
#guard rightCalls.all fun c => match c.result with | .ok _ => true | .error _ => false

/-- 関数ごとに、受け付ける呼び出しがある -/
def controlled : Bool := wrongCalls.all fun c => rightCalls.any fun r => r.callee.sig.name == c.callee.sig.name
#guard controlled

/-! ## 型引数と実引数の個数、型の名前の誤り -/

/-- 書いたままの文が拒否される検査 -/
def refused (name : String) (decls : List String) (statement : String) : ExecCase :=
  { name := s!"reject_{name}", decls := scopeDecls ++ decls, body := scope ++ [statement], expect := [], ending := .reject ["error: ", " --> "] }

def writtenRejects : List ExecCase := [
  refused "too_many" [secondDecl] "int r = second<int, long>(i, i);", refused "too_few" [crossDecl] "long r = cross<int>(i, l);",
  refused "unknown_type" [sameDecl] "int r = same<Nope>(i);", refused "missing_argument" [secondDecl] "int r = second(i);",
  refused "extra_argument" [secondDecl] "int r = second(i, i, i);" ]

def rejectCases : List ExecCase := wrongCalls.map (·.reject) ++ writtenRejects
def acceptCases : List ExecCase := rightCalls.map (·.accept)

end CmVerify.Items.Cm.Gen01
