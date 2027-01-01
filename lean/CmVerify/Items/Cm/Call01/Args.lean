import CmVerify.Items.Cm.Call01.Kinds

/-!
# CM-CALL-01 の引数の並び、型ごとの往復、構造体の受け渡し

- 引数の並び: 仮引数の型の並びごとに、全ての仮引数を順に出力し、最後の仮引数を返す関数を作る
- 型ごとの往復: 仮引数をそのまま返す、ローカルを返す、呼び出し先で書き換える
- 構造体の受け渡し: 書き換えた構造体を、続けて別の関数へ渡す
-/

namespace CmVerify.Items.Cm.Call01

open CmVerify.Gen
open CmVerify.Spec

/-- スカラーの型の名前 -/
def scalarTags : List String := scalars.map (·.tag)

/-- 番号から値を作る関数が扱う番号（宣言が型ごとに1通りになるように、型だけで決める） -/
def genRange (k : Kind) : List Nat :=
  if ["int", "long", "double"].contains k.tag then List.range 40
  else if scalarTags.contains k.tag then List.range 24
  else List.range 6

/-- 型の宣言と、番号から値を作る関数 -/
def kindDecls (k : Kind) : List String := k.uses ++ [k.genDecl (genRange k)]

/-- 実行時に決まる、番号の値の式 -/
def run (k : Kind) (n : Nat) : String := s!"gen_{k.tag}({n})"

/-- 期待する行 -/
def lines (ls : List String) : List Line := ls.map (Line.exact ·)

/-! ## 引数の並び -/

/-- 自分を呼び直す回数（常に `0`） -/
def holdDecl : String := "int hold_left = 0;"

/--
自分を呼び直す枝（通らない）。
自分を呼ぶ関数は、コンパイラがインライン展開しないので、`-O3` でも、引数と戻り値が呼び出しの規約どおりに渡る。
-/
def holdBranch (again : String) : String := "if (hold_left > 0) { hold_left = hold_left - 1; return " ++ again ++ "; }"

/-- `i` 番目の引数に使う番号（スカラーは `5` から、集約の型は `0` から数える） -/
def argNumber (k : Kind) (i : Nat) : Nat := if scalarTags.contains k.tag then 5 + i % ((genRange k).length - 5) else i % 6

/-- 仮引数の並び -/
def paramList (ks : List Kind) : String := ", ".intercalate (ks.zipIdx.map fun (k, i) => s!"{k.ty} a{i}")

/-- 仮引数を順に出力し、最後の仮引数を返す関数（`held` は、インライン展開されない関数にするかどうか） -/
def takeDecl (held : Bool) (name : String) (ks : List Kind) : String :=
  let again := s!"take_{name}({", ".intercalate ((List.range ks.length).map fun i => s!"a{i}")})"
  let body := (if held then [holdBranch again] else []) ++ ks.zipIdx.map fun (k, i) => say s!"a{i}={k.view s!"a{i}"}"
  match ks.getLast? with
  | some k => fn s!"{k.ty} take_{name}({paramList ks})" (body ++ [s!"return a{ks.length - 1};"])
  | none => fn s!"void take_{name}()" [say "none"]

/-- 期待する行（仮引数の行の後に、戻り値の行） -/
def takeLines (ks : List Kind) (shift : Nat) : List String :=
  let args : List Call.Arg := ks.zipIdx.map fun (k, i) => ⟨k.ty, k.shown (argNumber k (i + shift))⟩
  let arrived := (Call.arrival (ks.map (·.ty)) args).getD ["定義されない呼び出し"]
  match args.getLast? with
  | some a => arrived ++ ["r=" ++ a.shown]
  | none => ["none"]

