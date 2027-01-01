import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Spec.Drop

/-!
# 破棄の意味論の言語で書いたプログラムを、Cmのソースにする

`CmVerify/Spec/Drop.lean` の構文で書いた関数を、Cmのソースにして、検査を作る。
期待する行は、同じ関数を評価器で実行して求める。

デストラクタを持つ構造体は、次の形で宣言する。

```cm
struct Res { int id; }
impl Res {
    ~self() { println("D{self.id}"); }
    int first() { return self.id; }
}
```

`first` は、値の中の、宣言の順で最初の番号を返すメソッドである（enumの中にしか番号の無い型には、置かない）。
-/

namespace CmVerify.Gen.Drop

open CmVerify.Gen
open CmVerify.Spec.Drop

/-! ## 型 -/

/-- Cmのソースでの型の名前 -/
def type : Ty → String
  | .record name .. | .enum name _ | .plain name _ => name
  | .array n t => s!"{type t}[{n}]"

/-- 型の名前から作る、関数の名前に付ける語 -/
def tag (t : Ty) : String := String.join ((type t).toList.map fun c => if c.isAlphanum then c.toString else if c == '[' then "x" else "")

/-- フィールドと要素の書き方（`e` は、値の式） -/
def step (t : Ty) (e : String) (i : Nat) : Option (String × Ty) :=
  match t with
  | .record _ _ _ fields => (fields[i]?).map fun (f, t) => (s!"{e}.{f}", t)
  | .array n t => if i < n then some (s!"{e}[{i}]", t) else none
  | _ => none

/-- 場所の書き方と型 -/
def walk (t : Ty) (e : String) : Path → Option (String × Ty)
  | [] => some (e, t)
  | i :: rest => do
    let (e, t) ← step t e i
    walk t e rest

/-- 値の中の、最初の番号の場所（enumの中にしか無ければ `none`） -/
partial def firstPath (t : Ty) : Option Path :=
  match t with
  | .record _ _ true _ => some []
  | .record _ _ false fields => (List.range fields.length).findSome? fun i => do
    let (_, t) ← fields[i]?
    -- enumが先にあると、最初の番号の場所は、バリアントで変わる
    if (fields.take i).any fun (_, t) => holds t then none
    (← firstPath t) |> (i :: ·) |> some
  | .array n t => if n == 0 then none else (firstPath t).map (0 :: ·)
  | .enum .. | .plain .. => none
where
  /-- enumを含むかどうか -/
  holds : Ty → Bool
    | .enum .. => true
    | .record _ _ _ fields => fields.any fun (_, t) => holds t
    | .array _ t => holds t
    | .plain .. => false

/-- 値の中の、最初の番号の式 -/
def firstText (t : Ty) (e : String) : Option String := do
  let (e, _) ← walk t e (← firstPath t)
  return s!"{e}.id"

/-- デストラクタを持つ値を含むかどうか -/
partial def drops : Ty → Bool
  | .record _ mark _ fields => mark.isSome || fields.any fun (_, t) => drops t
  | .array _ t => drops t
  | .enum _ variants => variants.any fun (_, t) => (t.map drops).getD false
  | .plain .. => false

/-- 型の宣言（内側の型が先） -/
partial def typeDecls : Ty → List String
  | .plain .. => []
  | .array _ t => typeDecls t
  | .enum name variants =>
    dedup (variants.flatMap fun (_, t) => (t.map typeDecls).getD []) ++
      [s!"enum {name} \{ {", ".intercalate (variants.map fun (v, t) => match t with | some t => s!"{v}({type t})" | none => v)} }"]
  | t@(.record name mark numbered fields) =>
    let id := if numbered then ["int id;"] else []
    let methods := (match mark with
      | some m => ["    ~self() { println(\"" ++ m ++ (if numbered then "{self.id}" else "") ++ "\"); }"]
      | none => []) ++ (match firstText t "self" with
      | some e => ["    int first() { return " ++ e ++ "; }"]
      | none => [])
    dedup (fields.flatMap fun (_, t) => typeDecls t) ++
      [s!"struct {name} \{ {" ".intercalate (id ++ fields.map fun (f, t) => s!"{type t} {f};")} }"] ++
      (if methods.isEmpty then [] else ["\n".intercalate ([s!"impl {name} \{"] ++ methods ++ ["}"])])

