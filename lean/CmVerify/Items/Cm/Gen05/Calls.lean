import CmVerify.Gen.Generic.Build
import CmVerify.Gen.Generic.Keep
import CmVerify.Spec.Bound

/-!
# CM-GEN-05 の、境界を通したメソッドの呼び出しの検査

2つのインターフェース（`Probe`、`Rank`）を、型引数にする型へ実装する。
`tell` は `self` の値の全体を文字列にし、`mark` と `rank` は、実装ごとに違う数を使う。
値の取り違えは `tell` の、実装の取り違えは `mark` と `rank` の結果に現れる。

期待値は、`Spec/Bound.lean` の `select` で、型と、メソッドの名前から実装を選んで求める。

- `tell_`、`mark_`: 値の仮引数の、引数の無いメソッドと、引数を持つメソッド
- `local_`、`through_`、`each_`、`walk_`: ローカル変数、ポインタ、スライスの要素、for-inの変数
- `relay_`: 境界を持つ別のジェネリック関数を呼ぶ
- `both_`: ANDの境界
- `given_`: 型引数を明示した呼び出し
- `result_`: メソッドを呼んだ後で、型パラメータの値を返す
- `held_`: 境界を持つジェネリック構造体のメソッド
- `duo_`: 2つの型パラメータの、別々の境界
- `dynamic_`: `as` でインターフェースへ変換して呼ぶ
- `self_`: 構造体でない型の実装で、`self` をそのまま出力する（ほかの検査は、`self` を変数へ写してから使う）
-/

namespace CmVerify.Items.Cm.Gen05

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Bound

/-! ## 実装 -/

/-- 型引数にする型と、その実装の番号 -/
structure Owner where
  kind : Kind
  number : Nat
  deriving Inhabited

def probeDecl : String := "interface Probe { string tell(); long mark(int k); }"
def rankDecl : String := "interface Rank { int rank(int a, int b); }"

namespace Owner

def markBase (o : Owner) : Nat := 5000000000 + o.number * 1000
def rankBase (o : Owner) : Nat := 70000 + o.number * 100

/-- 実装の結果（値の番号と、実引数で決まる） -/
def impls (o : Owner) : List (Impl (Nat → List Nat → String)) := [
  { type := o.kind.tag, iface := "Probe", methods := [("tell", fun n _ => o.kind.shown n), ("mark", fun _ xs => toString (xs.headD 0 * 3 + o.markBase))] },
  { type := o.kind.tag, iface := "Rank", methods := [("rank", fun _ xs => toString (xs.headD 0 * 7 + xs.getD 1 0 + o.rankBase))] } ]

/-- `self` の値の文字列を返す文（構造体でない型では、`self` を別の変数へ写してから使う） -/
def tellBody (o : Owner) : String :=
  if isScalar o.kind then s!"{o.kind.ty} me = self; return \"{o.kind.view "me"}\";" else s!"return \"{o.kind.view "self"}\";"

/-- 型の宣言と、実装の宣言 -/
def decls (o : Owner) (rank : Bool := false) : List String :=
  o.kind.uses ++ [keepDecl o.kind, probeDecl,
    fn s!"impl {o.kind.ty} for Probe" [s!"string tell() \{ {o.tellBody} }", s!"long mark(int k) \{ long n = k; return n * 3 + {o.markBase}; }"]] ++
  if rank then [rankDecl, fn s!"impl {o.kind.ty} for Rank" [s!"int rank(int a, int b) \{ return a * 7 + b + {o.rankBase}; }"]] else []

/-- 境界を通した呼び出しの結果 -/
def result (o : Owner) (others : List Owner) (m : String) (n : Nat) (xs : List Nat := []) : String :=
  ((select ((o :: others).flatMap (·.impls)) o.kind.tag m).map fun f => f n xs).getD ""

end Owner

/-! ## 検査 -/

private def called (name : String) (o : Owner) (decls body expect : List String) (rank : Bool := false) : ExecCase :=
  written s!"{name}_{o.kind.tag}" (dedup (o.decls rank ++ decls)) ([s!"{o.kind.ty} v = {kept o.kind 5};", s!"{o.kind.ty} w = {kept o.kind 6};"] ++ body) expect

def runTell : String := "<T: Probe> string run_tell(T v) { return v.tell(); }"

/-- スライスの型の書き方（`>>` の後に `[]` が続く書き方は、今の `cm` では構文エラーになる） -/
def sliceTy (k : Kind) : String := k.ty.replace ">>" "> >" ++ "[]"

