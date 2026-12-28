import CmVerify.Spec.Implicit
import CmVerify.Witness

/-!
# ジェネリック関数の型引数の意味論

ジェネリック関数の呼び出しから、型パラメータの束縛を決める。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.9節
  - 「呼び出しサイトの型引数は、仮引数型と実引数型の構造的単一化で推論する。」
  - 「明示型引数（`mapv<int, double>(xs, f)`）は単一化より優先され、推論結果に上書きされない。」
  - 「引数位置に現れる型パラメータが束縛できない呼び出し（例: 関数ポインタ引数へ`null`を渡す）はコンパイルエラーとする」
  - 「戻り値型にのみ現れる型パラメータは、従来どおり代入先の型から単相化時に推論される。」
  - 「同じ型パラメータへ食い違う型が束縛される呼び出しはコンパイルエラーとする」
  - 「束縛は、型が文脈で決まる実引数（後述）を除く実引数を左から順に照合して決まり」
- `docs/tutorials/ja/types/generics.md` の「ポインタ・配列引数からの型推論」「関数ポインタ引数のシグネチャからの型推論」「型パラメータの束縛と実引数の変換」
- `docs/design/CANONICAL_SPEC.md` の10.3節（型パラメータそのものの位置の、実引数の変換。`Spec/Implicit.lean`）

規則は次のとおりである。

1. 明示した型引数が、最初に型パラメータを束縛する
2. 型が決まっている実引数を、左から順に、仮引数の型と照合する
   - 型パラメータそのものの位置で、まだ束縛されていなければ、実引数の型を束縛する。束縛されていれば、実引数を束縛した型へ暗黙に変換できなければならない
   - 型の内側（`T*`、`T[]`、`Box<T>`、関数ポインタのシグネチャ）では、束縛した型と同じ型でなければならない
3. 数値リテラルは、2の後で束縛されていない型パラメータだけを束縛する（リテラルどうしでは、浮動小数を優先し、整数は幅の広い型を優先する）
4. 実引数の位置に現れない型パラメータは、代入先の型から束縛する
5. 束縛できない型パラメータと、食い違う束縛は、コンパイルエラーになる
6. 特殊化した関数は、型パラメータを束縛した型に置き換えた、ジェネリックでない関数と同じ動作をする

仕様に明記が無く、次のように決めた（人が確認する点）。

- 食い違いの診断は、実引数の番号の順に2つの型を示すとした（`second(1, "two")` では、リテラルの `1` より先に `"two"` が束縛するが、文書の例の文面は `'int' from argument 1, but 'string' from argument 2` である）
- `null` だけが束縛の元になる型パラメータの型は、定めない（検査に使わない）
-/

namespace CmVerify.Spec.Generic

/-- 型の式（照合に要る区別だけを持つ） -/
inductive Ty where
  /-- 型パラメータ -/
  | param (name : String)
  /-- 基本型と、名前の付いた型 -/
  | named (name : String)
  | pointer (e : Ty)
  | slice (e : Ty)
  | array (e : Ty) (n : Nat)
  /-- 型引数が1つのジェネリック構造体の特殊化 -/
  | app (name : String) (a : Ty)
  /-- 型引数が2つのジェネリック構造体の特殊化 -/
  | app2 (name : String) (a b : Ty)
  /-- 引数が1つの関数ポインタ -/
  | func (ret a : Ty)
  /-- 引数が2つの関数ポインタ -/
  | func2 (ret a b : Ty)
  deriving Repr, DecidableEq, Inhabited

namespace Ty

/-- Cmのソースでの書き方 -/
def text : Ty → String
  | .param n => n
  | .named n => n
  | .pointer e => e.text ++ "*"
  | .slice e => e.text ++ "[]"
  | .array e n => e.text ++ s!"[{n}]"
  | .app n a => s!"{n}<{a.text}>"
  | .app2 n a b => s!"{n}<{a.text}, {b.text}>"
  | .func r a => s!"{r.text}*({a.text})"
  | .func2 r a b => s!"{r.text}*({a.text}, {b.text})"

/-- 型パラメータを、束縛した型に置き換える（束縛の無い型パラメータは、そのまま残す） -/
def subst (f : String → Option Ty) : Ty → Ty
  | .param n => (f n).getD (.param n)
  | .named n => .named n
  | .pointer e => .pointer (e.subst f)
  | .slice e => .slice (e.subst f)
  | .array e n => .array (e.subst f) n
  | .app n a => .app n (a.subst f)
  | .app2 n a b => .app2 n (a.subst f) (b.subst f)
  | .func r a => .func (r.subst f) (a.subst f)
  | .func2 r a b => .func2 (r.subst f) (a.subst f) (b.subst f)