/-- 引数の並びの検査。`form` は、実引数の書き方で、`shift` は、引数の番号をずらす数である -/
def argsCase (group label : String) (ks : List Kind) (form : String) (shift : Nat := 0) : ExecCase :=
  let held := form != "lit"
  let name := if held then label ++ "_held" else label
  let value := fun (f : Kind → Nat → String) => ", ".intercalate (ks.zipIdx.map fun (k, i) => f k (argNumber k (i + shift)))
  let relay := fn s!"{(ks.getLastD int).ty} relay_{name}({", ".intercalate (ks.zipIdx.reverse.map fun (k, i) => s!"{k.ty} b{i}")})"
    [s!"return take_{name}({", ".intercalate ((List.range ks.length).map fun i => s!"b{i}")});"]
  let expr := match form with
    | "lit" => s!"take_{name}({value (·.lit ·)})"
    | "run" => s!"take_{name}({value run})"
    -- 逆の順に受け取って、元の順に渡し直す
    | _ => s!"relay_{name}({", ".intercalate (ks.zipIdx.reverse.map fun (k, i) => run k (argNumber k (i + shift)))})"
  { name := s!"{group}_{label}_{form}"
    decls := (if held then holdDecl :: ks.flatMap kindDecls else ks.flatMap (·.uses)) ++ [takeDecl held name ks] ++ (if form == "relay" then [relay] else [])
    body := match ks.getLast? with
      | some k => [s!"{k.ty} r = {expr};", say s!"r={k.view "r"}"]
      | none => [expr ++ ";"]
    expect := lines (takeLines ks shift) }

/-- 2つの型を交互に `n` 個並べる -/
def zigzag (a b : Kind) (n : Nat) : List Kind := (List.range n).map fun i => if i % 2 == 0 then a else b

/-- 12の数値の型と `bool` と `char` と `string` を混ぜた並び -/
def everyScalar : List Kind := [tiny, double, ushort, text, ulong, float, bool, int, udouble, char, short, long, utiny, ufloat, uint]

/-- スカラーの引数の並び -/
def argLists : List (String × List Kind) :=
  ((List.range 11).map fun n => (s!"n{n}", List.replicate n int)) ++ [
  ("n16", List.replicate 16 int), ("n32", List.replicate 32 int),
  -- 浮動小数だけの並び（レジスタに入る数の前後）
  ("d8", List.replicate 8 double), ("d9", List.replicate 9 double), ("f10", List.replicate 10 float),
  -- 整数のレジスタと浮動小数のレジスタが、別々に埋まる並び
  ("l9_d9", List.replicate 9 long ++ List.replicate 9 double), ("d9_l9", List.replicate 9 double ++ List.replicate 9 long),
  ("int_double", zigzag int double 16), ("float_long", zigzag float long 20),
  -- スタックに並ぶ、幅の狭い型
  ("tiny12", List.replicate 12 tiny), ("short_tiny", zigzag short tiny 14), ("bool_char", zigzag bool char 13), ("uint_ushort", zigzag uint ushort 12),
  ("text10", List.replicate 10 text), ("every", everyScalar), ("every2", everyScalar ++ everyScalar.reverse) ]

/-- 渡し直しも確かめる並び -/
def relayed : List String := ["n2", "n10", "l9_d9", "int_double", "short_tiny", "text10", "every2"]

/-- 1つの並びの検査 -/
def argCasesOf (group : String) (relay : Bool) (name : String) (ks : List Kind) : List ExecCase :=
  if ks.isEmpty then [argsCase group name ks "lit"]
  else (["lit", "run"] ++ if relay then ["relay"] else []).map (argsCase group name ks)

def argCases : List ExecCase := argLists.flatMap fun (n, ks) => argCasesOf "args" (relayed.contains n) n ks

/-! ## 型ごとの往復 -/

/-- 前後に別の引数を置いて、仮引数をそのまま返す関数 -/
def echoDecl (k : Kind) : String :=
  fn s!"{k.ty} echo_{k.tag}(int before, {k.ty} v, long after)" [say s!"{hole "before"} {k.view "v"} {hole "after"}", "return v;"]

/-- 別の関数の戻り値を、そのまま返す関数（インライン展開されない） -/
def passDecl (k : Kind) : String := fn s!"{k.ty} pass_{k.tag}({k.ty} v)" [holdBranch s!"pass_{k.tag}(v)", s!"return echo_{k.tag}(-1, v, 1);"]

/-- 仮引数の往復（リテラルと、実行時に決まる値） -/
def echoCase (group : String) (k : Kind) : ExecCase :=
  { name := s!"{group}_{k.tag}_echo", decls := holdDecl :: kindDecls k ++ [echoDecl k, passDecl k]
    body := k.picks.flatMap fun n => [
      s!"{k.ty} x{n} = echo_{k.tag}({n}, {k.lit n}, 77);", say (k.view s!"x{n}"),
      s!"{k.ty} y{n} = pass_{k.tag}({run k n});", say (k.view s!"y{n}") ]
    expect := lines (k.picks.flatMap fun n => [s!"{n} {k.shown n} 77", k.shown n, s!"-1 {k.shown n} 1", k.shown n]) }

