import CmVerify.Items.Nat.Abi01.Forms

/-!
# IRを調べるプログラムと、2つのモジュールに分けたプログラム

IRを調べるプログラムの関数は、どれも自分を2回呼ぶ。
2回の再帰は、インライン化でもループへの変換でも消えないので、最適化の後も、定義と呼び出しが残る。
-/

namespace CmVerify.Items.Nat.Abi01

open CmVerify.Gen.Generic

/-- 関数の定義の、期待する形（`none` は構造体、`some t` は、IRの型が `t` の値） -/
structure Expected where
  name : String
  params : List (Option String)
  returns : Option String
  /-- アドレスを取られるか -/
  escapes : Bool := false
  deriving Inhabited

/-- 直接の呼び出しと、関数ポインタを通した呼び出しのプログラムの関数 -/
def expected (tag : String) : List Expected := [
  { name := s!"tree_{tag}", params := [none, none, some "i32"], returns := none },
  { name := s!"take_{tag}", params := [some "i64", none, some "double", none, some "i32"], returns := some "i64" },
  { name := s!"give_{tag}", params := [some "i32"], returns := none },
  { name := s!"Keep_{tag}__trade", params := [some "ptr", none, some "i32"], returns := none },
  { name := s!"ask_{tag}", params := [some "ptr", some "i32"], returns := none },
  { name := s!"one_{tag}", params := [some "i32"], returns := none, escapes := true },
  { name := s!"two_{tag}", params := [some "i32"], returns := none, escapes := true }]

/-- 1つのプログラムのソース -/
def sourceOf (decls main : List String) : String :=
  "\n".intercalate (["import std::io::println;", ""] ++ Gen.dedup decls ++ [fn "int main()" (main ++ ["return 0;"]), ""])

/-- 再帰の深さが `0` のときの文 `stop` と、2回の再帰の結果 `a` と `b` のどちらかを返す本体 -/
def twice (ty stop a b : String) : List String :=
  [s!"if (n <= 0) \{ {stop} }", s!"{ty} a = {a};", s!"{ty} b = {b};", "if (n % 3 == 1) { return a; }", "return b;"]

/-- 直接の呼び出しと、関数ポインタを通した呼び出しのプログラム -/
def direct (k : Kind) : String :=
  let t := k.tag
  let T := k.ty
  let made (name : String) (n : Nat) : String := fn s!"{T} {name}_{t}(int n)" [say (name ++ " {n}"), s!"return {k.lit n};"]
  sourceOf (k.uses ++ [
      fn s!"{T} tree_{t}({T} s, {T} t, int n)" (twice T "return s;" s!"tree_{t}(t, s, n - 1)" s!"tree_{t}(a, t, n - 2)"),
      fn s!"long take_{t}(long x, {T} s, double y, {T} t, int n)"
        [s!"if (n <= 0) \{ {dump k "s"} return x; }", s!"long a = take_{t}(x + 1, t, y, s, n - 1);", s!"long b = take_{t}(x, s, y, t, n - 2);", dump k "t", "return a + b;"],
      fn s!"{T} give_{t}(int n)" (twice T s!"return {k.lit k.picks.1};" s!"give_{t}(n - 1)" s!"give_{t}(n - 2)"),
      s!"struct Keep_{t} \{ int level; }",
      s!"impl Keep_{t} \{\n    {T} trade({T} s, int n) \{ {" ".intercalate (twice T "return s;" "self.trade(s, n - self.level)" "self.trade(a, n - 2)")} }\n}",
      s!"typedef Make_{t} = {T}*(int);", made "one" k.picks.1, made "two" k.picks.2,
      fn s!"{T} ask_{t}(Make_{t} f, int n)" (twice T "return f(n);" s!"ask_{t}(f, n - 1)" s!"ask_{t}(f, n - 2)")])
    (both k ++ [s!"{T} x = tree_{t}(v, w, 4);", dump k "x", say (hole s!"take_{t}(1, v, 2.5, w, 3)"), s!"{T} g = give_{t}(4);", dump k "g",
      s!"Keep_{t} h = Keep_{t}\{level: 1};", s!"{T} y = h.trade(w, 3);", dump k "y", s!"{T} p = ask_{t}(one_{t}, 3);", dump k "p", s!"{T} q = ask_{t}(two_{t}, 3);", dump k "q"])