/-- 型に現れる型パラメータ -/
def params : Ty → List String
  | .param n => [n]
  | .named _ => []
  | .pointer e | .slice e | .array e _ | .app _ e => e.params
  | .app2 _ a b | .func a b => a.params ++ b.params
  | .func2 r a b => r.params ++ a.params ++ b.params

end Ty

/-- 数値、`bool`、`char`、`string` の型（10.3節の分類で使う） -/
def scalarOf : Ty → Option Implicit.Ty
  | .named n => match n with
    | "tiny" => some (.int .tiny)
    | "utiny" => some (.int .utiny)
    | "short" => some (.int .short)
    | "ushort" => some (.int .ushort)
    | "int" => some (.int .int)
    | "uint" => some (.int .uint)
    | "long" | "isize" => some (.int .long)
    | "ulong" | "usize" => some (.int .ulong)
    | "char" => some (.int .char)
    | "float" => some (.flt .float)
    | "double" => some (.flt .double)
    | "ufloat" => some (.flt .ufloat)
    | "udouble" => some (.flt .udouble)
    | "bool" => some .bool
    | "string" => some .string
    | _ => none
  | _ => none

/-- 型 `s` の値を、`as` を書かずに型 `d` の位置へ書けるかどうか（同じ型か、10.3節の変換） -/
def converts (s d : Ty) : Bool :=
  s == d || match scalarOf s, scalarOf d with
    | some a, some b => Implicit.accepts a b
    | _, _ => false

/-- 実引数 -/
inductive Arg where
  /-- 変数、式、関数の戻り値など、型が決まっている実引数 -/
  | typed (t : Ty)
  /-- 整数リテラル -/
  | int (v : Int)
  /-- 浮動小数リテラル -/
  | real
  | null
  /-- 無名の構造体リテラル -/
  | anon
  /-- 整数リテラルだけの配列リテラル（要素の値） -/
  | ints (vs : List Int)
  deriving Repr, BEq, Inhabited

/-- 束縛（型と、その元になった実引数の番号。`0` は、明示した型引数である） -/
structure Bound where
  param : String
  ty : Ty
  source : Nat
  deriving Repr, BEq, Inhabited

/-- コンパイルエラーになる理由 -/
inductive Failure where
  /-- 束縛が食い違う -/
  | conflict (first second : Bound)
  /-- 型パラメータを束縛できない -/
  | unbound (param : String)
  /-- 型パラメータの無い所の型が合わない（文書は、文面を定めていない） -/
  | mismatch
  deriving Repr, BEq, Inhabited

/-- 束縛を探す -/
def find (bs : List Bound) (p : String) : Option Bound := bs.find? (·.param == p)

/-- 食い違いの2つの束縛を、実引数の番号の順に並べる -/
def clash (a b : Bound) : Failure := if b.source < a.source then .conflict b a else .conflict a b

/-- `arg` 番目の実引数の型 `t` を、仮引数の型 `p` と照合する（`inner` は、型の内側かどうか） -/
def unify (arg : Nat) (inner : Bool) : Ty → Ty → List Bound → Except Failure (List Bound)
  | .param p, t, bs =>
    match find bs p with
    | none => .ok (bs ++ [⟨p, t, arg⟩])
    | some b => if b.ty == t || (!inner && converts t b.ty) then .ok bs else .error (clash b ⟨p, t, arg⟩)
  | .named n, t, bs => if .named n == t || (!inner && converts t (.named n)) then .ok bs else .error .mismatch
  | .pointer p, .pointer t, bs => unify arg true p t bs
  | .slice p, .slice t, bs => unify arg true p t bs
  | .array p n, .array t m, bs => if n == m then unify arg true p t bs else .error .mismatch
  | .app n p, .app m t, bs => if n == m then unify arg true p t bs else .error .mismatch
  | .app2 n p q, .app2 m t u, bs =>
    if n == m then
      match unify arg true p t bs with
      | .ok bs => unify arg true q u bs
      | .error e => .error e
    else .error .mismatch
  | .func r p, .func s t, bs =>
    match unify arg true r s bs with
    | .ok bs => unify arg true p t bs
    | .error e => .error e
  | .func2 r p q, .func2 s t u, bs =>
    match unify arg true r s bs with
    | .ok bs =>
      match unify arg true p t bs with
      | .ok bs => unify arg true q u bs
      | .error e => .error e
    | .error e => .error e
  | _, _, _ => .error .mismatch

