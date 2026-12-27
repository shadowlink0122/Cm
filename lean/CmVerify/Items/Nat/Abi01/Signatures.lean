import CmVerify.Gen.Basic
import CmVerify.Target.Llvm.Parse

/-!
# IRの、関数と呼び出しの型の並び

`cm` が出すLLVM IRから、構造体の型の定義、関数の定義と宣言、関数の呼び出しを読む。
属性と値は捨てて、型の並びだけを残す（隠した出力用のポインタの `sret` だけは残す）。

- `problems`: 呼び出しの型の並びが、呼ばれる関数の型の並びと同じかどうかを調べる
- `departure`: 関数の定義が、構造体の渡し方の決まりのとおりの形かどうかを調べる
-/

namespace CmVerify.Items.Nat.Abi01

open CmVerify.Llvm.Parse

/-- 型の最初の字句か -/
def opens : Tok → Bool
  | .word w => ["void", "ptr", "half", "float", "double"].contains w || (w.startsWith "i" && (Str.dropFirst w 1).isNat)
  | .local _ | .punct '[' | .punct '{' | .punct '<' => true
  | _ => false

/-- 最初の字句が開く括弧なら、対応する閉じる括弧まで（括弧でなければ1つ）と、残り -/
def balanced (ts : List Tok) : List Tok × List Tok := go ts 0 []
where
  go : List Tok → Nat → List Tok → List Tok × List Tok
    | [], _, acc => (acc.reverse, [])
    | t :: rest, depth, acc =>
      let depth := match t with
        | .punct '(' | .punct '[' | .punct '{' | .punct '<' => depth + 1
        | .punct ')' | .punct ']' | .punct '}' | .punct '>' => depth - 1
        | _ => depth
      if depth == 0 then ((t :: acc).reverse, rest) else go rest depth (t :: acc)

/-- 型の前にある属性（`noundef`、`align 8`、`dereferenceable(16)` など）を飛ばす -/
def skipAttributes (ts : List Tok) : List Tok := go ts.length ts
where
  go : Nat → List Tok → List Tok
    | 0, ts => ts
    | _, [] => []
    | n + 1, t :: rest =>
      if opens t then t :: rest
      else match rest with
        | .punct '(' :: _ => go n (balanced rest).2
        | _ => go n rest

/-- 型を1つ読む（属性は飛ばす） -/
def takeType (ts : List Tok) : Option (List Tok × List Tok) :=
  match skipAttributes ts with
  | [] => none
  | ts => some (balanced ts)

/-- 型の表記 -/
def typeText (ts : List Tok) : String :=
  " ".intercalate <| ts.map fun
    | .word w => w
    | .local n => "%" ++ n
    | .num v => toString v
    | .punct c => c.toString
    | t => reprStr t

/-- 関数の定義か宣言 -/
structure Signature where
  name : String
  returns : String
  params : List String
  /-- 可変長引数を取るか -/
  variadic : Bool := false
  /-- 隠した出力用のポインタ（最初の仮引数の `sret`）が指す型 -/
  hidden : Option String := none
  deriving Inhabited, BEq, Repr

/-- 関数の呼び出し（`callee` が `none` なら、関数ポインタの値を通した呼び出し） -/
structure Call where
  callee : Option String
  returns : String
  args : List String
  deriving Inhabited, BEq, Repr

/-- 読んだIR -/
structure Module where
  /-- 名前の付いた型と、その定義 -/
  types : List (String × List Tok) := []
  functions : List Signature := []
  calls : List Call := []
  /-- 呼び出し先のほかの場所に書かれた、グローバルの名前（アドレスを取られた関数を含む） -/
  taken : List String := []
  /-- 読めなかった行 -/
  unreadable : List String := []
  deriving Inhabited

/-- 括弧の中の、型の並びと、最初の `sret` の型 -/
def typesIn (ts : List Tok) : Option (List String × Option String) := do
  let parts := splitTop ((ts.drop 1).take (ts.length - 2)) 0 [] []
  let names ← parts.mapM fun p => if p == [.word "..."] then some "..." else (takeType p).map (typeText ·.1)
  let hidden := match (parts.headD []).dropWhile (· != .word "sret") with
    | _ :: rest => some (typeText (((balanced rest).1.drop 1).dropLast))
    | [] => none
  return (names, hidden)

/-- `define` か `declare` の後ろを読む -/
def signature (ts : List Tok) : Option Signature := do
  let (returns, rest) ← takeType ts
  match rest with
  | .global name :: rest =>
    let (params, hidden) ← typesIn (balanced rest).1
    return { name, returns := typeText returns, params := params.filter (· != "..."), variadic := params.contains "...", hidden }
  | _ => none

/-- `call` の後ろを読む（可変長引数の関数では、戻り値の型の後に、関数の型が付く） -/
def callOf (ts : List Tok) : Option Call := do
  let (returns, rest) ← takeType ts
  let rest := match rest with | .punct '(' :: _ => (balanced rest).2 | _ => rest
  match rest with
  | .global name :: rest => return { callee := some name, returns := typeText returns, args := (← typesIn (balanced rest).1).1 }
  | .local _ :: rest => return { callee := none, returns := typeText returns, args := (← typesIn (balanced rest).1).1 }
  | _ => none

/-- 字句の列の、呼び出しの `call` より後ろ（呼び出しの命令でなければ `none`） -/
def afterCall (ts : List Tok) : Option (List Tok) :=
  let ts := match ts with | .local _ :: .punct '=' :: rest => rest | _ => ts
  let ts := match ts with | .word w :: rest => if ["tail", "musttail", "notail"].contains w then rest else ts | _ => ts
  match ts with
  | .word "call" :: rest => some rest
  | _ => none

