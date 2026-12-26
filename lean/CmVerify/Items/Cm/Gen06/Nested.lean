import CmVerify.Items.Cm.Gen06.Places

/-!
# CM-GEN-06 の、ネスト、別名、境界と、そのほかの形の検査

- `custom_`、`custom_generic_`、`custom_deep_`: フィールドの構造体が、同じインターフェースを自分で実装しているとき（その実装の結果を使う）
- `bare_`: フィールドの構造体が `Eq` を実装していないとき（構造として比べ、`string` は内容で比べる）
- `alias_`: フィールドの型を `typedef` の別名で書いた構造体
- `bound_`: 自動実装を、境界つきのジェネリック関数から使う
- `wide_`: 8個のフィールドの構造体（1つだけが違う値と、辞書式の順序）
- `stale_`、`pad_`、`zero_`: 等値の結果に影響してはいけないもの（ユニオンに残った前の値、スライスの容量、詰め物、浮動小数の `0.0` と `-0.0`）と、`NaN`
- `mixed`、`self_equal`、`private_`、`later_`、`space_`: ほかの実装との併用、メソッドの中の `self == o`、`private` のフィールド、後で宣言した型、名前空間の中の構造体
- `names`、`marks`、`unit`: 作られる実装の中の名前と同じ名前、波かっこや引用符を含む文字列、フィールドの無い構造体
-/

namespace CmVerify.Items.Cm.Gen06

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec
open CmVerify.Spec.Derive (Trait FieldTy Value derivable)

/-- `x` と `y` は等しい値（別々に作る）、`z` は違う値の変数にして、インターフェースを使う検査 -/
def three (name : String) (t : Trait) (r : Reader) (decls : List String) (x y z : String) (a b : Value) : ExecCase :=
  let ls := employ r t "x" "y" "z" a b
  written name decls ([s!"{r.ty} x = {x};", s!"{r.ty} y = {y};", s!"{r.ty} z = {z};"] ++ ls.map (·.1)) (ls.filterMap (·.2))

/-! ## 自分で実装した構造体 -/

/-- `key` だけを見る構造体（順序は `key` の逆、ハッシュは `key * 1000`、文字列は独自の形）。`note` は、結果に影響しない -/
def markDecls (t : Trait) : List String :=
  let name := s!"Mark_{t.name}"
  let impl := fun (head : String) (e : String) => "\n".intercalate ([s!"impl {name} for {t.name} \{"] ++ indent ((fn head [s!"return {e};"]).splitOn "\n") ++ ["}"])
  [s!"struct {name} \{ int key; int note; }",
    match t with
    | .eq => impl s!"operator bool ==({name} o)" "self.key == o.key"
    | .ord => impl s!"operator bool <({name} o)" "self.key > o.key"
    | .hash => impl "int hash()" "self.key * 1000"
    | .debug => impl "string debug()" "\"<{self.key}>\""
    | .display => impl "string toString()" "\"key {self.key}\""
    | .clone => impl s!"{name} clone()" "self"]

/-- 自分で実装した構造体の代わりに、その実装と同じ結果になる値を置く -/
def markValue (t : Trait) (key : Int) : Value :=
  match t with
  | .eq | .clone => .int .int key
  | .ord => .int .int (-key)
  | .hash => .int .int (key * 1000)
  | .debug => .text s!"<{key}>"
  | .display => .text s!"key {key}"

private def noReader (ty : String) : Reader := { ty, view := fun e => e, shown := fun _ => "?" }