def callCases (o : Owner) : List ExecCase :=
  let k := o.kind
  let tell := fun (n : Nat) => o.result [] "tell" n
  let mark := fun (a : Nat) => o.result [] "mark" 5 [a]
  [called "tell" o [runTell] ["string r = run_tell(v);", "string s = run_tell(w);", say "{r} {s}"] [s!"{tell 5} {tell 6}"],
    called "mark" o ["<T: Probe> string run_mark(T v, int n) { long a = v.mark(n); long b = v.mark(n + 1); return \"{a} {b}\"; }"] ["string r = run_mark(v, 40);", say "{r}"] [s!"{mark 40} {mark 41}"],
    called "local" o ["<T: Probe> string run_local(T a, T b) { T x = a; string s = x.tell(); x = b; string t = x.tell(); return \"{s} {t}\"; }"] ["string r = run_local(v, w);", say "{r}"] [s!"{tell 5} {tell 6}"],
    called "through" o ["<T: Probe> string run_through(T* p, int n) { string s = p->tell(); long a = p->mark(n); return \"{s} {a}\"; }"] ["string r = run_through(&w, 9);", say "{r}"] [s!"{tell 6} {mark 9}"],
    called "each" o [fn "<T: Probe> string run_each(T[] xs)" ["string s = \"\";", "for (int i = 0; i < xs.len(); i++) { string t = xs[i].tell(); s = \"{s}<{t}>\"; }", "return s;"]]
      [s!"{sliceTy k} xs = [];", "xs.push(w);", "xs.push(v);", s!"xs.push({kept k 7});", "string r = run_each(xs);", say "{r}"] [s!"<{tell 6}><{tell 5}><{tell 7}>"],
    called "walk" o [fn "<T: Probe> string run_walk(T[] xs)" ["string s = \"\";", "for (T x in xs) { string t = x.tell(); s = \"{s}<{t}>\"; }", "return s;"]]
      [s!"{sliceTy k} xs = [];", "xs.push(w);", "xs.push(v);", "string r = run_walk(xs);", say "{r}"] [s!"<{tell 6}><{tell 5}>"],
    called "relay" o [runTell, "<T: Probe> string run_relay(T a, T b) { string s = run_tell(b); string t = run_tell(a); return \"{s} {t}\"; }"] ["string r = run_relay(v, w);", say "{r}"] [s!"{tell 6} {tell 5}"],
    called "both" o ["<T: Probe + Rank> string run_both(T v) { long a = v.mark(2); int b = v.rank(3, 4); return \"{a} {b}\"; }"] ["string r = run_both(v);", say "{r}"] [s!"{mark 2} {o.result [] "rank" 5 [3, 4]}"] true,
    called "given" o [runTell] [s!"string r = run_tell<{k.ty}>(w);", say "{r}"] [tell 6],
    called "result" o ["<T: Probe> T run_result(T a, T b) { long n = a.mark(1); if (n > 4000000000) { return b; } return a; }"] [s!"{k.ty} r = run_result(v, w);", say (k.view "r")] [k.shown 6],
    called "held" o ["struct Held<U: Probe> { long n; U v; int z; }", fn "impl<U: Probe> Held<U>" ["string look() { string s = self.v.tell(); return \"{self.n} {s} {self.z}\"; }"]]
      [s!"Held<{k.ty}> h;", "h.n = 7000000001;", "h.v = w;", "h.z = 1234567;", "string r = h.look();", say "{r}"] [s!"7000000001 {tell 6} 1234567"]]

/-- `as` でインターフェースへ変換して、動的に呼ぶ -/
def dynamicCase (o : Owner) : ExecCase :=
  called "dynamic" o ["<T: Probe> string run_dynamic(T v) { Probe p = v as Probe; string s = p.tell(); long a = p.mark(8); return \"{s} {a}\"; }"] ["string r = run_dynamic(w);", say "{r}"] [s!"{o.result [] "tell" 6} {o.result [] "mark" 6 [8]}"]

/-- 構造体でない型の実装で、`self` をそのまま出力する -/
def selfCase (o : Owner) : ExecCase :=
  let k := o.kind
  written s!"self_{k.tag}" (k.uses ++ [keepDecl k, "interface Bare { string bare(); }", fn s!"impl {k.ty} for Bare" [s!"string bare() \{ return \"{k.view "self"}\"; }"], "<T: Bare> string run_bare(T v) { return v.bare(); }"])
    [s!"{k.ty} v = {kept k 5};", s!"{k.ty} w = {kept k 6};", "string r = run_bare(v);", "string s = run_bare(w);", say "{r} {s}"] [s!"{k.shown 5} {k.shown 6}"]

/-- 2つの型パラメータへ、違う型を渡す -/
def duoCase (a b : Owner) : ExecCase :=
  written s!"duo_{a.kind.tag}_{b.kind.tag}" (dedup (a.decls true ++ b.decls ++ ["<T: Probe + Rank, U: Probe> string run_duo(T a, U b) { string s = b.tell(); long m = a.mark(5); int r = a.rank(1, 2); long n = b.mark(6); return \"{s} {m} {r} {n}\"; }"]))
    [s!"{a.kind.ty} a = {kept a.kind 5};", s!"{b.kind.ty} b = {kept b.kind 6};", "string r = run_duo(a, b);", say "{r}"]
    [" ".intercalate [b.result [a] "tell" 6, a.result [b] "mark" 5 [5], a.result [b] "rank" 5 [1, 2], b.result [a] "mark" 6 [6]]]

/-! ## 型引数にする型 -/

/-- 構造体（大きさと、フィールドの型が違うもの） -/
def structOwners : List Owner := (records ++ [arrayRecord]).zipIdx.map fun (k, i) => ⟨k, i + 1⟩
/-- 数値、`bool`、`char`、`string` -/
def scalarOwners : List Owner := scalars.zipIdx.map fun (k, i) => ⟨k, i + 20⟩
/-- enumと、ジェネリック構造体の特殊化 -/
def otherOwners : List Owner := ([tone, shape] ++ generics).zipIdx.map fun (k, i) => ⟨k, i + 40⟩

def owners : List Owner := structOwners ++ scalarOwners ++ otherOwners

/-- 名前で選んだ型 -/
def ownersOf (tags : List String) : List Owner := owners.filter fun o => tags.contains o.kind.tag

/-- 隣り合う2つの型の組（最後と最初も組にする） -/
def neighbours (os : List Owner) : List (Owner × Owner) := os.zip (os.drop 1 ++ os.take 1)

end CmVerify.Items.Cm.Gen05