/-- 1行を読み足す（並びは、新しいものが先） -/
def Module.read (m : Module) (line : String) : Module :=
  let ts := if line.contains '@' || line.startsWith "%" || CmVerify.Str.hasSub line " call " then lex line else []
  let globals := fun (ts : List Tok) => ts.filterMap fun | .global n => some n | _ => none
  match ts with
  | [] => m
  | .word "define" :: rest | .word "declare" :: rest =>
    match signature rest with
    | some s => { m with functions := s :: m.functions }
    | none => { m with unreadable := line :: m.unreadable }
  | .local name :: .punct '=' :: .word "type" :: rest => { m with types := (name, rest) :: m.types }
  | .global _ :: .punct '=' :: rest => { m with taken := globals rest ++ m.taken }
  | ts =>
    match afterCall ts with
    | none => { m with taken := globals ts ++ m.taken }
    | some rest =>
      if rest.contains (.word "asm") then m
      else match callOf rest with
        | some c => { m with calls := c :: m.calls, taken := (globals rest).filter (some · != c.callee) ++ m.taken }
        | none => { m with unreadable := line :: m.unreadable }

def Module.of (ir : String) : Module := (ir.splitOn "\n").foldl Module.read {}

/-! ## 呼び出しと定義の突き合わせ -/

def Signature.shown (s : Signature) : String := s!"{s.returns} ({", ".intercalate (s.params ++ if s.variadic then ["..."] else [])})"
def Call.shown (c : Call) : String := s!"{c.returns} ({", ".intercalate c.args})"

/-- 呼び出しの型の並びが、関数と同じか -/
def Signature.fits (s : Signature) (c : Call) : Bool :=
  c.returns == s.returns && (if s.variadic then c.args.take s.params.length == s.params else c.args == s.params)

/-- アドレスを取られた関数（関数ポインタの値を通して呼ばれうる） -/
def Module.addressed (m : Module) : List Signature := m.functions.filter fun s => m.taken.contains s.name

/-- 呼び出しの、定義との違い（無ければ `none`） -/
def Module.problem (m : Module) (c : Call) : Option String :=
  match c.callee with
  | some name =>
    match m.functions.find? (·.name == name) with
    | none => some s!"`{name}` の定義も宣言も無い"
    | some s => if s.fits c then none else some s!"`{name}` は `{s.shown}` なのに、`{c.shown}` として呼んでいる"
  | none => if m.addressed.any (·.fits c) then none else some s!"`{c.shown}` の形の呼び出しに合う、アドレスを取られた関数が無い"

/-- 全ての呼び出しの問題（読めない行があれば、それも問題にする） -/
def Module.problems (m : Module) : List String :=
  Gen.dedup (m.unreadable.map (fun l => s!"読めない行がある: {l}") ++ m.calls.filterMap m.problem)

/-! ## 構造体の渡し方の決まり -/

/-- IRの型の、大きさとアライメント（ポインタが64ビットの機械。詰め物の無い構造体は扱わない） -/
def Module.measure (m : Module) : Nat → List Tok → Option (Nat × Nat)
  | 0, _ => none
  | n + 1, ts =>
    match ts with
    | [.word "ptr"] | [.word "double"] => some (8, 8)
    | [.word "float"] => some (4, 4)
    | [.word w] => ((Str.dropFirst w 1).toNat?).bind fun bits => if [1, 8, 16, 32, 64].contains bits then let b := (bits + 7) / 8; some (b, b) else none
    | [.local name] => (m.types.lookup name).bind (m.measure n)
    | .punct '[' :: .num count :: .word "x" :: rest => do
      let (size, align) ← m.measure n rest.dropLast
      return (size * count.toNat, align)
    | .punct '{' :: rest => do
      let fields ← (splitTop rest.dropLast 0 [] []).mapM (m.measure n)
      let up := fun (x a : Nat) => (x + a - 1) / a * a
      let align := fields.foldl (fun a f => max a f.2) 1
      return (up (fields.foldl (fun at_ f => up at_ f.2 + f.1) 0) align, align)
    | _ => none

/-- 型の表記が、大きさ `size` の、名前の付いた構造体の型か -/
def Module.isStruct (m : Module) (size : Nat) (text : String) : Bool :=
  text.startsWith "%" && (m.measure 8 (lex text)).map (·.1) == some size

/--
関数の定義が、決まりと違う点（無ければ `none`）。

- `params` と `returns` の `none` は、大きさ `size` の構造体、`some t` は、IRの型が `t` の値である
- `limit` は、値で渡す大きさの上限である
- `escapes` は、アドレスを取られた関数かどうかである（隠した出力用のポインタへ変えない）
-/
def Module.departure (m : Module) (limit size : Nat) (name : String) (params : List (Option String)) (returns : Option String) (escapes : Bool := false) : Option String :=
  match m.functions.find? (·.name == name) with
  | none => some s!"`{name}` の定義が無い"
  | some s =>
    let byValue := size ≤ limit
    let hides := returns.isNone && !byValue && !escapes
    let expected := (if hides then [some "ptr"] else []) ++ params.map fun | none => if byValue then none else some "ptr" | some t => some t
    let fits := fun (want : Option String) (got : String) => match want with | none => m.isStruct size got | some t => got == t
    let okParams := expected.length == s.params.length && (expected.zip s.params).all fun (w, g) => fits w g
    let okReturn := if hides then s.returns == "void" else fits returns s.returns
    let okHidden := if hides then (s.hidden.map (m.isStruct size)) == some true else s.hidden.isNone
    if okParams && okReturn && okHidden then none
    else some s!"`{name}` の形 `{s.shown}`{match s.hidden with | some t => s!"（`sret` は `{t}`）" | none => ""} が、{size} バイトの構造体の渡し方と違う"

end CmVerify.Items.Nat.Abi01