/-- `x` と `y` は `note` だけが違い、`z` は `key` が小さくて、後ろのフィールドが大きい -/
def customCases : List ExecCase := [Trait.eq, .ord, .hash, .debug, .display].flatMap fun t =>
  let low := t.name.toLower
  let mark := fun (key note : Nat) => s!"Mark_{t.name}\{key: {key}, note: {note}}"
  let value := fun (base : String) (wrap : Value → Value) (key b : Int) => Value.record base ["a", "i", "b"] [.int .int 1, wrap (markValue t key), .int .int b]
  let direct := s!"Keep_{t.name}"
  let generic := s!"KeepOf_{t.name}"
  let deep := s!"Deep_{t.name}"
  [ three s!"custom_{low}" t (noReader direct) (markDecls t ++ [derived [t] ++ s!"struct {direct} \{ int a; Mark_{t.name} i; int b; }"])
      s!"\{a: 1, i: {mark 5 1}, b: 2}" s!"\{a: 1, i: {mark 5 9}, b: 2}" s!"\{a: 1, i: {mark 4 1}, b: 9}" (value direct id 5 2) (value direct id 4 9),
    three s!"custom_generic_{low}" t (noReader s!"{generic}<Mark_{t.name}>") (markDecls t ++ [derived [t] ++ s!"struct {generic}<T> \{ int a; T i; int b; }"])
      s!"\{a: 1, i: {mark 5 1}, b: 2}" s!"\{a: 1, i: {mark 5 9}, b: 2}" s!"\{a: 1, i: {mark 4 1}, b: 9}" (value generic id 5 2) (value generic id 4 9),
    three s!"custom_deep_{low}" t (noReader deep) (markDecls t ++ [derived [t] ++ s!"struct Middle_{t.name} \{ Mark_{t.name} m; }", derived [t] ++ s!"struct {deep} \{ int a; Middle_{t.name} i; int b; }"])
      s!"\{a: 1, i: Middle_{t.name}\{m: {mark 5 1}}, b: 2}" s!"\{a: 1, i: Middle_{t.name}\{m: {mark 5 9}}, b: 2}" s!"\{a: 1, i: Middle_{t.name}\{m: {mark 4 1}}, b: 9}"
      (value deep (fun v => .record s!"Middle_{t.name}" ["m"] [v]) 5 2) (value deep (fun v => .record s!"Middle_{t.name}" ["m"] [v]) 4 9) ]

/-! ## `Eq` を実装していない構造体 -/

def bareCases : List ExecCase :=
  let joined := fn "string joined(string a, string b)" ["return a + b;"]
  let check := fun (name : String) (decls : List String) (ty : String) (x y z : String) =>
    written s!"bare_{name}" decls [s!"{ty} x = {x};", s!"{ty} y = {y};", s!"{ty} z = {z};", say "{x == y} {x == z} {x != y} {z != x}"] ["true false false true"]
  [ check "plain" ["struct Bare_plain { short p; long q; }", "#[derive(Eq)]\nstruct Over_plain { int a; Bare_plain i; int b; }"] "Over_plain"
      "{a: 1, i: Bare_plain{p: (2 as short), q: 5}, b: 3}" "{a: 1, i: Bare_plain{p: (2 as short), q: 5}, b: 3}" "{a: 1, i: Bare_plain{p: (2 as short), q: 4294967301}, b: 3}",
    check "text" [joined, "struct Bare_text { string s; int n; }", "#[derive(Eq)]\nstruct Over_text { int a; Bare_text i; int b; }"] "Over_text"
      "{a: 1, i: Bare_text{s: \"abc\", n: 5}, b: 3}" "{a: 1, i: Bare_text{s: joined(\"ab\", \"c\"), n: 5}, b: 3}" "{a: 1, i: Bare_text{s: joined(\"ab\", \"d\"), n: 5}, b: 3}",
    check "deep" [joined, "struct Low_deep { string s; long n; }", "struct Bare_deep { tiny t; Low_deep l; }", "#[derive(Eq)]\nstruct Over_deep { int a; Bare_deep i; int b; }"] "Over_deep"
      "{a: 1, i: Bare_deep{t: (7 as tiny), l: Low_deep{s: \"abc\", n: 5}}, b: 3}" "{a: 1, i: Bare_deep{t: (7 as tiny), l: Low_deep{s: joined(\"a\", \"bc\"), n: 5}}, b: 3}" "{a: 1, i: Bare_deep{t: (7 as tiny), l: Low_deep{s: \"abc\", n: 6}}, b: 3}",
    check "generic" [joined, "struct Bare_generic { string s; int n; }", "#[derive(Eq)]\nstruct OverOf<T> { int a; T i; int b; }"] "OverOf<Bare_generic>"
      "{a: 1, i: Bare_generic{s: \"abc\", n: 5}, b: 3}" "{a: 1, i: Bare_generic{s: joined(\"ab\", \"c\"), n: 5}, b: 3}" "{a: 1, i: Bare_generic{s: \"abc\", n: 6}, b: 3}" ]

/-! ## `typedef` の別名 -/

/-- フィールドの型を別名で書く -/
def nicked (f : Field) : Field := { f with tag := s!"alias_{f.tag}", ty := s!"Alias_{f.tag}", uses := f.uses ++ [s!"typedef Alias_{f.tag} = {f.ty};"] }

