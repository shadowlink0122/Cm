import CmVerify.Target.Llvm.Ast
import CmVerify.Str

/-!
# LLVM IRのテキストを読む

`cm compile --lir-opt` が出すテキストから、関数の定義と文字列の定数を読む。
宣言、属性、メタデータの行は読み飛ばす。
1行に1命令である前提で読み、複数行にわたる `switch` だけは行をつないでから読む。
-/

namespace CmVerify.Llvm.Parse

open CmVerify

/-- 字句 -/
inductive Tok where
  | local (s : String)
  | global (s : String)
  /-- キーワード、型、ラベルの名前 -/
  | word (s : String)
  | num (v : Int)
  /-- `c"..."` と `"..."` の中身 -/
  | str (s : String)
  | punct (c : Char)
  /-- `#0` などの属性の組 -/
  | attr (s : String)
  /-- `!dbg`、`!0` などのメタデータ -/
  | mdata (s : String)
  deriving Repr, BEq, Inhabited

/-- 名前に使える文字 -/
def isNameChar (c : Char) : Bool :=
  c.isAlphanum || c == '.' || c == '_' || c == '$' || c == '-'

/-- 16進の数字の値 -/
def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c ∧ c ≤ '9' then some (c.toNat - Char.toNat '0')
  else if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - Char.toNat 'a' + 10)
  else if 'A' ≤ c ∧ c ≤ 'F' then some (c.toNat - Char.toNat 'A' + 10)
  else none

/-- 引用符の中身を読み、閉じる `"` の後ろの残りと一緒に返す（`\XX` は16進のバイト） -/
def readStr : Nat → List Char → List Char → String × List Char
  | 0, cs, acc => (String.ofList acc.reverse, cs)
  | _, [], acc => (String.ofList acc.reverse, [])
  | _ + 1, '"' :: rest, acc => (String.ofList acc.reverse, rest)
  | n + 1, '\\' :: a :: b :: rest, acc =>
    match hexVal a, hexVal b with
    | some x, some y => readStr n rest (Char.ofNat (x * 16 + y) :: acc)
    | _, _ => readStr n (b :: rest) (a :: acc)
  | n + 1, c :: rest, acc => readStr n rest (c :: acc)

/-- 1行を字句に分ける（`;` から後ろは注釈として捨てる） -/
def tokenize : Nat → List Char → Array Tok → Array Tok
  | 0, _, acc => acc
  | _, [], acc => acc
  | n + 1, c :: rest, acc =>
    if c == ';' then acc
    else if c.isWhitespace then tokenize n rest acc
    else if c == '%' || c == '@' then
      let mk := fun (s : String) => if c == '%' then Tok.local s else Tok.global s
      match rest with
      | '"' :: r2 =>
        let (s, r3) := readStr r2.length r2 []
        tokenize n r3 (acc.push (mk s))
      | _ =>
        let (nm, r2) := rest.span isNameChar
        tokenize n r2 (acc.push (mk (String.ofList nm)))
    else if c == '#' then
      let (nm, r2) := rest.span isNameChar
      tokenize n r2 (acc.push (.attr (String.ofList nm)))
    else if c == '!' then
      let (nm, r2) := rest.span isNameChar
      tokenize n r2 (acc.push (.mdata (String.ofList nm)))
    else if c == 'c' && rest.head? == some '"' then
      let r1 := rest.drop 1
      let (s, r2) := readStr r1.length r1 []
      tokenize n r2 (acc.push (.str s))
    else if c == '"' then
      let (s, r2) := readStr rest.length rest []
      tokenize n r2 (acc.push (.str s))
    else if c.isDigit || (c == '-' && (rest.head?.map Char.isDigit).getD false) then
      let (ds, r2) := rest.span isNameChar
      let text := String.ofList (c :: ds)
      match text.toInt? with
      | some v => tokenize n r2 (acc.push (.num v))
      | none => tokenize n r2 (acc.push (.word text))
    else if isNameChar c then
      let (nm, r2) := rest.span isNameChar
      tokenize n r2 (acc.push (.word (String.ofList (c :: nm))))
    else tokenize n rest (acc.push (.punct c))

