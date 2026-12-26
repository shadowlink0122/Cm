import CmVerify.Items.Cm.Gen03.Machine

/-!
# CM-GEN-03 で使う、ジェネリックなenumと、入れ子の構造体を1つの型として扱うもの

enumの値は、値を仮引数で受けて包む関数で作り、`match` で文字列にする関数で見る。
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericNest (Nest Path)

/-- 入れ子の構造体を、1つの型として扱う（値は、葉を仮引数で受けて代入する関数で作る） -/
def Nested.asKind (t : Nested) : Kind :=
  let ls := t.leaves.zipIdx
  { tag := t.tag, spec := t.ty, layout := .struct (t.leaves.map (·.2.layout))
    uses := t.leaves.flatMap (·.2.uses) ++ declsOf 8 t.ty ++ [
      fn (s!"{t.text} fresh_{t.tag}(" ++ ", ".intercalate (ls.map fun ((_, k), i) => s!"{k.ty} a{i}") ++ ")")
        ([s!"{t.text} x;"] ++ (ls.map fun ((p, _), i) => s!"{at' "x" p} = a{i};") ++ ["return x;"])]
    lit := fun n => s!"fresh_{t.tag}(" ++ ", ".intercalate (ls.map fun ((_, k), i) => k.lit (n + i)) ++ ")"
    view := fun e => "/".intercalate (t.leaves.map fun (p, k) => k.view (at' e p))
    shown := fun n => "/".intercalate (ls.map fun ((_, k), i) => k.shown (n + i))
    picks := (5, 8)
    zero := (fun e => "/".intercalate (t.leaves.map fun (p, k) => k.zero.1 (at' e p)), "/".intercalate (t.leaves.map fun (_, k) => k.zero.2)) }

/-- enumのバリアント（名前と、ペイロードの型。`none` は、ペイロードが無い） -/
abbrev Variant := String × Option Kind

/-- ジェネリックなenumの特殊化（値の番号を `4` で割った余りが、`3` のときに2つ目のバリアント、ほかは1つ目のバリアントになる） -/
def enumKind (name tag : String) (args : List Kind) (first second : Variant) (decl : List String := []) : Kind :=
  let spec : Ty := match args with | [a] => .app name a.spec | a :: b :: _ => .app2 name a.spec b.spec | [] => .named name
  let ty := (spec.text.replace ">>," "> >,")
  let maker := fun ((v, p) : Variant) => match p with
    | some k => fn s!"{ty} {v.toLower}_{tag}({k.ty} v)" [s!"return {name}::{v}(v);"]
    | none => fn s!"{ty} {v.toLower}_{tag}()" [s!"return {name}::{v};"]
  let arm := fun ((v, p) : Variant) => match p with
    | some k => s!"    {name}::{v}(p) => \{ return \"{v.toLower}({k.view "p"})\"; }"
    | none => s!"    {name}::{v} => \{ return \"{v.toLower}\"; }"
  let make := fun ((v, p) : Variant) (n : Nat) => match p with | some k => s!"{v.toLower}_{tag}({k.lit n})" | none => s!"{v.toLower}_{tag}()"
  let shown := fun ((v, p) : Variant) (n : Nat) => match p with | some k => s!"{v.toLower}({k.shown n})" | none => v.toLower
  { tag, spec, layout := .tagged ([first, second].map fun (_, p) => (p.map (·.layout)).getD (.prim .int))
    uses := args.flatMap (·.uses) ++ decl ++ [maker first, maker second, fn s!"string show_{tag}({ty} o)" (["match (o) {", arm first, arm second, "}", "return \"?\";"])]
    lit := fun n => if n % 4 == 3 then make second n else make first n
    view := fun p => hole s!"show_{tag}({p})"
    shown := fun n => if n % 4 == 3 then shown second n else shown first n
    -- 初期化子なしの宣言の値がどのバリアントになるかは、ここでは確かめない
    picks := (5, 7), zero := (fun _ => "-", "-") }

def option (e : Kind) : Kind := enumKind "Option" ("o_" ++ e.tag) [e] ("Some", some e) ("None", none)
def result (a b : Kind) : Kind := enumKind "Result" s!"r_{a.tag}_{b.tag}" [a, b] ("Ok", some a) ("Err", some b)
def maybe (e : Kind) : Kind := enumKind "Maybe" ("m_" ++ e.tag) [e] ("Just", some e) ("Nothing", none) ["enum Maybe<T> { Just(T), Nothing }"]
def choice (a b : Kind) : Kind := enumKind "Choice" s!"c_{a.tag}_{b.tag}" [a, b] ("Left", some a) ("Right", some b) ["enum Choice<A, B> { Left(A), Right(B) }"]

def li := record "li" [long, int]
def l3 := record "l3" [long, ulong, long]
def cellOf (k : Kind) : Kind := Nested.asKind { tag := "cell_" ++ k.tag, ty := .app "Cell" k.spec, known := k :: scalars }
def bothOf (a b : Kind) : Kind := Nested.asKind { tag := s!"both_{a.tag}_{b.tag}", ty := .app2 "Both" a.spec b.spec, known := [a, b] ++ scalars }
def cells (k : Kind) : Kind := Nested.asKind { tag := "cells_" ++ k.tag, ty := .app "Cell" (.app "Cell" k.spec), known := k :: scalars }

end CmVerify.Items.Cm.Gen03