/-- 1つの検査に使う、指定したインターフェースだけを自動実装した構造体 -/
def only (ts : List Trait) (f : Field) : Host :=
  let name := s!"Rec_{f.tag}"
  { tag := f.tag, ty := name, base := name, field := f, decl := derived ts ++ s!"struct {name} \{ tiny a; {f.ty} f; long b; }" }

private def tagged (tags : List String) : List Field := fields.filter fun f => tags.contains f.tag

/-- 比較（全ての型）と、構造体と特殊化の別名の、そのほかのメソッド -/
def aliasCases : List ExecCase :=
  (tagged ["int", "ulong", "char", "double", "string", "inner", "level", "ints", "texts", "slice", "cell_int"]).flatMap (fun f =>
    let h := only [.eq] (nicked f)
    [compareCase .eq h, compareCase .ne h]) ++
  (tagged ["int", "ulong", "char", "double", "string", "inner", "level", "cell_int"]).flatMap (fun f =>
    let h := only [.ord] (nicked { f with tag := f.tag ++ "_ord" })
    [compareCase .lt h, compareCase .ge h]) ++
  (tagged ["inner", "cell_int"]).flatMap fun f => let h := only [.hash, .debug, .display] (nicked { f with tag := f.tag ++ "_text" }); [hashCase h, debugCase h, displayCase h]

/-- 組み込みの型の別名の、`hash()`、`debug()`、`toString()`（今の `cm` では、コンパイルできない） -/
def aliasMethodCases : List ExecCase :=
  let one := fun (tag : String) (t : Trait) (c : Host → ExecCase) => (tagged [tag]).map fun f => c (only [t] (nicked { f with tag := s!"{f.tag}_only" }))
  one "int" .hash hashCase ++ one "ints" .hash hashCase ++ one "level" .debug debugCase ++ one "string" .debug debugCase ++ one "char" .display displayCase ++ one "double" .display realDisplayCase

/-! ## 境界 -/

/-- 境界つきのジェネリック関数を通して、インターフェースを使う検査 -/
def boundCase (t : Trait) (h : Host) (clone : Reader := noReader h.ty) : ExecCase :=
  let (a, b) := (h.make 1 0 5, h.make 1 1 5)
  let w := h.tag
  let name := s!"bound_{t.name.toLower}_{w}"
  let start := [s!"{h.ty} x = {a.1};", s!"{h.ty} y = {a.1};", s!"{h.ty} z = {b.1};"]
  let compare := fun (ops : List (String × CmpOp)) =>
    let names := ops.map fun (n, op) => (s!"{n}_{w}", op)
    let pairs : List (String × String × Value × Value) := [("x", "y", a.2, a.2), ("x", "z", a.2, b.2), ("z", "x", b.2, a.2)]
    written name (h.decls ++ names.map fun (n, op) => fn s!"<T: {t.name}> bool {n}(T p, T q)" [s!"return p {op.symbol} q;"])
      (start ++ names.map fun (n, _) => say (" ".intercalate (pairs.map fun (l, r, _, _) => hole s!"{n}({l}, {r})")))
      (names.map fun (_, op) => " ".intercalate (pairs.map fun (_, _, l, r) => verdict (Derive.cmp op l r)))
  let text := fun (n m : String) (r : Value → Option String) =>
    written name (h.decls ++ [fn s!"<T: {t.name}> string {n}_{w}(T p)" [s!"return p.{m}();"]]) (start ++ [s!"println({n}_{w}(x));", s!"println({n}_{w}(z));"]) [(r a.2).getD "?", (r b.2).getD "?"]
  match t with
  | .eq => compare [("same", .eq), ("differ", .ne)]
  | .ord => compare [("less", .lt), ("more", .gt), ("most", .le), ("least", .ge)]
  | .hash => written name (h.decls ++ [fn s!"<T: Hash> int digest_{w}(T p)" ["return p.hash();"]]) (start ++ [say (hole s!"digest_{w}(x)" ++ " " ++ hole s!"digest_{w}(z)")])
      [" ".intercalate ([a.2, b.2].map fun v => ((Derive.hash v).map fun h => toString h.toInt).getD "?")]
  | .debug => text "dump" "debug" Derive.debug
  | .display => text "show" "toString" Derive.display
  | .clone => written name (h.decls ++ [fn s!"<T: Clone> T copy_{w}(T p)" ["return p.clone();"]]) (start ++ [s!"{h.ty} c = copy_{w}(x);", s!"{h.ty} d = copy_{w}(z);", say (clone.view "c" ++ " " ++ clone.view "d")]) [clone.shown a.2 ++ " " ++ clone.shown b.2]