/-- 1行を字句の列にする -/
def lex (line : String) : List Tok :=
  let cs := line.toList
  (tokenize (cs.length + 1) cs #[]).toList

/-- 型を表す字句なら型を返す（属性のキーワードは型にしない） -/
def typeOf? : Tok → Option Ty
  | .word s =>
    if s == "ptr" then some .ptr
    else if s == "void" then some .void
    else if s == "float" || s == "double" || s == "half" then some (.other s)
    else if s.startsWith "i" then (Str.dropFirst s 1).toNat?.map Ty.int
    else none
  | .local s => some (.other ("%" ++ s))
  | _ => none

/-- 被演算子を表す字句を読む -/
def operandOf : Tok → Operand
  | .local s => .local s
  | .global s => .global s
  | .num v => .const v
  | .word "true" => .const 1
  | .word "false" => .const 0
  | .word "null" => .null
  | .word "poison" => .poison
  | .word "undef" => .undef
  | .word "zeroinitializer" => .const 0
  | t => .other (reprStr t)

/-- 括弧の外にある `,` で字句の列を分ける -/
def splitTop : List Tok → Nat → List Tok → List (List Tok) → List (List Tok)
  | [], _, cur, acc => (acc ++ [cur]).filter (!·.isEmpty)
  | t :: rest, depth, cur, acc =>
    match t with
    | .punct ',' => if depth == 0 then splitTop rest depth [] (acc ++ [cur]) else splitTop rest depth (cur ++ [t]) acc
    | .punct '(' | .punct '[' | .punct '{' | .punct '<' => splitTop rest (depth + 1) (cur ++ [t]) acc
    | .punct ')' | .punct ']' | .punct '}' | .punct '>' => splitTop rest (depth - 1) (cur ++ [t]) acc
    | _ => splitTop rest depth (cur ++ [t]) acc

/-- 先頭の `(` に対応する `)` までの中身と、その後ろを返す -/
def inParens : List Tok → Nat → List Tok → Option (List Tok × List Tok)
  | [], _, _ => none
  | t :: rest, depth, acc =>
    match t with
    | .punct '(' => if depth == 0 then inParens rest 1 acc else inParens rest (depth + 1) (acc ++ [t])
    | .punct ')' => if depth == 1 then some (acc, rest) else inParens rest (depth - 1) (acc ++ [t])
    | _ => if depth == 0 then none else inParens rest depth (acc ++ [t])

/-- 関数名（`@name(`）の位置で、前の字句、名前、後ろの字句に分ける -/
def splitAtCallee : List Tok → List Tok → Option (List Tok × String × List Tok)
  | [], _ => none
  | .global g :: .punct '(' :: rest, pre => some (pre, g, .punct '(' :: rest)
  | t :: rest, pre => splitAtCallee rest (pre ++ [t])

/--
値が条件に合わないと poison になる属性（`nonnull` など）を含むかどうか。
変換はこの条件を扱わないので、アドレスの分からない値に付いていたら読まない。
-/
def restricts (ts : List Tok) : Bool :=
  ts.any fun t => match t with
    | .word "nonnull" | .word "dereferenceable" | .word "dereferenceable_or_null" | .word "align" => true
    | _ => false

/-- 読んだ値が条件に合わないと、poison か未定義の動作になるメタデータを含むかどうか -/
def restrictsLoad (ts : List Tok) : Bool :=
  ts.any fun t => match t with
    | .mdata s => ["nonnull", "dereferenceable", "dereferenceable_or_null", "align", "range", "noundef"].contains s
    | _ => false

/-- 型の後ろに値が続く引数（`i32 noundef %x`）を読む。間の属性は読み飛ばす -/
def typedValue (ts : List Tok) : Option (Ty × Operand) := do
  let t ← ts.head?
  let ty ← typeOf? t
  let v ← ts.getLast?
  if ts.length < 2 then none
  else match operandOf v with
    -- 定数のアドレスは、`nonnull` などの条件に合う
    | .global g => some (ty, .global g)
    | o => if restricts ts then none else some (ty, o)

/-- 値を作る命令を読む -/
def parseValueInst (dst : String) (op : String) (rest : List Tok) (line : String) : Inst :=
  let isFlag := fun (t : Tok) => match t with
    | .word "nsw" | .word "nuw" | .word "exact" => true
    | _ => false
  let flags := (rest.takeWhile isFlag).filterMap fun t => match t with
    | .word s => some s
    | _ => none
  let r := rest.dropWhile isFlag
  let binOps := ["add", "sub", "mul", "sdiv", "udiv", "srem", "urem", "and", "or", "xor", "shl", "lshr", "ashr"]
  let castOps := ["trunc", "zext", "sext", "bitcast", "ptrtoint", "inttoptr"]
  if binOps.contains op then
    match r with
    | [tyT, aT, .punct ',', bT] =>
      match typeOf? tyT with
      | some ty => .bin dst op flags ty (operandOf aT) (operandOf bT)
      | none => .unknown line
    | _ => .unknown line
  else if op == "icmp" then
    match r with
    | [.word pred, tyT, aT, .punct ',', bT] =>
      match typeOf? tyT with
      | some ty => .icmp dst pred ty (operandOf aT) (operandOf bT)
      | none => .unknown line
    | _ => .unknown line
  else if op == "select" then
    match splitTop r 0 [] [] with
    | [c, a, b] =>
      match typedValue c, typedValue a, typedValue b with
      | some (_, cv), some (ty, av), some (_, bv) => .select dst cv ty av bv
      | _, _, _ => .unknown line
    | _ => .unknown line
  else if castOps.contains op then
    match r with
    | [tyT, aT, .word "to", ty2T] =>
      match typeOf? tyT, typeOf? ty2T with
      | some ty, some ty2 => if flags.isEmpty then .cast dst op ty (operandOf aT) ty2 else .unknown line
      | _, _ => .unknown line
    | _ => .unknown line
  else if op == "getelementptr" then
    let isGepFlag := fun (t : Tok) => match t with
      | .word "inbounds" => true
      | _ => false
    let gepFlags := (r.takeWhile isGepFlag).filterMap fun t => match t with
      | .word s => some s
      | _ => none
    -- 添字が2つ以上の形（配列と構造体の中の位置）は読まない
    match splitTop (r.dropWhile isGepFlag) 0 [] [] with
    | [[elemT], [.word "ptr", baseT], [idxTyT, idxT]] =>
      match typeOf? elemT, typeOf? idxTyT with
      | some elem, some idxTy => .gep dst gepFlags elem (operandOf baseT) idxTy (operandOf idxT)
      | _, _ => .unknown line
    | _ => .unknown line
  else if op == "alloca" then
    match splitTop r 0 [] [] with
    | [tyT] :: _ =>
      match typeOf? tyT with
      | some ty => .alloca dst ty
      | none => .unknown line
    | _ => .unknown line
  else if op == "load" then
    match splitTop r 0 [] [] with
    | [tyT] :: [.word "ptr", pT] :: rest =>
      match typeOf? tyT with
      | some ty => if restrictsLoad rest.flatten then .unknown line else .load dst ty (operandOf pT)
      | none => .unknown line
    | _ => .unknown line
  else if op == "phi" then
    match r with
    | tyT :: items =>
      match typeOf? tyT with
      | none => .unknown line
      | some ty =>
        let pairs := (splitTop items 0 [] []).map fun item =>
          let inner := (item.filter fun t => t != .punct '[' && t != .punct ']')
          match splitTop inner 0 [] [] with
          | [[v], [.local l]] => some (operandOf v, l)
          | _ => none
        if pairs.all (·.isSome) then .phi dst ty (pairs.filterMap id) else .unknown line
    | [] => .unknown line
  else .unknown line

/-- `call` の後ろを読む -/
def parseCall (dst : String) (rest : List Tok) (line : String) : Inst :=
  match splitAtCallee rest [] with
  | none => .unknown line
  | some (pre, callee, post) =>
    match pre.findSome? typeOf?, inParens post 0 [] with
    | some ret, some (argToks, _) =>
      let args := (splitTop argToks 0 [] []).map typedValue
      if args.all (·.isSome) && !restricts pre then .call dst ret callee (args.filterMap id) else .unknown line
    | _, _ => .unknown line

/-- `switch` の分岐先の並び（`i32 0, label %a i32 1, label %b`）を読む -/
def switchCases : List Tok → List (Int × String) → Option (List (Int × String))
  | [], acc => some acc
  | [.punct ']'], acc => some acc
  | _ :: .num c :: .punct ',' :: .word "label" :: .local l :: rest, acc => switchCases rest (acc ++ [(c, l)])
  | _, _ => none

/-- 1行の命令を読む。終端の命令なら右側を返す -/
def parseLine (line : String) : Inst ⊕ Term :=
  let ts := lex line
  match ts with
  | .local d :: .punct '=' :: .word op :: rest =>
    match op, rest with
    | "call", r => .inl (parseCall d r line)
    | "tail", .word "call" :: r => .inl (parseCall d r line)
    | "musttail", .word "call" :: r => .inl (parseCall d r line)
    | "notail", .word "call" :: r => .inl (parseCall d r line)
    | _, _ => .inl (parseValueInst d op rest line)
  | .word "call" :: r => .inl (parseCall "" r line)
  | .word "tail" :: .word "call" :: r => .inl (parseCall "" r line)
  | .word "musttail" :: .word "call" :: r => .inl (parseCall "" r line)
  | .word "notail" :: .word "call" :: r => .inl (parseCall "" r line)
  | .word "store" :: r =>
    match splitTop r 0 [] [] with
    | [tyT, vT] :: [.word "ptr", pT] :: _ =>
      match typeOf? tyT with
      | some ty => .inl (.store ty (operandOf vT) (operandOf pT))
      | none => .inl (.unknown line)
    | _ => .inl (.unknown line)
  | [.word "ret", .word "void"] => .inr (.ret .void none)
  | [.word "ret", tyT, vT] =>
    match typeOf? tyT with
    | some ty => .inr (.ret ty (some (operandOf vT)))
    | none => .inr (.unknown line)
  | [.word "br", .word "label", .local l] => .inr (.br l)
  | [.word "br", _, cT, .punct ',', .word "label", .local t, .punct ',', .word "label", .local f] =>
    .inr (.condBr (operandOf cT) t f)
  | .word "switch" :: tyT :: vT :: .punct ',' :: .word "label" :: .local d :: .punct '[' :: rest =>
    match typeOf? tyT, switchCases rest [] with
    | some ty, some cases => .inr (.switch ty (operandOf vT) d cases)
    | _, _ => .inr (.unknown line)
  | [.word "unreachable"] => .inr .unreachable
  | _ => .inl (.unknown line)

/-- ラベルの行なら名前を返す -/
def labelOf? (line : String) : Option String :=
  match lex line with
  | [.word l, .punct ':'] => some l
  | [.num n, .punct ':'] => some (toString n)
  | _ => none

/-- 複数行にわたる `switch` を1行につなぐ -/
def joinSwitch (lines : List String) : List String :=
  let step := fun (st : Array String × Option String) (l : String) =>
    match st with
    | (acc, some cur) =>
      let cur' := cur ++ " " ++ (Str.trim l)
      if l.contains ']' then (acc.push cur', none) else (acc, some cur')
    | (acc, none) =>
      let t := (Str.trim l)
      if t.startsWith "switch " && !t.contains ']' then (acc, some t) else (acc.push l, none)
  let (acc, rest) := lines.foldl step (#[], none)
  (match rest with
   | some cur => acc.push cur
   | none => acc).toList

/-- 関数の本体の行から基本ブロックの並びを作る -/
def parseBlocks (entry : String) (lines : List String) : Except String (List Block) :=
  let init : Except String (Array Block × Option (String × Array Inst)) := .ok (#[], some (entry, #[]))
  let res := (joinSwitch lines).foldl (init := init) fun st l =>
    match st with
    | .error e => .error e
    | .ok (blocks, cur) =>
      if (Str.trim l).isEmpty then .ok (blocks, cur)
      else match labelOf? l with
        | some lab =>
          match cur with
          | some (curLab, insts) =>
            if insts.isEmpty && curLab == entry && blocks.isEmpty then .ok (blocks, some (lab, #[]))
            else .error s!"ブロック {curLab} に終端の命令が無い"
          | none => .ok (blocks, some (lab, #[]))
        | none =>
          match cur with
          | none => .error s!"ラベルの無い命令: {(Str.trim l)}"
          | some (lab, insts) =>
            match parseLine l with
            | .inl i => .ok (blocks, some (lab, insts.push i))
            | .inr t => .ok (blocks.push { label := lab, insts := insts.toList, term := t }, none)
  match res with
  | .error e => .error e
  | .ok (blocks, none) => .ok blocks.toList
  | .ok (_, some (lab, _)) => .error s!"ブロック {lab} に終端の命令が無い"

/-- `define` の行と本体の行から関数を読む -/
def parseFunc (header : String) (body : List String) : Except String Func := do
  let ts := lex header
  let some (pre, name, post) := splitAtCallee ts []
    | throw s!"関数名が読めない: {header}"
  let some ret := pre.findSome? typeOf?
    | throw s!"戻り値の型が読めない: {header}"
  let some (paramToks, _) := inParens post 0 []
    | throw s!"仮引数が読めない: {header}"
  if restricts pre || restricts paramToks then throw s!"値の条件を付ける属性には対応していない: {header}"
  let params ← (splitTop paramToks 0 [] []).mapM fun p =>
    match p.head?.bind typeOf?, p.getLast? with
    | some ty, some (.local n) => pure (ty, n)
    | _, _ => throw s!"仮引数が読めない: {header}"
  -- 名前の無い入口のブロックは、番号の付いた仮引数の次の番号になる
  let numbered := (params.filter fun (_, n) => n.toNat?.isSome).length
  let blocks ← parseBlocks (toString numbered) body
  pure { name, ret, params, blocks }

/-- モジュールのテキストを読む。読めなかった関数は名前（または行）と理由を返す -/
def parseModule (text : String) : Module × List (String × String) :=
  let lines := text.splitOn "\n"
  let init : Array Func × Array (String × String) × Array (String × String) × Option (String × Array String) :=
    (#[], #[], #[], none)
  let (funcs, strs, bad, _) := lines.foldl (init := init) fun (funcs, strs, bad, cur) l =>
    match cur with
    | some (h, acc) =>
      if (Str.trim l) == "}" then
        match parseFunc h acc.toList with
        | .ok f => (funcs.push f, strs, bad, none)
        | .error e => (funcs, strs, bad.push (h, e), none)
      else (funcs, strs, bad, some (h, acc.push l))
    | none =>
      if l.startsWith "define " then (funcs, strs, bad, some (l, #[]))
      else if l.startsWith "@" then
        match lex l with
        | .global g :: .punct '=' :: rest =>
          match rest.find? fun t => match t with
              | .str _ => true
              | _ => false with
          | some (.str s) =>
            let s' := if s.endsWith "\x00" then Str.dropLast s 1 else s
            (funcs, strs.push (g, s'), bad, none)
          | _ => (funcs, strs, bad, none)
        | _ => (funcs, strs, bad, none)
      else (funcs, strs, bad, none)
  ({ funcs := funcs.toList, strings := strs.toList }, bad.toList)

end CmVerify.Llvm.Parse
