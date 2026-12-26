import CmVerify.Gen.Generic.Build
import CmVerify.Spec.Bound

/-!
# CM-GEN-05 の、擬似乱数で作る、境界を持つ関数の検査

検査ごとに、3つのインターフェース（`Mark`、`Rank`、`Gate`）、4つの型とその実装、境界を持つ5つのジェネリック関数を作り、いろいろな型で呼ぶ。

- 型は、フィールドの数と型が違う構造体が3つと、`int` か `long` である
- 実装は、使うフィールドと、係数が、型とインターフェースごとに違う
- 関数は、1つから3つのインターフェースを境界に持ち、メソッドの呼び出し、2つの値の交換、自分より前の関数の呼び出しを並べる（呼び出す関数の境界は、呼び出す側の境界に含まれる）
- 最初の関数だけは、回数を減らしながら自分を呼ぶ
- 宣言の名前には、検査の番号を付ける（1つのプログラムに、いくつもの検査を並べる）

期待値は、呼び出すメソッドの実装を `Spec/Bound.lean` の `select` で選びながら、本体を評価して求める。
-/

namespace CmVerify.Items.Cm.Gen05

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Bound

namespace Random

/-- 型引数にする型（`fields` が空のものは、プリミティブ型） -/
structure Model where
  name : String
  fields : List String
  deriving Inhabited

/-- 実装の、使うフィールドと係数 -/
structure Coef where
  field : Nat
  p : Nat
  q : Nat
  c : Nat
  deriving Inhabited

/-- 本体の文（`first` は、1つ目の値と2つ目の値のどちらを受け手にするか） -/
inductive Step where
  | mark (first : Bool) (c : Nat)
  | rank (first : Bool) (c d : Nat)
  | gate (first : Bool) (c x y : Nat)
  | swap
  | call (f : Nat) (same : Bool) (c : Nat)
  | again
  deriving Inhabited

structure Fn where
  bound : List String
  steps : List Step
  deriving Inhabited

structure Program where
  models : List Model
  /-- 型とインターフェースごとの実装 -/
  coefs : List (String × String × Coef)
  fns : List Fn
  /-- 呼び出し（関数、型、2つの値、回数） -/
  uses : List (Nat × Nat × List Nat × List Nat × Nat)
  deriving Inhabited

def ifaces : List String := ["Mark", "Rank", "Gate"]
def modulus : Nat := 1000003

/-! ## 評価 -/

/-- 実装の結果（`bool` は、`0` と `1` で表す） -/
def outcome (iface : String) (k : Coef) (value args : List Nat) : Nat :=
  let v := value.getD k.field 0
  match iface with
  | "Mark" => v * k.p + args.headD 0 * k.q + k.c
  | "Rank" => args.headD 0 * k.p + args.getD 1 0 * k.q + v % 1000
  | _ => if (v + args.headD 0 * k.p + k.c) % 7 < 4 then 1 else 0

def methodOf : String → String | "Mark" => "mark" | "Rank" => "rank" | _ => "gate"

def impls (p : Program) : List (Impl (List Nat → List Nat → Nat)) :=
  p.coefs.map fun (t, i, k) => { type := t, iface := i, methods := [(methodOf i, outcome i k)] }

/-- 関数の呼び出しの結果（`fuel` は、呼び出しの深さの上限） -/
def eval (p : Program) (type : String) : Nat → Nat → List Nat → List Nat → Nat → Nat
  | 0, _, _, _, _ => 0
  | fuel + 1, f, a, b, n =>
    let ask := fun (m : String) (v : List Nat) (args : List Nat) => ((select (impls p) type m).map fun g => g v args).getD 0
    let step := fun (acc : Nat × List Nat × List Nat) (s : Step) =>
      let (r, x, y) := acc
      let pick := fun (first : Bool) => if first then x else y
      match s with
      | .mark w c => ((r * 3 + ask "mark" (pick w) [n + c]) % modulus, x, y)
      | .rank w c d => ((r * 5 + ask "rank" (pick w) [n + c, d]) % modulus, x, y)
      | .gate w c u v => (if ask "gate" (pick w) [n + c] == 1 then r + u else r + v, x, y)
      | .swap => (r, y, x)
      | .call g same c => ((r + eval p type fuel g (if same then x else y) (if same then y else x) (n + c)) % modulus, x, y)
      | .again => (if n == 0 then r else (r * 7 + eval p type fuel f y x (n - 1)) % modulus, x, y)
    ((p.fns.getD f default).steps.foldl step (f + 1, a, b)).1