/-- `f` が1つの値で表せる構造体の、値の読み方 -/
private def plainReader (h : Host) (shown : Value → String) : Reader :=
  { ty := h.ty, view := fun e => hole s!"{e}.a" ++ "/" ++ hole s!"{e}.f" ++ "/" ++ hole s!"{e}.b", shown := fun v => match v with | .record _ _ [.int _ a, f, .int _ b] => s!"{a}/{shown f}/{b}" | _ => "?" }

private def textOf (v : Value) : String := match v with | .text s => s | .int _ n => toString n | _ => "?"

def boundCases : List ExecCase :=
  let host := fun (t : Trait) (tag : String) => (tagged [tag]).map fun f => only [t] { f with tag := s!"{t.name.toLower}_{f.tag}" }
  (["int", "string", "inner", "level", "ints", "union", "slice"].flatMap fun tag => (host .eq tag).map (boundCase .eq)) ++
  (["long", "string", "inner", "level"].flatMap fun tag => (host .ord tag).map (boundCase .ord)) ++
  (["int", "string"].flatMap fun tag => (host .clone tag).map fun h => boundCase .clone h (plainReader h textOf)) ++
  (["int", "inner", "level", "ints"].flatMap fun tag => (host .hash tag).map (boundCase .hash)) ++
  (["int", "string", "inner", "level"].flatMap fun tag => (host .debug tag).map (boundCase .debug) ++ (host .display tag).map (boundCase .display))

/-- ジェネリック構造体の特殊化を、境界つきの関数へ渡す（今の `cm` では、コンパイルできない） -/
def boundGenericCases : List ExecCase := (tagged ["int"]).flatMap fun f => [boundCase .eq (generic .eq f), boundCase .debug (generic .debug f)]

/-! ## 8個のフィールド -/

def wideCases : List ExecCase :=
  let types : List (String × IntTy) := [("tiny", .tiny), ("long", .long), ("utiny", .utiny), ("int", .int), ("short", .short), ("ulong", .ulong), ("char", .char), ("uint", .uint)]
  let labels := (List.range types.length).map fun (i : Nat) => s!"f{i}"
  let base : List Int := [-3, 7000000000, 200, -70000, -300, 9000000000, 100, 3000000000]
  let decl := "#[derive(Eq, Ord, Hash, Debug, Display)]\nstruct Wide { " ++ " ".intercalate ((types.zip labels).map fun ((t, _), l) => s!"{t} {l};") ++ " }"
  let make := fn "Wide wide(int k)" ((types.zip labels).zipIdx.foldl (fun (ls : List String) (((t, _), l), i) => ls ++ [s!"w.{l} = {intSource t (base.getD i 0)};", s!"if (k == {i + 1}) \{ w.{l} = {intSource t (base.getD i 0 + 1)}; }", s!"if (k > 0 && k < {i + 1}) \{ w.{l} = {intSource t (base.getD i 0 - 1)}; }"]) ["Wide w;"] ++ ["return w;"])
  let value := fun (k : Nat) => Value.record "Wide" labels ((types.zip base).zipIdx.map fun (((_, t), v), i) => .int t (if k == i + 1 then v + 1 else if 0 < k && k < i + 1 then v - 1 else v))
  let only := fn "Wide wide_one(int k)" ("Wide w = wide(0);" :: (types.zip labels).zipIdx.map (fun (((t, _), l), i) => s!"if (k == {i + 1}) \{ w.{l} = {intSource t (base.getD i 0 + 1)}; }") ++ ["return w;"])
  let valueOne := fun (k : Nat) => Value.record "Wide" labels ((types.zip base).zipIdx.map fun (((_, t), v), i) => .int t (if k == i + 1 then v + 1 else v))
  let ks := List.range 9
  let compare := fun (name maker : String) (op : CmpOp) (value : Nat → Value) =>
    let rows : List (String × Value × Value) := (ks.map fun (k : Nat) => (s!"x {op.symbol} y{k}", value 0, value k)) ++ (ks.map fun (k : Nat) => (s!"y{k} {op.symbol} x", value k, value 0))
    written s!"wide_{name}" [decl, make, only] (["Wide x = wide(0);"] ++ (ks.map fun (k : Nat) => s!"Wide y{k} = {maker}({k});") ++ rows.map fun (e, _, _) => say (hole e)) (rows.map fun (_, a, b) => verdict (Derive.cmp op a b))
  [ compare "eq" "wide_one" .eq valueOne, compare "ne" "wide_one" .ne valueOne, compare "lt" "wide" .lt value, compare "le" "wide" .le value, compare "gt" "wide" .gt value, compare "ge" "wide" .ge value,
    written "wide_hash" [decl, make, only] (ks.map fun (k : Nat) => s!"println(wide_one({k}).hash());") (ks.map fun (k : Nat) => ((Derive.hash (valueOne k)).map fun h => toString h.toInt).getD "?"),
    written "wide_debug" [decl, make, only] ["Wide x = wide(0);", "println(x.debug());"] [(Derive.debug (value 0)).getD "?"],
    written "wide_display" [decl, make, only] ["Wide x = wide(0);", "println(x.toString());"] [(Derive.display (value 0)).getD "?"] ]