/-! ## 式と文 -/

/-- 変数の型を調べる表 -/
abbrev Env := List (String × Ty)

/-- 番号の式に `k` を足した書き方 -/
def shift (e : String) (k : Int) : String :=
  match e.toInt? with
  | some n => toString (n + k)
  | none => if k == 0 then e else if k < 0 then s!"({e} - {-k})" else s!"({e} + {k})"

mutual

/-- 番号を `n` から順に付けたリテラルと、次の番号までの差 -/
partial def literal (pick : Nat) (e : String) (k : Int) : Ty → String × Int
  | .record name _ numbered fields =>
    let id := if numbered then [s!"id: {shift e k}"] else []
    let (parts, next) := fields.foldl (init := (([] : List String), if numbered then k + 1 else k)) fun (parts, k) (f, t) =>
      let (text, next) := literal pick e k t
      (parts ++ [s!"{f}: {text}"], next)
    (s!"{name}\{{", ".intercalate (id ++ parts)}}", next)
  | .array n t =>
    let (parts, next) := (List.range n).foldl (init := (([] : List String), k)) fun (parts, k) _ =>
      let (text, next) := literal pick e k t
      (parts ++ [text], next)
    (s!"[{", ".intercalate parts}]", next)
  | .enum name variants =>
    match variants[pick % variants.length]? with
    | some (v, some t) =>
      let (text, next) := literal pick e k t
      (s!"{name}::{v}({text})", next)
    | some (v, none) => (s!"{name}::{v}", k)
    | none => ("", k)
  | .plain _ text => (text, k)

end

/-- 場所の書き方と型 -/
def place (env : Env) (p : Place) : String × Ty :=
  match env.lookup p.var with
  | some t => (walk t p.var p.path).getD (s!"{p.var}.?", default)
  | none => (p.var, default)

mutual

/-- 番号の式 -/
partial def num (fns : List Fn) (env : Env) : Num → String
  | .lit n => toString n
  | .var x => x
  | .id p => (place env p).1 ++ ".id"
  | .first m => (make fns env m).1 ++ ".first()"
  | .field m path =>
    let (e, t) := make fns env m
    ((walk t e path).map (·.1)).getD "?" ++ ".id"
  | .plus a k => shift (num fns env a) k

/-- 値を作る式と、その型 -/
partial def make (fns : List Fn) (env : Env) : Make → String × Ty
  | .literal t pick n => ((literal pick (num fns env n) 0 t).1, t)
  | .call f args =>
    let t := match (fns.find? (·.name == f)).map (·.kind) with
      | some (.own t) => t
      | _ => default
    (s!"{f}({", ".intercalate (args.map (arg fns env))})", t)
  | .take p =>
    let (e, t) := place env p
    (s!"move {e}", t)
  | .copy p => place env p
  | .build t pick n parts =>
    let texts := parts.map fun m => (make fns env m).1
    let text := match t with
      | .record name _ numbered fields =>
        let (fs, _) := fields.foldl (init := (([] : List String), texts)) fun (fs, texts) (f, t) => match t, texts with
          | .plain _ text, _ => (fs ++ [s!"{f}: {text}"], texts)
          | _, text :: rest => (fs ++ [s!"{f}: {text}"], rest)
          | _, [] => (fs, [])
        s!"{name}\{{", ".intercalate ((if numbered then [s!"id: {n}"] else []) ++ fs)}}"
      | .array .. => s!"[{", ".intercalate texts}]"
      | .enum name variants =>
        let v := ((variants[pick % variants.length]?).map (·.1)).getD "?"
        if texts.isEmpty then s!"{name}::{v}" else s!"{name}::{v}({", ".intercalate texts})"
      | .plain _ text => text
    (text, t)

partial def arg (fns : List Fn) (env : Env) : Arg → String
  | .num n => num fns env n
  | .own m => (make fns env m).1

end

/-- 補間の穴 -/
def hole (e : String) : String := "{" ++ e ++ "}"

