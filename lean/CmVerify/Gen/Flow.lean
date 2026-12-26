import CmVerify.Item
import CmVerify.Spec.Flow
import CmVerify.Str

/-!
# 制御の流れの小さい言語を、Cmのソースと検査にする

`CmVerify/Spec/Flow.lean` の言語で書いたプログラムを、Cmのソースに書き、評価器で求めた結果を期待値にした検査を作る。

- 部分式には全て括弧を付ける（演算子の優先順位は、別の検証項目が確かめる）
- 関数を、実引数の組ごとに1回ずつ呼び出し、戻り値を `= 値` の行に出す
- 最後に、グローバル変数の値を出す
- グローバル変数は `0` で宣言し、検査の先頭で最初の値を代入する（同じ名前の変数を使う検査を、1つのプログラムにまとめられるようにする）
- 配列とスライスの変数を反復する `for-in` は、変数の宣言と `for` の2つの文になるので、同じブロックに、同じ名前の変数のものを2つ置かない
-/

namespace CmVerify.Gen.Flow

open CmVerify.Spec.Flow

/-! ## ソース -/

/-- 演算子の表記 -/
def opText : Op → String
  | .add => "+"
  | .sub => "-"
  | .mul => "*"
  | .mod => "%"
  | .eq => "=="
  | .ne => "!="
  | .lt => "<"
  | .le => "<="
  | .gt => ">"
  | .ge => ">="

/-- 値のパターンのソース -/
def patText : Pat → String
  | .one n => toString n
  | .range lo hi => s!"{lo}...{hi}"

/-- `|` で並べたパターンのソース -/
def patsText (ps : List Pat) : String := " | ".intercalate (ps.map patText)

/-- アームのパターンのソース -/
def headText : Head → String
  | .any => "_"
  | .bind x => x
  | .pats ps => patsText ps

mutual

/-- 式のソース（変数、リテラル、呼び出しの他は、外側の括弧を付ける） -/
def exprText : Expr → String
  | .lit n => if n < 0 then s!"({n})" else toString n
  | .bool b => if b then "true" else "false"
  | .var x => x
  | .bin o a b => s!"({exprText a} {opText o} {exprText b})"
  | .not a => s!"(!{exprText a})"
  | .and a b => s!"({exprText a} && {exprText b})"
  | .or a b => s!"({exprText a} || {exprText b})"
  | .cond c a b => s!"({exprText c} ? {exprText a} : {exprText b})"
  | .call f args => s!"{f}({", ".intercalate (exprTexts args)})"
  | .attempt f args => s!"({f}({", ".intercalate (exprTexts args)})?)"
  | .select e arms => s!"(match ({exprText e}) \{ {" ".intercalate (armTexts arms)} })"

/-- 式の並びのソース -/
def exprTexts : List Expr → List String
  | [] => []
  | e :: es => exprText e :: exprTexts es

/-- 式形式の `match` のアームのソース -/
def armTexts : List (Head × Option Expr × Expr) → List String
  | [] => []
  | (head, guarded, e) :: rest =>
    let cond := match guarded with
      | some g => s!" if {exprText g}"
      | none => ""
    s!"{headText head}{cond} => {exprText e}," :: armTexts rest

end

/-- 外側に括弧の要らない場所（条件、右辺、文字列の補間）に書く式のソース -/
def topText (e : Expr) : String :=
  match e with
  | .lit _ | .bool _ | .var _ | .call _ _ => exprText e
  | _ => String.ofList ((exprText e).toList.drop 1).dropLast

/-- `for-in` の前に書く宣言と、`in` の右に書く式（`x` は、ループの変数の名前） -/
def itemsText (x : String) : Items → List String × String
  | .these form xs =>
    let listed := s!"[{", ".intercalate (xs.map toString)}]"
    match form with
    | .array => ([s!"int[{xs.length}] {x}_items = {listed};"], s!"{x}_items")
    | .slice => ([s!"int[] {x}_items = {listed};"], s!"{x}_items")
    | _ => ([], listed)
  | .upto form e =>
    match form with
    | .slice | .array => ([s!"int[] {x}_items = upto({topText e});"], s!"{x}_items")
    | .range => ([], s!"range(0, {topText e})")
    | .iterator => ([], s!"Upto \{ max: {topText e} }")
    | _ => ([], s!"upto({topText e})")