/-! ## 結果に影響してはいけないもの -/

def quietCases : List ExecCase :=
  let union := ["typedef Either = int | string | double;", "#[derive(Eq)]\nstruct Rec_either { tiny a; Either f; long b; }"]
  let slice := ["#[derive(Eq)]\nstruct Rec_grown { tiny a; int[] f; long b; }"]
  let pad := ["#[derive(Eq, Ord, Hash)]\nstruct Pad { tiny a; long b; tiny c; }",
    fn "void fill(Pad* p, int v)" ["utiny* q = p as utiny*;", "for (int i = 0; i < 24; i++) { q[i] = v as utiny; }", "p->a = 1 as tiny;", "p->b = 2;", "p->c = 3 as tiny;"]]
  let real := ["#[derive(Eq)]\nstruct Real { double d; float f; }", "#[derive(Eq)]\nstruct RealOf<T> { T d; int n; }", fn "double nothing(int n)" ["if (n > 0) { return nothing(n - 1); }", "return 0.0;"]]
  [ written "stale_union" union ["Either m = 1.5 as Either;", "m = \"a longer text\" as Either;", "m = 1 as Either;", "Rec_either x = {a: 1, f: m, b: 2};", "Rec_either y = {a: 1, f: (1 as Either), b: 2};", say "{x == y} {x != y}",
      "y.f = 2.5 as Either;", "y.f = 2 as Either;", say "{x == y}", "y.f = 1 as Either;", say "{x == y}"] ["true false", "false", "true"],
    written "stale_slice" slice ["Rec_grown x = {a: 1, f: [1, 2, 3], b: 2};", "Rec_grown y = {a: 1, f: [1], b: 2};", "for (int i = 2; i < 40; i++) { y.f.push(i); }", "while (y.f.len() > 3) { y.f.pop(); }", say "{x == y} {x != y}",
      "y.f.push(4);", say "{x == y}", "y.f.pop();", say "{x == y}"] ["true false", "false", "true"],
    written "pad_eq" pad ["Pad p;", "Pad q;", "fill(&p, 170);", "fill(&q, 85);", "Pad x = p;", "Pad y = q;", say "{x == y} {x != y}"] ["true false"],
    written "pad_ord" pad ["Pad p;", "Pad q;", "fill(&p, 170);", "fill(&q, 85);", "Pad x = p;", "Pad y = q;", say "{x < y} {y < x} {x <= y} {x >= y}"] ["false false true true"],
    written "pad_hash" pad ["Pad p;", "Pad q;", "fill(&p, 170);", "fill(&q, 85);", "Pad x = p;", "Pad y = q;", say "{x.hash() == y.hash()}"] ["true"],
    written "zero_sign" real ["double z = nothing(2);", "Real x = {d: z, f: 1.5 as float};", "Real y = {d: -z, f: 1.5 as float};", "RealOf<double> v = {d: z, n: 1};", "RealOf<double> w = {d: -z, n: 1};", say "{x == y} {x != y} {v == w} {v != w}"] ["true false true false"],
    written "zero_nan" real ["double z = nothing(2);", "double n = z / z;", "Real x = {d: n, f: 1.5 as float};", "RealOf<double> v = {d: n, n: 1};", say "{x == x} {x != x} {v == v} {v != v}"] ["false true false true"] ]