/-! ## ソース -/

/-- 検査の番号を付けた名前（1つのプログラムに並べても、重ならない） -/
def tagged (id : Nat) (name : String) : String := s!"{name}_{id}"

def Model.ty (id : Nat) (m : Model) : String := if m.fields.isEmpty then m.name else tagged id m.name

def Model.lit (id : Nat) (m : Model) (v : List Nat) : String :=
  if m.fields.isEmpty then toString (v.headD 0)
  else m.ty id ++ "{" ++ ", ".intercalate ((m.fields.zip v).zipIdx.map fun ((t, x), i) => s!"f{i}: " ++ if t == "int" || t == "long" then toString x else s!"({x} as {t})") ++ "}"

def Model.decl (id : Nat) (m : Model) : List String :=
  if m.fields.isEmpty then [] else [s!"struct {m.ty id} \{ " ++ " ".intercalate (m.fields.zipIdx.map fun (t, i) => s!"{t} f{i};") ++ " }"]

def implSource (id : Nat) (m : Model) (iface : String) (k : Coef) : String :=
  let v := if m.fields.isEmpty then "long v = self;" else s!"long v = self.f{k.field};"
  let name := tagged id (methodOf iface)
  let body := match iface with
    | "Mark" => s!"long {name}(int k) \{ {v} long n = k; return v * {k.p} + n * {k.q} + {k.c}; }"
    | "Rank" => s!"int {name}(int a, int b) \{ {v} return a * {k.p} + b * {k.q} + ((v % 1000) as int); }"
    | _ => s!"bool {name}(int k) \{ {v} long n = k; return (v + n * {k.p} + {k.c}) % 7 < 4; }"
  fn s!"impl {m.ty id} for {tagged id iface}" [body]

/-- `f` 番目の関数の、`i` 番目の文 -/
def Step.source (id f i : Nat) : Step → List String
  | .mark w c => [s!"r = (r * 3 + {pick w}.{tagged id "mark"}(n + {c})) % {modulus};"]
  | .rank w c d => [s!"r = (r * 5 + {pick w}.{tagged id "rank"}(n + {c}, {d})) % {modulus};"]
  | .gate w c u v => [s!"if ({pick w}.{tagged id "gate"}(n + {c})) \{ r = r + {u}; } else \{ r = r + {v}; }"]
  | .swap => [s!"T t{i} = x;", "x = y;", s!"y = t{i};"]
  | .call g same c => [s!"r = (r + {tagged id s!"fun{g}"}({if same then "x, y" else "y, x"}, n + {c})) % {modulus};"]
  | .again => [s!"if (n > 0) \{ r = (r * 7 + {tagged id s!"fun{f}"}(y, x, n - 1)) % {modulus}; }"]
where pick (first : Bool) : String := if first then "x" else "y"

def fnSource (id : Nat) (f : Fn) (i : Nat) : String :=
  fn s!"<T: {" + ".intercalate (f.bound.map (tagged id))}> long {tagged id s!"fun{i}"}(T a, T b, int n)" (["T x = a;", "T y = b;", s!"long r = {i + 1};"] ++ f.steps.zipIdx.flatMap (fun (s, j) => s.source id i j) ++ ["return r;"])

def toCase (id : Nat) (p : Program) : ExecCase :=
  let model := fun (i : Nat) => p.models.getD i default
  let interfaces := [s!"interface {tagged id "Mark"} \{ long {tagged id "mark"}(int k); }", s!"interface {tagged id "Rank"} \{ int {tagged id "rank"}(int a, int b); }", s!"interface {tagged id "Gate"} \{ bool {tagged id "gate"}(int k); }"]
  written s!"random_{id}" (interfaces ++ p.models.flatMap (Model.decl id) ++ p.coefs.map (fun (t, i, k) => implSource id ((p.models.find? (·.name == t)).getD default) i k) ++ p.fns.zipIdx.map fun (f, i) => fnSource id f i)
    (p.uses.zipIdx.flatMap fun ((f, t, a, b, n), i) =>
      let m := model t
      [s!"{m.ty id} a{i} = {m.lit id a};", s!"{m.ty id} b{i} = {m.lit id b};", s!"long r{i} = {tagged id s!"fun{f}"}(a{i}, b{i}, {n});", say (hole s!"r{i}")])
    (p.uses.map fun (f, t, a, b, n) => toString (eval p (model t).name 40 f a b n))

