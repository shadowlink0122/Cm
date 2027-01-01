import CmVerify.Items.Cm.Builtin04.Literals

/-!
# CM-BUILTIN-04 の、疑似乱数の検査

- `random_int_`: 整数の型、値、書式の指定
- `random_float_`: 浮動小数の型、値、書式の指定（値は、10進の7桁までの数と、10のべき）
- `random_text_`: 文字、エスケープ、プレースホルダを並べたリテラル（`\$` の直後に `{` を続けた形は、文書に規則が無いので作らない）
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen
open CmVerify.Spec

/-- 乱数の並びから値を取り出す計算 -/
abbrev Roll := StateM Nat
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)
def pick [Inhabited α] (xs : List α) : Roll α := do pure xs[(← roll xs.length)]!
def times (n : Nat) (r : Roll α) : Roll (List α) := (List.range n).mapM fun _ => r

/-- 書式の指定（`kinds` から基数か科学記法を、`prec` があれば小数点以下の桁数を選ぶ） -/
def rollSpec (kinds : List (Option Format.Kind)) (prec : Bool) : Roll Format.Spec := do
  let width ← roll 26
  let align ← roll 6
  let fill ← pick [' ', '*', '_', '#', '.', '+', '~', '=', '@', '!']
  let align := if width == 0 then none else match align with | 0 | 1 => none | 2 | 3 => some (fill, Format.Align.right) | 4 => some (fill, .left) | _ => some (fill, .center)
  let zero := align.isNone && width > 0 && (← roll 2) == 0
  let digits ← roll 13
  let bare ← roll 5
  pure { align, zero, width, prec := if prec && bare > 0 then some digits else none, kind := ← pick kinds }

/-- 値の並びを、1つの型の仮引数で受け取り、指定の並びで出力する検査 -/
def rowsCase (name ty : String) (specs : List Format.Spec) (values : List (String × (Format.Spec → Option String))) : ExecCase :=
  let line := "[" ++ "|".intercalate (specs.map (hole "v" ·)) ++ "]"
  let fn := s!"void {name}({ty} v) \{\n    println(\"{line}\");\n    string made = \"{line}\";\n    show(made);\n}"
  written name [showDecl, fn] (values.map fun (e, _) => s!"{name}({e});") (values.flatMap fun (_, f) => let v := "[" ++ "|".intercalate (specs.map fun s => (f s).getD "?") ++ "]"; v :: shown v)

def randomInt (name : String) : Roll ExecCase := do
  let ty ← pick Index.IndexTy.all
  let specs ← times 5 (rollSpec [none, none, some .hex, some .hexUpper, some .octal, some .binary] false)
  let values ← times 5 do
    -- 値の桁数を散らす
    let raw := (← roll 65536) * 2 ^ 48 + (← roll 65536) * 2 ^ 32 + (← roll 65536) * 2 ^ 16 + (← roll 65536)
    let v : Int := (raw % 2 ^ ty.width / 2 ^ (← roll ty.width) : Nat)
    let minus := ty.signed && (← roll 2) == 0
    pure (if v > ty.maxVal then v - (2 ^ ty.width : Nat) else if minus then -v else v)
  pure (rowsCase name ty.name specs (values.map fun v => (intLit ty v, fun s => some (intText ty s v))))

def randomFloat (name : String) : Roll ExecCase := do
  let t ← pick floatTys
  let specs ← times 4 (rollSpec [none, none, some .scientific] true)
  let values ← times 5 do
    let m := (← roll 65536) * 152 + (← roll 152)
    let k ← roll 12
    let neg := t.signed && (← roll 3) == 0
    let ds := toString m
    let ds := String.ofList (List.replicate (k + 1 - ds.length) '0') ++ ds
    let text := (ds.take (ds.length - k)).toString ++ "." ++ (if k == 0 then "0" else (ds.drop (ds.length - k)).toString)
    pure (⟨(if neg then "-" else "") ++ text, if neg then -(m : Int) else m, 10 ^ k⟩ : Dec)
  -- 文字列の決まらない値は使わない
  let values := values.filter fun d => specs.all fun s => (Format.float s t.format (t.bits d)).isSome
  pure (rowsCase name t.name specs (values.map fun d => (s!"(({d.text}) as {t.name})", fun s => Format.float s t.format (t.bits d))))

/-- `random_text_` が使う変数（名前、宣言、書式の指定から文字列） -/
def textVars : List (String × String × (Format.Spec → Option String)) := [
  ("a", "int a = -305;", fun s => some (Format.int s 32 (-305))), ("b", "ulong b = (77000000000 as ulong);", fun s => some (Format.int s 64 77000000000)), ("c", "string c = \"é%d\";", fun s => Format.text s "é%d"),
  ("d", "double d = 6.25;", fun s => Format.float s Float.binary64 (Spec.Float.ofRat Float.binary64 25 4 false)), ("e", "bool e = false;", fun s => Format.text s "false"), ("f", "char f = '^';", fun s => Format.text s "^") ]

def randomText (name : String) : Roll ExecCase := do
  let parts ← times ((← roll 14) + 2) do
    match ← roll 9 with
    | 0 => pure ("{{", [])
    | 1 => pure ("}}", [])
    | 2 => pure (← pick ["\\{", "\\}", "\\$ ", "\\\\", "\\\"", "\\x41", "\\u00e9"], [])
    | 3 | 4 => pure (← pick ["a", " ", "z9", "é", "あ", "😀", "%", "%s", "'", ":", "$ ", "-", "[", "]", "()", "//"], [])
    | k => do
      let (n, _, f) ← pick textVars
      let width ← roll 9
      let numeric := ["a", "b", "d"].contains n
      let side ← pick [Format.Align.left, .right, .center]
      let spec : Format.Spec := if k < 7 || width == 0 then {} else if numeric && k == 7 then { width } else { width, align := some ('*', side) }
      let inner := n ++ (if spec.text == "" then "" else ":" ++ spec.text)
      pure ((if (← roll 6) == 0 then "$" else "") ++ "{" ++ inner ++ "}", [(inner, (f spec).getD "?")])
  let src := String.join (parts.map (·.1))
  let v := (Interp.eval (parts.flatMap (·.2)) src).getD "?"
  pure (written name [showDecl] ((textVars.map (·.2.1)) ++ [s!"string made = \"{src}\";", "show(made);", s!"println(\"{src}\");", "string all = \"{a}{b}{c}{d}{e}{f}\";", "println(all.len());"]) (shown v ++ [v, toString (Text.len "-30577000000000é%d6.25false^")]))

/-- 種類ごとの検査の数 -/
def randomCount : Level → Nat
  | .quick => 12
  | .full => 120

def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  (List.range (randomCount level)).flatMap fun n =>
    let make := fun (k : Nat) (g : Roll ExecCase) => (g.run (seed * 1000003 + n * 7919 + k * 104729 + 41)).1
    [make 0 (randomInt s!"random_int_{seed}_{n}"), make 1 (randomFloat s!"random_float_{seed}_{n}"), make 2 (randomText s!"random_text_{seed}_{n}")]

def randomBatches (level : Level) (seed : Nat) : List Batch := chunked "random" 36 (randomCases level seed) ([·])

end CmVerify.Items.Cm.Builtin04
