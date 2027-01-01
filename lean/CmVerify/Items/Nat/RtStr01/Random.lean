import CmVerify.Items.Nat.RtStr01.Grid

/-!
# NAT-RT-STR-01 の、擬似乱数の検査

内容、置き場所、操作の列を、種から作る。
1つの検査は、2つの文字列から始めて、それまでに作った文字列に操作を8回続け、作った文字列を全て出力する。
最後に、全ての文字列をもう一度出力して、どれも変わっていないことを確かめる。
-/

namespace CmVerify.Items.Nat.RtStr01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Items.Cm.Op12 (hasNul boolText)

abbrev Roll := StateM Nat

/-- `0` 以上 `n` 未満の数 -/
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)

def choose [Inhabited α] (xs : List α) : Roll α := do let i ← roll xs.length; return xs[i]!

/-- 内容の文字（符号化のバイト数の違う文字と、空白） -/
def alphabet : List Char := "abcXYZ019 \t{}é日😀".toList

/-- 無作為な内容（`nul` なら、NULも含める） -/
def rollText (nul : Bool) : Roll String := do
  let n ← roll 24
  let mut cs := []
  for _ in [0:n] do
    let c ← choose (if nul then '\x00' :: alphabet else alphabet)
    cs := c :: cs
  return String.ofList cs

/-- 1つの操作（新しい変数 `v` を作る文と、その値） -/
def rollStep (v : String) (vars : List (String × String)) : Roll (List String × String) := do
  let (x, a) ← choose vars
  let (y, b) ← choose vars
  let (z, c) ← choose vars
  let i ← roll 26
  let j ← roll 26
  let k ← roll 4
  let place ← roll putTags.length
  let way ← roll 13
  let simple (e r : String) : List String × String := ([s!"string {v} = {e};"], r)
  match way with
  | 0 => return simple s!"{x}.toUpperCase()" (StringOps.upper a)
  | 1 => return simple s!"{x}.toLowerCase()" (StringOps.lower a)
  | 2 => return simple s!"{x}.trim()" (StringOps.trim a)
  | 3 => return simple s!"{x} + {y}" (a ++ b)
  | 4 => return simple s!"{x} + {y} + {z}" (a ++ b ++ c)
  | 5 => return simple s!"{x}.substring({i}, {j})" (StringOps.substring a i j)
  | 6 => return simple s!"{x}[{i}:]" (StringOps.drop a i)
  | 7 => return simple s!"\"[\{{x}}\{{y}}]\"" s!"[{a}{b}]"
  | 8 => return if Text.byteLen a * k ≤ 160 then simple s!"{x}.repeat({k})" ((StringOps.repeated a k).getD "") else simple x a
  | 9 => return match StringOps.replace a b c with | some r => simple s!"{x}.replace({y}, {z})" r | none => simple s!"{x} + '!'" (a ++ "!")
  | 10 => return ([s!"StringBuilder {v}b();", s!"{v}b.append({x});", s!"{v}b.append({y});", s!"string {v} = {v}b.to_string();"], a ++ b)
  | _ => return simple s!"rtstr_put({x}, {x}.byte_len() as int, {place})" (CString.content a)

def randomCase (seed i : Nat) : ExecCase :=
  let gen : Roll (List String × List (String × String)) := do
    let mut vars := []
    let mut body := []
    for k in [0:2] do
      let t ← rollText (k == 1)
      let (pre, e) := source s!"raw{k}n" t
      vars := vars ++ [(s!"s{k}", t)]
      body := body ++ pre ++ [s!"string s{k} = {e};", say s!"view_text(s{k})"]
    for k in [2:10] do
      let (stmts, value) ← rollStep s!"s{k}" vars
      -- 長くなりすぎた文字列は、短くしてから使う
      let long := Text.byteLen value > 300
      vars := vars ++ [(s!"s{k}", if long then StringOps.substring value 0 40 else value)]
      body := body ++ stmts ++ (if long then [s!"s{k} = s{k}.substring(0, 40);"] else []) ++ [say s!"view_text(s{k})"]
    return (body, vars)
  let (body, vars) := (gen.run (seed * 1000003 + i * 7919 + 17)).1
  let pairs := vars.zip (vars.drop 1)
  extraCase s!"random_{i}" (body ++ [sayAll (pairs.map fun ((x, _), (y, _)) => s!"{x} == {y}"), sayAll (pairs.map fun ((x, _), (y, _)) => s!"{x} < {y}")] ++ vars.map fun (x, _) => say s!"view_text({x})")
    (vars.map (fun (_, a) => view a) ++ [bools (pairs.map fun ((_, a), (_, b)) => a == b), bools (pairs.map fun ((_, a), (_, b)) => Text.lt a b)] ++ vars.map fun (_, a) => view a)
where
  extraCase (name : String) (body expect : List String) : ExecCase := written name common body expect

def randomCases (level : Level) (seed : Nat) : List ExecCase := (List.range (match level with | .quick => 60 | .full => 400)).map (randomCase seed)

end CmVerify.Items.Nat.RtStr01