/-- インターフェースの値を通した呼び出しのプログラム（実装は2つあるので、最適化で直接の呼び出しに変わらない） -/
def throughInterface (k : Kind) (gives : Bool) : String :=
  let t := k.tag
  let T := k.ty
  let head := if gives then s!"{T} call(int n)" else s!"int call({T} s, int n)"
  let impl (name : String) (n : Nat) : List String :=
    [s!"struct {name}_{t} \{ int level; }",
     s!"impl {name}_{t} for Port_{t} \{\n    {head} \{ {if gives then "" else dump k "s" ++ " "}{say (name ++ " {self.level} {n}")} return {if gives then k.lit n else "n"}; }\n}"]
  let result := if gives then T else "int"
  let extra := if gives then "" else "s, "
  sourceOf (k.uses ++ [s!"interface Port_{t} \{ {head}; }"] ++ impl "Dock" k.picks.1 ++ impl "Pier" k.picks.2 ++ [
      fn s!"{result} load_{t}(Port_{t} i, {if gives then "" else T ++ " s, "}int n)" (twice result s!"return i.call({extra}n);" s!"load_{t}(i, {extra}n - 1)" s!"load_{t}(i, {extra}n - 2)")])
    ((if gives then [] else both k) ++
      [("Dock", "d", "v"), ("Pier", "p", "w")].flatMap fun (name, x, arg) =>
        [s!"{name}_{t} {x} = {name}_{t}\{level: 3};", s!"Port_{t} i{x} = {x};", s!"{result} r{x} = load_{t}(i{x}, {if gives then "" else arg ++ ", "}3);", if gives then dump k s!"r{x}" else say (hole s!"r{x}")])

/-! ## 2つのモジュールに分けたプログラム -/

/-- 2つのモジュールに分けて確かめる型 -/
def splitShapes : List Shape := shapes.filter fun s => ["i8x3", "i64x2", "f32x4", "text_int", "bytes17", "i32x5", "i64x3", "f64x4"].contains s.tag

/-- 構造体を受け渡す関数を持つモジュール（`held_…` は、別のモジュールで、アドレスを取られる） -/
def ownModule : String :=
  "\n".intercalate (["module own;", "import std::io::println;", ""] ++ (Gen.dedup (splitShapes.flatMap fun s => s.kind.uses.map fun d => (if d.startsWith "struct " then "export " else "") ++ d)) ++
    (splitShapes.flatMap fun s =>
      let k := s.kind
      let t := s.tag
      ["export " ++ fn s!"{k.ty} pick_{t}({k.ty} s, {k.ty} t, int n)" [dump k "s", "if (n == 0) { return s; }", "return t;"],
       "export " ++ fn s!"{k.ty} held_{t}(int n)" (giving k),
       "export " ++ fn s!"void own_{t}()" [s!"{k.ty} x = held_{t}(1);", dump k "x"]]) ++ [""])

def mainModule : String :=
  let names := ", ".intercalate (splitShapes.flatMap fun s => [s!"St_{s.tag}", s!"pick_{s.tag}", s!"held_{s.tag}", s!"own_{s.tag}"])
  -- 値の表記を作る関数は、モジュールごとに置く（`export` しない関数は、ほかのモジュールから見えない）
  let helpers := Gen.dedup (splitShapes.flatMap fun s => s.kind.uses.filter fun d => !d.startsWith "struct ")
  "\n".intercalate (["import std::io::println;", s!"import ./own::\{{names}};", ""] ++ helpers ++ (splitShapes.flatMap fun s =>
      let k := s.kind
      let t := s.tag
      [s!"typedef Make_{t} = {k.ty}*(int);", fn s!"{k.ty} ask_{t}(Make_{t} f, int n)" ["return f(n);"],
       fn s!"void try_{t}()" (both k ++ [s!"{k.ty} x = pick_{t}(v, w, 1);", dump k "x", s!"own_{t}();", s!"{k.ty} y = held_{t}(0);", dump k "y", s!"{k.ty} z = ask_{t}(held_{t}, 1);", dump k "z"])]) ++
    [fn "int main()" (splitShapes.map (fun s => s!"try_{s.tag}();") ++ ["return 0;"]), ""])

/-- 2つのモジュールに分けたプログラムの、期待する出力 -/
def splitWant : List String := splitShapes.flatMap fun s => [valueV s.kind, valueW s.kind, valueW s.kind, valueV s.kind, valueW s.kind]

#guard splitShapes.length == 8
-- 値で渡す型と、ポインタで渡す型の、両方がある
#guard splitShapes.any (·.small) && splitShapes.any fun s => !s.small

end CmVerify.Items.Nat.Abi01