/-- 1段の字下げ -/
def indent (ls : List String) : List String := ls.map ("    " ++ ·)

mutual

/-- 文のソースの行（`k` は、囲む関数の戻り値の型） -/
def stmtText (k : Kind) : Stmt → List String
  | .mark text => [s!"println(\"{text}\");"]
  | .print text e => [s!"println(\"{text} \{{topText e}}\");"]
  | .decl x e => [s!"int {x} = {topText e};"]
  | .set x e => [s!"{x} = {topText e};"]
  | .update x o e => [s!"{x} {opText o}= {topText e};"]
  | .step x up => [x ++ (if up then "++;" else "--;")]
  | .eval e => [exprText e ++ ";"]
  | .branch arms other => armsText k "if" arms ++ otherText k other
  | .whileLoop c body => [s!"while ({topText c}) \{"] ++ indent (blockText k body) ++ ["}"]
  | .forLoop init c next body =>
    let first := match init with
      | some (x, e) => s!"int {x} = {topText e}"
      | none => ""
    let cond := match c with
      | some c => " " ++ topText c
      | none => ""
    let step := match next with
      | some s => " " ++ String.ofList ("".intercalate (stmtText k s)).toList.dropLast
      | none => ""
    [s!"for ({first};{cond};{step}) \{"] ++ indent (blockText k body) ++ ["}"]
  | .forIn x items body =>
    let (before, source) := itemsText x items
    before ++ [s!"for (int {x} in {source}) \{"] ++ indent (blockText k body) ++ ["}"]
  | .switchOn e arms other =>
    [s!"switch ({topText e}) \{"] ++ indent (casesText k arms ++ (match other with
      | some body => ["else {"] ++ indent (blockText k body) ++ ["}"]
      | none => [])) ++ ["}"]
  | .matchOn e arms => [s!"match ({topText e}) \{"] ++ indent (matchText k arms) ++ ["}"]
  | .brk => ["break;"]
  | .cont => ["continue;"]
  | .ret (some e) =>
    match k with
    | .option => [s!"return Option::Some({topText e});"]
    | .result => [s!"return Result::Ok({topText e});"]
    | _ => [s!"return {topText e};"]
  | .ret none => ["return;"]
  | .fail e =>
    match k with
    | .option => ["return Option::None;"]
    | _ => [s!"return Result::Err({topText e});"]
  -- 宣言と `for` の2つの文になるものは、波括弧で囲む
  | .defer (.forIn x items body) => ["defer {"] ++ indent (stmtText k (.forIn x items body)) ++ ["}"]
  | .defer s =>
    match stmtText k s with
    | l :: ls => ("defer " ++ l) :: ls
    | [] => []
  | .block body => ["{"] ++ indent (blockText k body) ++ ["}"]
  | .must body => ["must {"] ++ indent (blockText k body) ++ ["}"]

/-- 文の並びのソースの行 -/
def blockText (k : Kind) : List Stmt → List String
  | [] => []
  | s :: ss => stmtText k s ++ blockText k ss

/-- `if` と `else if` の枝の行（`word` は、次の枝の先頭に書く語） -/
def armsText (k : Kind) (word : String) : List (Expr × List Stmt) → List String
  | [] => []
  | (c, body) :: rest => [s!"{word} ({topText c}) \{"] ++ indent (blockText k body) ++ ["}"] ++ armsText k "else if" rest

/-- `else` の枝の行 -/
def otherText (k : Kind) : Option (List Stmt) → List String
  | none => []
  | some body => ["else {"] ++ indent (blockText k body) ++ ["}"]

/-- `case` の行 -/
def casesText (k : Kind) : List (List Pat × List Stmt) → List String
  | [] => []
  | (ps, body) :: rest => [s!"case({patsText ps}) \{"] ++ indent (blockText k body) ++ ["}"] ++ casesText k rest

/-- `match` のアームの行 -/
def matchText (k : Kind) : List (Head × Option Expr × List Stmt) → List String
  | [] => []
  | (head, guarded, body) :: rest =>
    let cond := match guarded with
      | some g => s!" if {topText g}"
      | none => ""
    [s!"{headText head}{cond} => \{"] ++ indent (blockText k body) ++ ["}"] ++ matchText k rest