/-! ## ほかの宣言との組み合わせ -/

def otherCases : List ExecCase :=
  let hidden := fun (t : Trait) => s!"Hidden_{t.name}"
  let secret : List ExecCase := Trait.all.map fun t =>
    let reader : Reader := { ty := hidden t, view := fun e => hole s!"{e}.a" ++ "/" ++ hole s!"{e}.secret()" ++ "/" ++ hole s!"{e}.b", shown := fun v => match v with | .record _ _ [.int _ a, .int _ s, .int _ b] => s!"{a}/{s}/{b}" | _ => "?" }
    let value := fun (s : Int) => Value.record (hidden t) ["a", "s", "b"] [.int .int 1, .int .long s, .int .int 3]
    let ls := employ reader t "x" "y" "z" (value 5) (value 6)
    written s!"private_{t.name.toLower}" [derived [t] ++ s!"struct {hidden t} \{ int a; private long s; int b; }",
        "\n".intercalate ([s!"impl {hidden t} \{"] ++ indent ((fn "self(int a, long s, int b)" ["self.a = a;", "self.s = s;", "self.b = b;"]).splitOn "\n" ++ (fn "long secret()" ["return self.s;"]).splitOn "\n") ++ ["}"])]
      ([s!"{hidden t} x(1, 5, 3);", s!"{hidden t} y(1, 5, 3);", s!"{hidden t} z(1, 6, 3);"] ++ ls.map (·.1)) (ls.filterMap (·.2))
  let late : Value → Value := fun v => .record "Late" ["a", "i", "v"] [.int .int 1, (inner 2 5).2, v]
  let lateDecls := ["#[derive(Eq, Ord, Clone, Hash, Debug, Display)]\nstruct Late { int a; Inner i; Level v; }", innerDecl, levelDecl]
  let lateText := fun (n : String) => s!"\{a: 1, i: Inner\{p: (2 as short), q: 5}, v: Level::{n}}"
  secret ++ [Trait.eq, .ord, .hash, .debug, .display].map (fun t => three s!"later_{t.name.toLower}" t (noReader "Late") lateDecls (lateText "Low") (lateText "Low") (lateText "High") (late (.names (-5))) (late (.names 30))) ++
  [ written "mixed" ["interface Sized { int size(); }", "#[derive(Eq, Hash)]\nstruct Blend { int a; long b; }",
        "impl Blend {\n    long sum() { return self.a + self.b; }\n    int twice() { return self.hash() + self.hash(); }\n}",
        "impl Blend for Sized {\n    int size() { return 2; }\n}", "impl Blend for Ord {\n    operator bool <(Blend o) { return self.b < o.b; }\n}"]
      ["Blend x = {a: 9, b: 1};", "Blend y = {a: 1, b: 2};", say "{x == y} {x < y} {y < x} {x >= y} {x.sum()} {x.size()} {x.twice() == 2 * x.hash()}"] ["false true false false 10 2 true"],
    written "self_equal" ["#[derive(Eq)]\nstruct Asked { int a; long b; }", "impl Asked {\n    bool same(Asked o) { return self == o; }\n}"]
      ["Asked x = {a: 9, b: 1};", "Asked y = {a: 9, b: 1};", "Asked z = {a: 9, b: 2};", say "{x.same(y)} {x.same(z)}"] ["true false"] ]

/-- 名前と文字列の中身が、作られる実装のソースと混ざらないことと、フィールドの無い構造体。

