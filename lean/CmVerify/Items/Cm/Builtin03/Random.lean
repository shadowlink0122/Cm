import CmVerify.Items.Cm.Builtin03.Forms

/-!
# CM-BUILTIN-03 の、疑似乱数の検査

符号化のバイト数の違う文字を混ぜた文字列に、文字列を返すメソッドを1回から6回続けて適用し、最後に、値のバイトの並びと、位置と検索のメソッドの結果を出力する。

- 適用のしかたは、変数に入れる形と、続けて呼ぶ形を混ぜる
- 位置は、範囲の外と、負の開始を含む
- `replace` は、出現が0回か1回の文字列だけに使う
-/

namespace CmVerify.Items.Cm.Builtin03

open CmVerify.Gen
open CmVerify.Spec

/-- 乱数の並びから値を取り出す計算 -/
abbrev Roll := StateM Nat
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)
/-- `lo` から `hi` までの整数 -/
def between (lo hi : Int) : Roll Int := do pure (lo + ((← roll (hi - lo + 1).toNat) : Int))

/-- 文字列に使う文字 -/
def alphabet : Array String := #["a", "b", "Z", "q", "M", "0", " ", "\t", "-", "é", "ß", "あ", "語", "😀", "\u00a0", "{", "%"]

def rollText (most : Nat) : Roll String := do
  let n ← roll (most + 1)
  pure (String.join (← (List.range n).mapM fun _ => do pure alphabet[(← roll alphabet.size)]!))

/-- 途中の文字列（値と、Cmの式） -/
structure Step where
  /-- ここまでの文 -/
  body : List String
  /-- 文字列を表す式 -/
  expr : String
  text : String
  /-- 変数の数 -/
  vars : Nat

/-- 位置 `v` を、リテラルか、変数で書く（宣言の文と、式） -/
def place (st : Step) (v : Int) : Roll (Step × String) := do
  if (← roll 2) == 0 then pure (st, intText v)
  else pure ({ st with body := st.body ++ [s!"int p{st.vars} = {v};"], vars := st.vars + 1 }, s!"p{st.vars}")

/-- 1回の適用 -/
def apply (st : Step) : Roll Step := do
  let s := st.text
  let n := Text.len s
  let kind ← roll 8
  let (st, expr, text) ← match kind with
    | 0 => pure (st, s!"{st.expr}.trim()", StringOps.trim s)
    | 1 => pure (st, s!"{st.expr}.toUpperCase()", StringOps.upper s)
    | 2 => pure (st, s!"{st.expr}.toLowerCase()", StringOps.lower s)
    | 3 | 4 => do
      let a ← between (-(n : Int) - 1) (n + 1)
      let b ← between 0 (n + 2)
      let (st, x) ← place st a
      let (st, y) ← place st b
      let form ← roll 4
      pure (st, (match form with | 0 => s!"{st.expr}.substring({x}, {y})" | 1 => s!"{st.expr}.slice({x}, {y})" | 2 => s!"{st.expr}[{x}:{y}]" | _ => s!"{st.expr}[{x}:]"),
        if form == 3 then StringOps.drop s a else StringOps.substring s a b)
    | 5 => do let k ← roll 4; let k := if n > 40 then 1 else k; pure (st, s!"{st.expr}.repeat({k})", (StringOps.repeated s k).getD "")
    | 6 => do
      let a ← roll (n + 1)
      let old := StringOps.substring s a (a + 1 + (← roll 3))
      let new ← rollText 3
      match StringOps.replace s old new with
      | some t => pure (st, s!"{st.expr}.replace({Op12.lit old}, {Op12.lit new})", t)
      | none => pure (st, s!"{st.expr}.trim()", StringOps.trim s)
    | _ => do let t ← rollText 5; pure ({ st with body := st.body ++ [s!"string v{st.vars} = {st.expr} + {Op12.lit t};"], vars := st.vars + 1 }, s!"v{st.vars}", s ++ t)
  -- 半分は変数に入れ、半分は続けて呼ぶ
  if (← roll 2) == 0 then pure { body := st.body ++ [s!"string v{st.vars} = {expr};"], expr := s!"v{st.vars}", text, vars := st.vars + 1 }
  else pure { st with expr, text }

def randomCase (seed n : Nat) : ExecCase :=
  let gen : Roll ExecCase := do
    let text ← rollText 16
    let last ← (List.range ((← roll 6) + 1)).foldlM (fun st _ => apply st) { body := [s!"string s = {Op12.lit text};"], expr := "s", text, vars := 0 }
    let r := last.text
    let size := Text.len r
    let i ← between (-1) size
    let k ← between (-1) (Text.byteLen r)
    let a ← roll (size + 1)
    let own := StringOps.substring r a (a + 1 + (← roll 3))
    let other ← rollText 2
    let keys := ([own, other].filter (· != "")).map fun t => (Op12.lit t, t)
    let body := last.body ++ [s!"string r = {last.expr};", s!"show(\"r\", r, {Op12.printable r});", outAll [s!"r.codepoint_at({i})", s!"r.charAt({i}) as int", s!"r.byte_at({k})", "r.first() as int", "r.last() as int", "r.chars().len()"]] ++ keys.map fun (l, _) => s!"search(r, {l});"
    pure (written s!"random_{seed}_{n}" (showDecls ++ [searchGroup.decl]) body
      ([shown "r" r (Op12.printable r), s!"{StringOps.codepointAt r i} {StringOps.charAt r i} {StringOps.byteAt r k} {StringOps.first r} {StringOps.last r} {size}"] ++ keys.map fun (_, t) => searchLine r t))
  (gen.run (seed * 1000003 + n * 7919 + 29)).1

def randomCount : Level → Nat
  | .quick => 24
  | .full => 240

end CmVerify.Items.Cm.Builtin03