/-- 整数リテラルの型（`int` の範囲を超えると `long`） -/
def intLiteral (v : Int) : Ty := .named (if IntTy.int.minVal ≤ v && v ≤ IntTy.int.maxVal then "int" else "long")

/-- 2つのリテラルの型から、束縛する型を選ぶ（浮動小数を優先し、整数は幅の広い型を優先する） -/
def wider (a b : Ty) : Ty :=
  if a == .named "double" || b == .named "double" then .named "double"
  else if a == .named "long" || b == .named "long" then .named "long"
  else .named "int"

/-- 実引数が数値リテラルのとき、型パラメータ `p` の束縛の元になる型（仮引数が `T` か、配列リテラルを渡す `T[]` の位置） -/
def literalFor (p : String) (formal : Ty) (a : Arg) : Option Ty :=
  match formal, a with
  | .param q, .int v => if p == q then some (intLiteral v) else none
  | .param q, .real => if p == q then some (.named "double") else none
  | .slice (.param q), .ints vs => if p == q then (vs.map intLiteral).foldl (fun acc t => some ((acc.map (wider t)).getD t)) none else none
  | _, _ => none

/-- 型が決まっている実引数を、左から順に照合する（規則2） -/
def bindTyped : List (Ty × Arg × Nat) → List Bound → Except Failure (List Bound)
  | [], bs => .ok bs
  | (p, .typed t, i) :: rest, bs =>
    match unify i false p t bs with
    | .ok bs => bindTyped rest bs
    | .error e => .error e
  | _ :: rest, bs => bindTyped rest bs

/-- 数値リテラルで、まだ束縛されていない型パラメータを束縛する（規則3） -/
def bindLiterals (slots : List (Ty × Arg × Nat)) (ps : List String) (bs : List Bound) : List Bound :=
  ps.foldl (fun bs p =>
    match find bs p with
    | some _ => bs
    | none =>
      let cands := slots.filterMap fun (t, a, i) => (literalFor p t a).map fun l => (l, i)
      match cands with
      | [] => bs
      | (t, i) :: rest => bs ++ [⟨p, rest.foldl (fun acc c => wider acc c.1) t, i⟩]) bs

/-- 型が文脈で決まる実引数を、決まった束縛の型の位置へ書けるかどうかを確かめる -/
def checkLiteral (bs : List Bound) : Ty × Arg × Nat → Except Failure Unit
  | (.param p, a, i) =>
    match find bs p, a with
    | some b, .int v => if converts (intLiteral v) b.ty then .ok () else .error (clash b ⟨p, intLiteral v, i⟩)
    | some b, .real => if converts (.named "double") b.ty then .ok () else .error (clash b ⟨p, .named "double", i⟩)
    | _, _ => .ok ()
  | _ => .ok ()

/-- 代入先の型で、実引数の位置に現れない型パラメータを束縛する（規則4） -/
def bindTarget (ret : Ty) (target : Option Ty) (bs : List Bound) : List Bound :=
  match target with
  | none => bs
  | some t =>
    match unify 0 true ret t [] with
    | .ok found => bs ++ found.filter fun b => (find bs b.param).isNone
    | .error _ => bs

/-- ジェネリック関数の宣言（型パラメータ、仮引数の型、戻り値の型） -/
structure Sig where
  name : String
  params : List String
  formals : List Ty
  ret : Ty
  deriving Repr, Inhabited

/-- 呼び出しの型引数（宣言の順。`explicit` は、明示した型引数） -/
def infer (f : Sig) (explicit : List Ty) (args : List Arg) (target : Option Ty := none) : Except Failure (List Ty) := do
  let slots := (f.formals.zip args).zipIdx.map fun ((t, a), i) => (t, a, i + 1)
  let given := (f.params.zip explicit).map fun (p, t) => (⟨p, t, 0⟩ : Bound)
  let bs ← bindTyped slots given
  let bs := bindTarget f.ret target (bindLiterals slots f.params bs)
  let _ ← slots.mapM (checkLiteral bs)
  f.params.mapM fun p => match find bs p with
    | some b => .ok b.ty
    | none => .error (.unbound p)