`names` は、作られる実装が使うローカル変数と仮引数の名前（`h`、`i_`、`other`、`cloneResult`）を、フィールドと、ファイルの先頭の宣言にも使う -/
def plainCases : List ExecCase :=
  let derive := "#[derive(Eq, Ord, Clone, Hash, Debug, Display)]\n"
  let labels := ["h", "other", "i_", "cloneResult", "hash", "clone", "debug", "result"]
  let named := fun (last : Int) => Value.record "Names" labels ((List.range 7).map (fun (i : Nat) => Value.int .int (Int.ofNat i + 1)) ++ [.int .int last])
  let text := fun (last : Int) => "{" ++ ", ".intercalate (labels.zipIdx.map fun (l, i) => s!"{l}: {if i == 7 then last else Int.ofNat i + 1}") ++ "}"
  let show_ := fun (v : Option String) => v.getD "?"
  let int := fun (h : Option (BitVec 32)) => show_ (h.map fun (b : BitVec 32) => toString b.toInt)
  -- ソースの文字列リテラルと、その値
  let marks : List (String × String) := [("\"{{n}}\"", "{n}"), ("\"\\\"q\\\"\\\\ \\t|\"", "\"q\"\\ \t|"), ("\"}}\"", "}"), ("\"\"", "")]
  let marked := fun (a b : String × String) => (s!"\{a: {a.1}, b: {b.1}}", Value.record "Marks" ["a", "b"] [.text a.2, .text b.2])
  let markLines := (marks.zip marks.tail).flatMap fun (a, b) =>
    let (src, v) := marked a b
    let (src', w) := marked b a
    [("{ Marks x = " ++ src ++ "; Marks y = " ++ src' ++ "; println(x.debug()); println(x.toString()); " ++ say "{x == y} {x < y} {y < x}" ++ " }",
      [show_ (Derive.debug v), show_ (Derive.display v), " ".intercalate ([Derive.eq v w, Derive.lt v w, Derive.lt w v].map verdict)])]
  let unit : Value := .record "Unit" [] []
  let holder := fun (n : Int) => Value.record "Around" ["a", "u", "b"] [.int .int 1, unit, .int .int n]
  let cmps := fun (a b : Value) => " ".intercalate ([Derive.eq a b, Derive.ne a b, Derive.lt a b, Derive.le a b].map verdict)
  [ written "names" ["const int h = 77;", "const int i_ = 5;", fn "int other(int x)" ["return x + 1;"], derive ++ "struct Names { " ++ " ".intercalate (labels.map fun l => s!"int {l};") ++ " }",
        "#[derive(Eq, Clone)]\nstruct Lists { int[] i_; int[] other; string[] cloneResult; }"]
      [s!"Names x = {text 8};", s!"Names y = {text 9};", say "{x == y} {x != y} {x < y} {x <= y}", "println(x.hash());", "println(x.debug());", "println(x.toString());", "Names z = x.clone();", say "{z == x} {z.cloneResult} {z.h}",
        "Lists p = {i_: [1, 2], other: [3], cloneResult: [\"x\", \"y\"]};", "Lists q = p.clone();", say "{p == q}", "q.i_[0] = 9;", say "{p == q} {p.i_[0]} {q.i_[0]} {q.other[0]} {q.cloneResult[1]}", say "{h} {i_} {other(3)}"]
      [cmps (named 8) (named 9), int (Derive.hash (named 8)), show_ (Derive.debug (named 8)), show_ (Derive.display (named 8)), "true 4 1", "true", "false 1 9 3 y", "77 5 4"],
    written "marks" [derive.replace "Hash, " "" ++ "struct Marks { string a; string b; }"] (markLines.map (·.1)) (markLines.flatMap (·.2)),
    written "unit" [derive ++ "struct Unit { }", derive ++ "struct Around { int a; Unit u; int b; }"]
      ["Unit a;", "Unit b;", say "{a == b} {a != b} {a < b} {a <= b}", "Unit c = a.clone();", say "{c == a}",
        "Around x = {a: 1, u: a, b: 2};", "Around y = {a: 1, u: b, b: 2};", "Around z = {a: 1, u: b, b: 3};", say "{x == y} {x != y} {x < y} {x <= y}", say "{x == z} {x != z} {x < z} {x <= z}", say "{x.hash()} {z.hash()}", "Around w = x.clone();", say "{w == x} {w.b}"]
      [cmps unit unit, "true", cmps (holder 2) (holder 2), cmps (holder 2) (holder 3), int (Derive.hash (holder 2)) ++ " " ++ int (Derive.hash (holder 3)), "true 2"] ]

/-- 名前空間の中の構造体（今の `cm` では、コンパイルできない） -/
def spaceCases : List ExecCase :=
  let check := fun (name decl : String) => written s!"space_{name}" ["namespace shop {\n" ++ decl ++ "\n}"]
    ["shop::Item x = shop::Item{id: 1, price: 5};", "shop::Item y = shop::Item{id: 1, price: 5};", "shop::Item z = shop::Item{id: 1, price: 6};", say "{x == y} {x == z}"] ["true false"]
  [check "derive" "    #[derive(Eq)]\n    struct Item { int id; long price; }", check "with" "    struct Item with Eq { int id; long price; }"]

end CmVerify.Items.Cm.Gen06