end

/-- 戻り値の型のソース -/
def kindText : Kind → String
  | .int => "int"
  | .void => "void"
  | .option => "Option<int>"
  | .result => "Result<int, int>"

/-- 関数の定義のソース -/
def fnText (f : Fn) : String :=
  let head := s!"{kindText f.kind} {f.name}({", ".intercalate (f.params.map (s!"int {·}"))}) \{"
  "\n".intercalate ([head] ++ indent (blockText f.kind f.body) ++ ["}"])

/-! ## 手で書くプログラムのための短い書き方 -/

instance : Coe String Expr := ⟨.var⟩
instance (n : Nat) : OfNat Expr n := ⟨.lit n⟩
instance : Neg Expr := ⟨fun e => match e with
  | .lit n => .lit (-n)
  | _ => .bin .sub (.lit 0) e⟩
instance : Add Expr := ⟨.bin .add⟩
instance : Sub Expr := ⟨.bin .sub⟩
instance : Mul Expr := ⟨.bin .mul⟩
instance : Mod Expr := ⟨.bin .mod⟩

def eq (a b : Expr) : Expr := .bin .eq a b
def ne (a b : Expr) : Expr := .bin .ne a b
def lt (a b : Expr) : Expr := .bin .lt a b
def le (a b : Expr) : Expr := .bin .le a b
def gt (a b : Expr) : Expr := .bin .gt a b
def ge (a b : Expr) : Expr := .bin .ge a b

/-- `else` の無い、枝が1つの `if` -/
def when (c : Expr) (body : List Stmt) : Stmt := .branch [(c, body)] none

/-- 枝が1つの `if` と `else` -/
def ifElse (c : Expr) (yes no : List Stmt) : Stmt := .branch [(c, yes)] (some no)

/-- `return e;` -/
def back (e : Expr) : Stmt := .ret (some e)

/-- `for (int x = 0; x < limit; x++) { … }` -/
def countUp (x : String) (limit : Expr) (body : List Stmt) : Stmt :=
  .forLoop (some (x, 0)) (some (lt x limit)) (some (.step x true)) body

/-! ## 検査 -/

/-- 渡された番号を出力してから、値をそのまま返す関数（評価されたことと、その順序を見るために使う） -/
def say : Fn := { name := "say", params := ["k", "v"], body := [.print "say" (.var "k"), .ret (some (.var "v"))] }

/-- `say` の呼び出し -/
def saying (k : Int) (e : Expr) : Expr := .call "say" [.lit k, e]

/-- `for-in` の反復の対象にする、`0` から `n - 1` までのスライスを作る関数 -/
def uptoText : String := "int[] upto(int n) {
    int[] xs = [];
    for (int i = 0; i < n; i++) {
        xs.push(i);
    }
    return xs;
}"

/-- `for-in` の反復の対象にする、`0` から `max - 1` までを返す構造体（`control-flow.md` の「独自イテレータ」の形） -/
def iteratorText : String := "struct Upto { int max; }
struct UptoIter { int cur; int max; }
impl Upto {
    UptoIter iter() { return UptoIter { cur: 0, max: self.max }; }
}
impl UptoIter {
    bool has_next() { return self.cur < self.max; }
    int next() { self.cur = self.cur + 1; return self.cur - 1; }
}"