/-! ## 生成 -/

abbrev Make := StateM Nat

/-- `n` より小さい乱数 -/
def below (n : Nat) : Make Nat := modifyGet fun s => ((lcgNext s / 65536) % max n 1, lcgNext s)
def oneOf [Inhabited α] (xs : List α) : Make α := do return xs[← below xs.length]!
def flag : Make Bool := do return (← below 2) == 0

def layouts : List (List String) := [["int"], ["long", "int"], ["short", "short", "long"], ["long", "long", "int"], ["tiny", "int"], ["int", "long", "short", "int"], ["long"], ["int", "int", "int"]]

/-- フィールドの型に収まる値 -/
def value (ty : String) : Make Nat := do
  let r ← below 1000000
  return match ty with | "tiny" => r % 128 | "short" => r % 32768 | "int" => r + 1 | _ => (r + 1) * 7001

def step (i : Nat) (fns : List Fn) (bound : List String) : Make Step := do
  let callable := (List.range i).filter fun j => (fns.getD j default).bound.all (bound.contains ·)
  match ← below 5 with
  | 0 => return .swap
  | 1 => if callable.isEmpty then return .swap else return .call (← oneOf callable) (← flag) (← below 2)
  | _ =>
    let w ← flag
    let c ← below 9
    match ← oneOf bound with
    | "Mark" => return .mark w c
    | "Rank" => return .rank w c (← below 50)
    | _ => return .gate w c (← below 100) (100 + (← below 100))

/-- 続けて並んだ交換を、1つにする -/
def joined (ss : List Step) : List Step := ss.foldr (fun s acc => match s, acc with | .swap, .swap :: _ => acc | _, _ => s :: acc) []

/-- 境界の全てのインターフェースのメソッドを、1回は呼ぶ -/
def required (bound : List String) : Make (List Step) := bound.mapM fun i => do
  let w ← flag
  let c ← below 9
  return match i with | "Mark" => .mark w c | "Rank" => .rank w c (c * 5 + 1) | _ => .gate w c (c + 1) (c + 50)

def program : Make Program := do
  let start ← below layouts.length
  let structs := (List.range 3).map fun i => (⟨s!"Rec{i}", layouts.getD ((start + i * 3) % layouts.length) []⟩ : Model)
  let models := structs ++ [⟨← oneOf ["int", "long"], []⟩]
  let mut coefs : List (String × String × Coef) := []
  for m in models do
    for i in ifaces do
      coefs := coefs ++ [(m.name, i, ⟨← below (max m.fields.length 1), 2 + (← below 9), 2 + (← below 9), ← below 5000⟩)]
  let mut fns : List Fn := []
  for i in List.range 5 do
    let skipped ← below 6
    let only ← oneOf ifaces
    let bound := if i == 0 then [only] else if skipped < 3 then ifaces.eraseIdx skipped else ifaces
    let more ← (List.range (2 + (← below 3))).mapM fun (_ : Nat) => step i fns bound
    fns := fns ++ [⟨bound, joined ((← required bound) ++ more) ++ if i == 0 then [.again] else []⟩]
  let mut uses : List (Nat × Nat × List Nat × List Nat × Nat) := []
  for i in List.range 8 do
    let t := i % 4
    let fields := match (models.getD t default) with | ⟨n, []⟩ => [n] | m => m.fields
    let f ← below 5
    uses := uses ++ [(if i < 4 then 4 else f, t, ← fields.mapM value, ← fields.mapM value, ← below 4)]
  return { models, coefs, fns, uses }

/-- 種から作る検査を、`n` 個作る -/
def cases (seed n : Nat) : List ExecCase := (List.range n).map fun i => toCase (i + 1) (program.run (seed * 15485863 + i * 104729 + 7)).1

end Random

end CmVerify.Items.Cm.Gen05