partial def cond (fns : List Fn) (env : Env) : Cond → String
  | .bool b => toString b
  | .less a k => s!"{num fns env a} < {k}"
  | .same a k => s!"{num fns env a} == {k}"
  | .not c => s!"!({cond fns env c})"
  | .and a b => s!"({cond fns env a}) && ({cond fns env b})"
  | .or a b => s!"({cond fns env a}) || ({cond fns env b})"

/-- 字下げを1段深くする -/
def indent (ls : List String) : List String := ls.map ("    " ++ ·)

mutual

/-- 文の並びの行（宣言した変数の型を、後の文へ渡す。`result` は、`Result` を返す関数の中かどうか） -/
partial def stmts (fns : List Fn) (result : Bool) (env : Env) : List Stmt → List String
  | [] => []
  | s :: rest =>
    let env' := match s with
      | .bind x t _ | .zero x t => (x, t) :: env
      | _ => env
    stmt fns result env s ++ stmts fns result env' rest

/-- 1つの文の行 -/
partial def stmt (fns : List Fn) (result : Bool) (env : Env) (s : Stmt) : List String :=
  let n := num fns env
  let m := fun e => (make fns env e).1
  let at' := fun p => (place env p).1
  let block := fun (body : List Stmt) => indent (stmts fns result env body)
  let args := fun (as : List Arg) => ", ".intercalate (as.map (arg fns env))
  match s with
  | .say text => [s!"println(\"{text}\");"]
  | .tell text e => [s!"println(\"{text}{hole (n e)}\");"]
  | .num x e => [s!"int {x} = {n e};"]
  | .setNum x e => [s!"{x} = {n e};"]
  | .addNum x e => [s!"{x} += {n e};"]
  | .bind x t e => [s!"{type t} {x} = {m e};"]
  | .zero x t => [s!"{type t} {x};"]
  | .set p e => [s!"{at' p} = {m e};"]
  | .setId p e => [s!"{at' p}.id = {n e};"]
  | .discard e => [s!"{m e};"]
  | .call f as => [s!"{f}({args as});"]
  | .look p t text =>
    let arms := match t with
      | .enum name variants => variants.map fun (v, payload) => match payload with
        | some t => s!"{name}::{v}(q) => \{ println(\"{text}{((firstText t "q").map hole).getD "-"}\"); }"
        | none => s!"{name}::{v} => \{ println(\"{text}-\"); }"
      | _ => []
    [s!"match ({at' p}) \{"] ++ indent arms ++ ["}"]
  | .branch c yes no =>
    [s!"if ({cond fns env c}) \{"] ++ block yes ++ (match no with
      | some no => ["} else {"] ++ block no
      | none => []) ++ ["}"]
  | .switchOn e arms other =>
    [s!"switch ({n e}) \{"] ++ indent (arms.flatMap fun (k, body) => [s!"case ({k}) \{"] ++ block body ++ ["}"]) ++ indent (["else {"] ++ block other ++ ["}"]) ++ ["}"]
  | .matchOn e arms other =>
    [s!"match ({n e}) \{"] ++ indent (arms.flatMap fun (k, body) => [s!"{k} => \{"] ++ block body ++ ["}"]) ++ indent (["_ => {"] ++ block other ++ ["}"]) ++ ["}"]
  | .whileLoop c body => [s!"while ({cond fns env c}) \{"] ++ block body ++ ["}"]
  | .forLoop init c next body =>
    let env' := match init with
      | .bind x t _ | .zero x t => (x, t) :: env
      | _ => env
    let head := fun (env : Env) (s : Stmt) => " ".intercalate (stmt fns result env s)
    [s!"for ({head env init} {cond fns env' c}; {trim (head env' next)}) \{"] ++ indent (stmts fns result env' body) ++ ["}"]
  | .forIn x xs body => [s!"for (int {x} in [{", ".intercalate (xs.map toString)}]) \{"] ++ block body ++ ["}"]
  | .block body => ["{"] ++ block body ++ ["}"]
  | .must body => ["must {"] ++ block body ++ ["}"]
  | .defer s => [s!"defer {" ".intercalate (stmt fns result env s)}"]
  | .brk => ["break;"]
  | .cont => ["continue;"]
  | .ret => ["return;"]
  | .retNum e => [if result then s!"return Result::Ok({n e});" else s!"return {n e};"]
  | .retOwn e => [s!"return {m e};"]
  | .fail e => [s!"return Result::Err({n e});"]
  | .attempt x f as => [s!"int {x} = {f}({args as})?;"]
where
  /-- 末尾のセミコロンを取る（`for` の更新に使う） -/
  trim (s : String) : String := if s.endsWith ";" then (s.dropEnd 1).toString else s

end

/-- 関数の定義 -/
def function (fns : List Fn) (fn : Fn) : String :=
  let ret := match fn.kind with
    | .unit => "void"
    | .num => "int"
    | .own t => type t
    | .result => "Result<int, int>"
  let params := fn.params.map fun (x, t) => s!"{(t.map type).getD "int"} {x}"
  let env : Env := fn.params.filterMap fun (x, t) => t.map (x, ·)
  "\n".intercalate ([s!"{ret} {fn.name}({", ".intercalate params}) \{"] ++ indent (stmts fns (fn.kind == .result) env fn.body) ++ ["}"])

/-! ## 使っている関数と型 -/

mutual

partial def callsNum : Num → List String
  | .lit _ | .var _ | .id _ => []
  | .first m | .field m _ => callsMake m
  | .plus a _ => callsNum a

partial def callsMake : Make → List String
  | .literal _ _ n => callsNum n
  | .call f args => f :: args.flatMap callsArg
  | .take _ | .copy _ => []
  | .build _ _ _ parts => parts.flatMap callsMake

partial def callsArg : Arg → List String
  | .num n => callsNum n
  | .own m => callsMake m

end

partial def callsCond : Cond → List String
  | .bool _ => []
  | .less a _ | .same a _ => callsNum a
  | .not c => callsCond c
  | .and a b | .or a b => callsCond a ++ callsCond b

/-- 文の中で呼び出す関数 -/
partial def callsStmt : Stmt → List String
  | .tell _ n | .num _ n | .setNum _ n | .addNum _ n | .setId _ n | .retNum n | .fail n => callsNum n
  | .bind _ _ m | .set _ m | .discard m | .retOwn m => callsMake m
  | .call f args | .attempt _ f args => f :: args.flatMap callsArg
  | .branch c yes no => callsCond c ++ (yes ++ no.getD []).flatMap callsStmt
  | .switchOn n arms other | .matchOn n arms other => callsNum n ++ (arms.flatMap (·.2) ++ other).flatMap callsStmt
  | .whileLoop c body => callsCond c ++ body.flatMap callsStmt
  | .forLoop init c next body => callsStmt init ++ callsCond c ++ callsStmt next ++ body.flatMap callsStmt
  | .forIn _ _ body | .block body | .must body => body.flatMap callsStmt
  | .defer s => callsStmt s
  | _ => []

mutual

partial def typesNum : Num → List Ty
  | .lit _ | .var _ | .id _ => []
  | .first m | .field m _ => typesMake m
  | .plus a _ => typesNum a

partial def typesMake : Make → List Ty
  | .literal t _ n => t :: typesNum n
  | .call _ args => args.flatMap typesArg
  | .take _ | .copy _ => []
  | .build t _ _ parts => t :: parts.flatMap typesMake

partial def typesArg : Arg → List Ty
  | .num n => typesNum n
  | .own m => typesMake m

end

partial def typesCond : Cond → List Ty
  | .bool _ => []
  | .less a _ | .same a _ => typesNum a
  | .not c => typesCond c
  | .and a b | .or a b => typesCond a ++ typesCond b

/-- 文の中に書く型 -/
partial def typesStmt : Stmt → List Ty
  | .tell _ n | .num _ n | .setNum _ n | .addNum _ n | .setId _ n | .retNum n | .fail n => typesNum n
  | .bind _ t m => t :: typesMake m
  | .zero _ t | .look _ t _ => [t]
  | .set _ m | .discard m | .retOwn m => typesMake m
  | .call _ args | .attempt _ _ args => args.flatMap typesArg
  | .branch c yes no => typesCond c ++ (yes ++ no.getD []).flatMap typesStmt
  | .switchOn n arms other | .matchOn n arms other => typesNum n ++ (arms.flatMap (·.2) ++ other).flatMap typesStmt
  | .whileLoop c body => typesCond c ++ body.flatMap typesStmt
  | .forLoop init c next body => typesStmt init ++ typesCond c ++ typesStmt next ++ body.flatMap typesStmt
  | .forIn _ _ body | .block body | .must body => body.flatMap typesStmt
  | .defer s => typesStmt s
  | _ => []

/-- 関数の仮引数、戻り値、本体に書く型 -/
def typesFn (fn : Fn) : List Ty :=
  fn.params.filterMap (·.2) ++ (match fn.kind with | .own t => [t] | _ => []) ++ fn.body.flatMap typesStmt

/-- `roots` から呼び出される関数（呼び出される側が先） -/
partial def reach (fns : List Fn) (roots : List String) : List Fn :=
  let visit := fun (visit : List String → List Fn → List String → List Fn) (stack : List String) (done : List Fn) (names : List String) =>
    names.foldl (init := done) fun done name =>
      if done.any (·.name == name) || stack.contains name then done
      else match fns.find? (·.name == name) with
        | none => done
        | some fn =>
          let done := visit (name :: stack) done (dedup (fn.body.flatMap callsStmt))
          if done.any (·.name == name) then done else done ++ [fn]
  let rec go (stack : List String) (done : List Fn) (names : List String) : List Fn := visit go stack done names
  go [] [] roots

/-- `Result<int, int>` の値を文字列にする関数 -/
def showResult : String :=
  "string show_result(Result<int, int> r) {\n    match (r) {\n        Result::Ok(v) => { return \"ok {v}\"; }\n        Result::Err(e) => { return \"err {e}\"; }\n    }\n    return \"?\";\n}"

/-- 関数 `f` を、番号の実引数の組ごとに1回ずつ呼び出す検査（`fns` は、`f` と、呼び出される関数の並び。評価できなければ、期待する行を空にする） -/
def case (name f : String) (calls : List (List Int)) (fns : List Fn) : ExecCase :=
  let used := reach fns [f]
  let one (args : List Int) : Option (List String × List Line) := do
    let (out, exit) ← run fns f args
    let call := s!"{f}({", ".intercalate (args.map toString)})"
    let lines := out.map fun l => Line.exact l s!"{call} の、本体と破棄の行"
    let result := (fns.find? (·.name == f)).any (·.kind == .result)
    match exit with
    | .ret none => some ([s!"{call};"], lines)
    | .ret (some (.num n)) =>
      if result then some ([s!"println(show_result({call}));"], lines ++ [.exact s!"ok {n}" s!"{call} の戻り値"])
      else some (["println(\"r=" ++ hole call ++ "\");"], lines ++ [.exact s!"r={n}" s!"{call} の戻り値"])
    | .fail n => some ([s!"println(show_result({call}));"], lines ++ [.exact s!"err {n}" s!"{call} の戻り値"])
    | _ => none
  match calls.mapM one with
  | some parts =>
    { name
      decls := dedup ((used.flatMap typesFn).flatMap typeDecls) ++ used.map (function fns) ++ (if used.any (·.kind == .result) then [showResult] else [])
      body := parts.flatMap (·.1) ++ ["println(\"end\");"]
      expect := parts.flatMap (·.2) ++ [.exact "end" "検査の終わり"] }
  | none => { name, expect := [] }

/--
検査の宣言と本体の文字列を、規則の順に書き換えて、宣言を足す。
意味論の言語で書けない式（関数ポインタを通した呼び出しなど）を、同じ動作の式（`make_Res(1)` など）で書いて期待する行を求めてから、置き換えるために使う。
置き換える文字列が検査の中に無ければ、期待する行を空にする。
-/
def rewrite (c : ExecCase) (rules : List (String × String)) (decls : List String := []) : ExecCase :=
  let all := fun (s : String) => rules.foldl (init := s) fun s (a, b) => s.replace a b
  if rules.all fun (a, _) => (c.decls ++ c.body).any fun s => (s.splitOn a).length > 1 then
    { c with decls := c.decls.map all ++ decls, body := c.body.map all }
  else { c with expect := [] }

end CmVerify.Gen.Drop