/-- `Option` の値の表記 -/
def optionText : String := "string show_option(Option<int> o) {
    match (o) {
        Option::Some(v) => { return \"some {v}\"; }
        Option::None => { return \"none\"; }
    }
}"

/-- `Result` の値の表記 -/
def resultText : String := "string show_result(Result<int, int> r) {
    match (r) {
        Result::Ok(v) => { return \"ok {v}\"; }
        Result::Err(e) => { return \"err {e}\"; }
    }
}"

/-- 関数の呼び出し方 -/
inductive Calls where
  /-- リテラルを書いた呼び出しを、入力の数だけ並べる -/
  | listed
  /-- 実引数を配列に入れ、ループの中の1か所から呼び出す -/
  | looped
  /-- 続いた整数を、ループの変数で渡す（仮引数が1つで、入力が1ずつ増えるときに使う） -/
  | counted
  deriving Repr, BEq, Inhabited

/-- 1つの検査にするプログラム -/
structure Prog where
  /-- 検査の名前 -/
  name : String
  globals : List (String × Int) := []
  fns : List Fn
  /-- 呼び出す関数 -/
  entry : String
  /-- 実引数の組（組ごとに1回ずつ呼び出す） -/
  inputs : List (List Int)
  calls : Calls := .listed
  deriving Repr, Inhabited

/-- 呼び出す関数の戻り値の型 -/
def Prog.kind (p : Prog) : Kind := ((p.fns.find? (·.name == p.entry)).map (·.kind)).getD .int

/-- 呼び出しごとの、期待する行（評価できない呼び出しがあれば `none`） -/
def Prog.outcomes (p : Prog) : Option (List (List String) × List (String × Int)) :=
  p.inputs.foldlM (init := ([], p.globals)) fun (acc, gs) args => do
    let r ← run p.fns gs p.entry args
    let tail := match p.kind, r.outcome with
      | .option, .value v => [s!"= some {v}"]
      | .option, _ => ["= none"]
      | .result, .value v => [s!"= ok {v}"]
      | .result, .fail v => [s!"= err {v}"]
      | _, .value v => [s!"= {v}"]
      | _, _ => []
    pure (acc ++ [r.lines ++ tail], r.globals)

/-- 検査の本体の文 -/
def Prog.body (p : Prog) : List String :=
  let call := fun (args : List String) =>
    let c := s!"{p.entry}({", ".intercalate args})"
    match p.kind with
    | .void => c ++ ";"
    | .int => s!"println(\"= \{{c}}\");"
    | .option => s!"println(\"= \{show_option({c})}\");"
    | .result => s!"println(\"= \{show_result({c})}\");"
  let n := (p.inputs.headD []).length
  let calls :=
    match p.calls with
    | .listed => p.inputs.map fun args => call (args.map fun v => exprText (.lit v))
    | .looped =>
      let columns := (List.range n).map fun j =>
        s!"int[{p.inputs.length}] in{j} = [{", ".intercalate (p.inputs.map fun args => toString (args.getD j 0))}];"
      columns ++ [s!"for (int at = 0; at < {p.inputs.length}; at++) \{", "    " ++ call ((List.range n).map (s!"in{·}[at]")), "}"]
    | .counted =>
      let first := (p.inputs.headD []).headD 0
      [s!"for (int at = {exprText (.lit first)}; at < {exprText (.lit (first + p.inputs.length))}; at++) \{", "    " ++ call ["at"], "}"]
  p.globals.map (fun (g, v) => s!"{g} = {v};") ++ calls ++ p.globals.map fun (g, _) => s!"println(\"{g} \{{g}}\");"

/-- 続いた整数の、1つずつの入力 -/
def span (first : Int) (n : Nat) : List (List Int) := (List.range n).map fun (k : Nat) => [first + (k : Int)]

/-- 呼び出し方に合う入力かどうか -/
def Prog.fits (p : Prog) : Bool :=
  match p.calls with
  | .listed => true
  | .looped => p.inputs.all fun args => !args.isEmpty && args.length == (p.inputs.headD []).length
  | .counted => p.inputs == span ((p.inputs.headD []).headD 0) p.inputs.length

/-- プログラムを検査にする（評価できない呼び出しがあれば `none`） -/
def Prog.toCase (p : Prog) : Option ExecCase := do
  guard p.fits
  let (outs, gs) ← p.outcomes
  let lines := (p.inputs.zip outs).flatMap fun (args, ls) =>
    ls.map fun l => Line.exact l s!"{p.entry}({", ".intercalate (args.map toString)})"
  let rest := gs.map fun (g, v) => Line.exact s!"{g} {v}" g
  let fns := p.fns.map fnText
  let uses := fun (word : String) => (fns ++ p.body).any (Str.hasSub · word)
  let helpers := [("upto(", uptoText), ("Upto {", iteratorText), ("show_option(", optionText), ("show_result(", resultText)]
  pure {
    name := p.name
    imports := if uses "in range(" then ["std::iter::*"] else []
    decls := (helpers.filter (uses ·.1)).map (·.2) ++ p.globals.map (fun (g, _) => s!"int {g} = 0;") ++ fns
    body := p.body
    expect := lines ++ rest }

end CmVerify.Gen.Flow