/-- 特殊化した関数の型（型パラメータを、束縛した型に置き換える。規則6） -/
def instantiate (f : Sig) (tys : List Ty) : List Ty × Ty :=
  let env := fun n => ((f.params.zip tys).find? (·.1 == n)).map (·.2)
  (f.formals.map (·.subst env), f.ret.subst env)

/-- 診断に含まれる文字列（10.9節と、チュートリアルの文面） -/
def Failure.text (f : String) : Failure → Option String
  | .conflict a b =>
    let origin := if a.source == 0 then s!"explicitly specified as '{a.ty.text}'" else s!"'{a.ty.text}' from argument {a.source}"
    some s!"Conflicting types for type parameter '{a.param}' in call to generic function '{f}': {origin}, but '{b.ty.text}' from argument {b.source}"
  | .unbound p => some s!"Cannot infer type parameter '{p}' in call to generic function '{f}'"
  | .mismatch => none

/-! ## 照合の健全性 -/

/-- 束縛から、型パラメータの置き換えを作る -/
def envOf (bs : List Bound) (n : String) : Option Ty := (find bs n).map (·.ty)

theorem find_snoc (bs : List Bound) (b : Bound) (q : String) :
    find (bs ++ [b]) q = (find bs q).or (if b.param == q then some b else none) := by
  simp only [find, List.find?_append, List.find?_cons, List.find?_nil]
  cases b.param == q <;> rfl

/-- 照合は、前からある束縛を変えない -/
theorem unify_keeps {arg : Nat} {inner : Bool} {p t : Ty} {bs bs' : List Bound} (h : unify arg inner p t bs = .ok bs')
    {q : String} {b : Bound} (hb : find bs q = some b) : find bs' q = some b := by
  fun_induction unify arg inner p t bs generalizing bs' with
  | case1 => simp only [Except.ok.injEq] at h; subst h; simp [find_snoc, hb]
  | _ => simp_all

witness unify_keeps (arg := 0) (inner := true) (p := .param "T") (t := .named "int") (bs := [⟨"U", .named "int", 0⟩]) rfl (q := "U") rfl

/-- 型の内側の照合が成功すると、束縛（と、それを広げた束縛）で置き換えた仮引数の型は、実引数の型になる -/
theorem unify_sound {arg : Nat} {inner : Bool} {p t : Ty} {bs bs' env : List Bound} (hi : inner = true) (h : unify arg inner p t bs = .ok bs')
    (hs : ∀ q b, find bs' q = some b → find env q = some b) : p.subst (envOf env) = t := by
  fun_induction unify arg inner p t bs generalizing bs' with
  | case1 => simp only [Except.ok.injEq] at h; subst h; simp_all [find_snoc, Ty.subst, envOf]
  | case2 _ _ _ _ _ hf hc =>
    simp only [hi, Bool.not_true, Bool.false_and, Bool.or_false] at hc
    simp only [Except.ok.injEq] at h; subst h; simp_all [Ty.subst, envOf]
  | case4 _ _ _ _ hc => simp only [hi, Bool.not_true, Bool.false_and, Bool.or_false] at hc; simp_all [Ty.subst]
  | case12 _ _ _ _ _ _ _ _ _ _ _ ih2 ih1 =>
    simp_all [Ty.subst]
    exact ih2 fun q b hb => hs q b (unify_keeps h hb)
  | case15 _ _ _ _ _ _ _ _ ih2 ih1 =>
    simp_all [Ty.subst]
    exact ih2 fun q b hb => hs q b (unify_keeps h hb)
  | case17 _ _ _ _ _ _ _ _ _ _ _ h2 ih3 ih2 ih1 =>
    simp_all [Ty.subst]
    exact ⟨ih3 fun q b hb => hs q b (unify_keeps h (unify_keeps h2 hb)), ih2 fun q b hb => hs q b (unify_keeps h hb)⟩
  | _ => simp_all [Ty.subst]

witness unify_sound (arg := 0) (inner := true) (p := .param "T") (t := .named "int") (bs := []) (env := [⟨"T", .named "int", 0⟩]) rfl rfl
  (fun _ _ h => h)

/-- 照合で決まった束縛を仮引数の型へ代入すると、実引数の型になる（規則2の、型の内側の場合） -/
theorem unify_subst {arg : Nat} {p t : Ty} {bs bs' : List Bound} (h : unify arg true p t bs = .ok bs') : p.subst (envOf bs') = t :=
  unify_sound rfl h fun _ _ => id

witness unify_subst (arg := 0) (p := .param "T") (t := .named "int") (bs := []) rfl

end CmVerify.Spec.Generic