/-- 書き換えに使う番号（`picks` の最初と違う値になる番号） -/
def changed (k : Kind) : Nat := (k.picks.find? fun n => k.shown n != k.shown (k.picks.headD 0)).getD 1

/-- ローカルに入れてから返す関数（早い `return` と、途中で書き換えたローカルの `return`） -/
def localCase (group : String) (k : Kind) : ExecCase :=
  let a := k.picks.headD 0
  let b := changed k
  { name := s!"{group}_{k.tag}_local"
    decls := k.uses ++ [fn s!"{k.ty} make_{k.tag}(int step)" (
      [s!"if (step > 9) \{ return make_{k.tag}(step - 10); }", s!"{k.ty} v = {k.lit a};", "if (step == 0) { return v; }"] ++ k.write "v" b ++ ["return v;"])]
    body := [s!"{k.ty} x = make_{k.tag}(0);", s!"{k.ty} y = make_{k.tag}(11);", say (k.view "x"), say (k.view "y")]
    expect := lines [k.shown a, k.shown b] }

/-- ポインタの仮引数でも書き換えを確かめる型（関数ポインタは、値渡しだけを確かめる） -/
def pokable (k : Kind) : Bool := k.tag != "func"

/-- 呼び出し先の書き換えが、値渡しでは呼び出し元へ届かず、ポインタ渡しでは届くこと -/
def keepCase (group : String) (k : Kind) : ExecCase :=
  let a := k.picks.headD 0
  let b := changed k
  let v := Call.call .value a fun _ => b
  let p := Call.call .pointer a fun _ => b
  { name := s!"{group}_{k.tag}_keep"
    decls := kindDecls k ++ [fn s!"void spoil_{k.tag}({k.ty} v)" (k.write "v" b ++ [say s!"callee {k.view "v"}"])] ++
      (if pokable k then [fn s!"void poke_{k.tag}({k.ty}* p)" (k.write "(*p)" b)] else [])
    body := [s!"{k.ty} x = {run k a};", s!"spoil_{k.tag}(x);", say s!"value {k.view "x"}"] ++
      (if pokable k then [s!"poke_{k.tag}(&x);", say s!"pointer {k.view "x"}"] else [])
    expect := lines ([s!"callee {k.shown v.callee}", s!"value {k.shown v.caller}"] ++ if pokable k then [s!"pointer {k.shown p.caller}"] else []) }

def kindCasesOf (group : String) (k : Kind) : List ExecCase := [echoCase group k, localCase group k, keepCase group k]

/-! ## 構造体の受け渡し -/

/-- 仮引数の構造体のフィールドを1つ書き換えて返す関数を、続けて呼ぶ（`first(last(s))`） -/
def chainCase (k : Kind) : ExecCase :=
  let fs := k.parts
  let n := fs.length - 1
  let first := fs.headD int
  let last := fs.getLastD int
  let after := fs.zipIdx.map fun (f, j) => f.shown (if j == 0 then slot 2 0 else if j == n then slot 3 n else slot 0 j)
  { name := s!"struct_{k.tag}_chain"
    decls := kindDecls k ++ [
      fn s!"{k.ty} first_{k.tag}({k.ty} v)" (first.write "v.m0" (slot 2 0) ++ ["return v;"]),
      fn s!"{k.ty} last_{k.tag}({k.ty} v)" (last.write s!"v.m{n}" (slot 3 n) ++ ["return v;"]) ]
    body := [s!"{k.ty} s = {run k 0};", s!"{k.ty} t = first_{k.tag}(last_{k.tag}(s));", say (k.view "t"), say (k.view "s"),
      -- 戻り値を、渡した変数へ入れる
      s!"s = first_{k.tag}(last_{k.tag}(s));", say (k.view "s")]
    expect := lines ["/".intercalate after, k.shown 0, "/".intercalate after] }

end CmVerify.Items.Cm.Call01
