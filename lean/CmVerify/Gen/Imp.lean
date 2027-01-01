import CmVerify.Item
import CmVerify.Spec.Imp

/-!
# 小さい命令型の言語のプログラムを、Cmのソースと検査にする

`CmVerify/Spec/Imp.lean` の言語で書いたプログラムを、Cmのソースに書き、評価器で求めた出力を期待値にした検査を作る。

- 部分式には全て括弧を付ける（演算子の優先順位は、別の検証項目が確かめる）
- 整数のリテラルには、`int` を除いて `as` で型を付ける（二項演算の左右の型を、いつも同じにする）
- `<` の左の変数にも括弧を付ける（`a < b > (c)` の形が、ジェネリック関数の呼び出しと読まれるため）
-/

namespace CmVerify.Gen.Imp

open CmVerify.Spec
open CmVerify.Spec.Imp

/-- 型の表記（`int[2][3]` は、`int[2]` が3個並んだ配列である） -/
def tyText : Ty → String
  | .num t => t.name
  | .real t => t.name
  | .bool => "bool"
  | .str => "string"
  | .arr n e => s!"{tyText e}[{n}]"
  | .obj s | .tagged s | .param s | .iface s => s
  | .slice e => s!"{tyText e}[]"
  | .ptr e => s!"{tyText e}*"

def litText (t : IntTy) (v : Int) : String :=
  let digits := if v < 0 then s!"({v})" else toString v
  if t == .int then digits else s!"({digits} as {t.name})"

def isGet : Expr → Bool
  | .get _ => true
  | _ => false

/-- `num / 4` の小数（`float` には `as` で型を付ける） -/
def realText (t : Float.FloatTy) (num : Int) : String :=
  let n := num.natAbs
  let digits := s!"{n / 4}." ++ (["0", "25", "5", "75"].getD (n % 4) "0")
  let digits := if num < 0 then s!"(-{digits})" else digits
  if t == .double then digits else s!"({digits} as {t.name})"

/-- 型引数を除いた名前 -/
def baseName (s : String) : String := (s.splitOn "<").headD s

/-- バリアント（ジェネリックenumの型引数は書かない） -/
def variantText (enum variant x : String) : String := if x.isEmpty then s!"{baseName enum}::{variant}" else s!"{baseName enum}::{variant}({x})"

mutual
  def exprText (ss : Structs) : Expr → String
    | .lit t v => litText t v
    | .tf b => if b then "true" else "false"
    | .get p => placeText ss p
    | .bin o _ a b => s!"({exprText ss a} {o.symbol} {exprText ss b})"
    | .cmp o _ a b => s!"({leftText ss a} {o.symbol} {exprText ss b})"
    | .un o _ a => s!"({o.symbol}({exprText ss a}))"
    | .and a b => s!"({exprText ss a} && {exprText ss b})"
    | .or a b => s!"({exprText ss a} || {exprText ss b})"
    | .not a => s!"(!({exprText ss a}))"
    | .cast _ dst a => s!"(({exprText ss a}) as {dst.name})"
    | .ofBool dst a => s!"(({exprText ss a}) as {dst.name})"
    | .flit t n => realText t n
    | .fbin o _ a b => s!"({exprText ss a} {o.symbol} {exprText ss b})"
    | .fcmp o _ a b => s!"({leftText ss a} {o.symbol} {exprText ss b})"
    | .itof _ dst a => s!"(({exprText ss a}) as {dst.name})"
    | .ftoi _ dst a => s!"(({exprText ss a}) as {dst.name})"
    | .ftof _ dst a => s!"(({exprText ss a}) as {dst.name})"
    | .cond c a b => s!"({exprText ss c} ? ({exprText ss a}) : ({exprText ss b}))"
    | .str s => s!"\"{s}\""
    | .cat a b => s!"({exprText ss a} + {exprText ss b})"
    | .scmp o a b => s!"({leftText ss a} {o.symbol} {exprText ss b})"
    | .embed before p after => "\"" ++ before ++ "{" ++ placeText ss p ++ "}" ++ after ++ "\""
    | .len p => s!"({placeText ss p}.len() as int)"
    | .addr p => s!"&{placeText ss p}"
    | .agg (.obj s) xs =>
      let names := ((ss.lookup s).getD []).map (·.1)
      s!"{s}\{" ++ ", ".intercalate ((names.zip (exprTexts ss xs)).map fun (f, x) => s!"{f}: {x}") ++ "}"
    | .agg _ xs => "[" ++ ", ".intercalate (exprTexts ss xs) ++ "]"
    | .mk e v xs => variantText e v (", ".intercalate (exprTexts ss xs))
    | .same a b => s!"({exprText ss a} == {exprText ss b})"
    | .isSome p => s!"{placeText ss p}.is_some()"
    | .orElse p e => s!"{placeText ss p}.unwrap_or({exprText ss e})"
    | .pick p e arms bodies => s!"match ({placeText ss p}) \{ " ++ " ".intercalate ((arms.zip (exprTexts ss bodies)).map fun ((v, x), b) => s!"{variantText e v x} => {b},") ++ " }"
    | .call f _ _ args | .clos f _ _ args => s!"{f}(" ++ ", ".intercalate (exprTexts ss args) ++ ")"
    | .meth on f _ _ args => s!"{placeText ss on}.{f}(" ++ ", ".intercalate (exprTexts ss args) ++ ")"
    | .wrap _ _ e => exprText ss e
    | .dyn on f _ _ _ args => s!"{placeText ss on}.{f}(" ++ ", ".intercalate (exprTexts ss args) ++ ")"
  def leftText (ss : Structs) (e : Expr) : String := if isGet e then s!"({exprText ss e})" else exprText ss e
  def exprTexts (ss : Structs) : List Expr → List String
    | [] => []
    | e :: es => exprText ss e :: exprTexts ss es
  def placeText (ss : Structs) : Place → String
    | .var x => x
    | .idx p i => s!"{placeText ss p}[{exprText ss i}]"
    | .fld (.deref (.var x)) f => s!"{x}->{f}"
    | .fld p f => s!"{placeText ss p}.{f}"
    | .deref p => s!"(*{placeText ss p})"
end

/-- 代入の左辺（`*p = …` の形では、括弧を付けない） -/
def targetText (ss : Structs) : Place → String
  | .deref (.var x) => s!"*{x}"
  | p => placeText ss p

def dstText (ss : Structs) : Dst → String
  | .drop => ""
  | .set p => s!"{targetText ss p} = "
  | .decl x t => s!"{tyText t} {x} = "

def paramsText (ps : List (String × Ty)) : String := ", ".intercalate (ps.map fun (x, t) => s!"{tyText t} {x}")

def inner (ls : List String) : List String := ls.map ("    " ++ ·)

mutual
  partial def stmtLines (ss : Structs) : Stmt → List String
    | .decl x t none => [s!"{tyText t} {x};"]
    | .decl x t (some e) => [s!"{tyText t} {x} = {exprText ss e};"]
    | .set p e => [s!"{targetText ss p} = {exprText ss e};"]
    | .upd p o _ e => [s!"{targetText ss p} {o.symbol}= {exprText ss e};"]
    | .updf p o _ e => [s!"{targetText ss p} {o.symbol}= {exprText ss e};"]
    | .step p _ up => [s!"{placeText ss p}{if up then "++" else "--"};"]
    | .append p e => [s!"{targetText ss p} += {exprText ss e};"]
    | .static x t e => [s!"static {tyText t} {x} = {exprText ss e};"]
    | .ite c a [] => [s!"if ({exprText ss c}) \{"] ++ bodyLines ss a ++ ["}"]
    | .ite c a [.ite c' a' b'] =>
      let rest := stmtLines ss (.ite c' a' b')
      [s!"if ({exprText ss c}) \{"] ++ bodyLines ss a ++ ["} else " ++ rest.headD ""] ++ rest.drop 1
    | .ite c a b => [s!"if ({exprText ss c}) \{"] ++ bodyLines ss a ++ ["} else {"] ++ bodyLines ss b ++ ["}"]
    | .loop x t start o bound also by_ body =>
      let move := if by_ == 1 then s!"{x}++" else if by_ == -1 then s!"{x}--" else if by_ < 0 then s!"{x} -= {litText t (-by_)}" else s!"{x} += {litText t by_}"
      let go := s!"{x} {o.symbol} {exprText ss bound}"
      let go := match also with | some e => s!"({x}) {o.symbol} {exprText ss bound} && {exprText ss e}" | none => go
      [s!"for ({t.name} {x} = {exprText ss start}; {go}; {move}) \{"] ++ bodyLines ss body ++ ["}"]
    | .forIn x t p body => [s!"for ({tyText t} {x} in {placeText ss p}) \{"] ++ bodyLines ss body ++ ["}"]
    | .wh c body => [s!"while ({exprText ss c}) \{"] ++ bodyLines ss body ++ ["}"]
    | .switch _ e cases other =>
      [s!"switch ({exprText ss e}) \{"] ++ cases.flatMap (fun (vs, body) => inner ([s!"case ({" | ".intercalate (vs.map toString)}) \{"] ++ bodyLines ss body ++ ["}"])) ++ inner (["else {"] ++ bodyLines ss other ++ ["}"]) ++ ["}"]
    | .arms e en cases other =>
      let arm (head : String) (b : List Stmt) := inner ([s!"{head} => \{"] ++ bodyLines ss b ++ ["},"])
      [s!"match ({exprText ss e}) \{"] ++ cases.flatMap (fun (v, x, b) => arm (variantText en v (x.getD "")) b) ++ (match other with | some b => arm "_" b | none => []) ++ ["}"]
    | .defer st => match stmtLines ss st with
      | [l] => [s!"defer {l}"]
      | ls => ["defer {"] ++ inner ls ++ ["}"]
    | .lambda f ps body => [s!"auto {f} = ({paramsText ps}) => \{ return {exprText ss body}; };"]
    | .block b => ["{"] ++ bodyLines ss b ++ ["}"]
    | .brk => ["break;"]
    | .cont => ["continue;"]
    | .ret none => ["return;"]
    | .ret (some e) => [s!"return {exprText ss e};"]
    | .call dst f args => [s!"{dstText ss dst}{f}(" ++ ", ".intercalate (exprTexts ss args) ++ ");"]
    | .try_ x t f args => [s!"{tyText t} {x} = {f}(" ++ ", ".intercalate (exprTexts ss args) ++ ")?;"]
    | .invoke dst on _ f args => [s!"{dstText ss dst}{placeText ss on}.{f}(" ++ ", ".intercalate (exprTexts ss args) ++ ");"]
    | .push p e => [s!"{placeText ss p}.push({exprText ss e});"]
    | .pop p => [s!"{placeText ss p}.pop();"]
    | .print es => ["println(\"" ++ " ".intercalate (es.map fun e => "{" ++ exprText ss e ++ "}") ++ "\");"]
  partial def bodyLines (ss : Structs) (b : List Stmt) : List String := inner (b.flatMap (stmtLines ss))
end

/-- 関数かメソッドの宣言（メソッドは `impl` の中に書く） -/
def fnText (ss : Structs) (f : Fn) : String :=
  let tps := if f.tparams.isEmpty then "" else "<" ++ ", ".intercalate f.tparams ++ "> "
  let ls := [s!"{tps}{(f.ret.map tyText).getD "void"} {f.name}({paramsText f.params}) \{"] ++ bodyLines ss f.body ++ ["}"]
  match f.self with
  | some s => "\n".intercalate ([s!"impl {s} \{"] ++ inner ls ++ ["}"])
  | none => "\n".intercalate ls

def structText (s : String × List (String × Ty)) : String := s!"struct {s.1} \{ " ++ " ".intercalate (s.2.map fun (f, t) => s!"{tyText t} {f};") ++ " }"
def enumText (e : String × List (String × Option Ty)) : String := s!"enum {e.1} \{ " ++ ", ".intercalate (e.2.map fun (v, t) => v ++ ((t.map fun u => s!"({tyText u})").getD "")) ++ " }"

def ifaceText (i : String × List (String × List (String × Ty) × Ty)) : String :=
  s!"interface {i.1} \{ " ++ " ".intercalate (i.2.map fun (f, ps, t) => s!"{tyText t} {f}({paramsText ps});") ++ " }"

/-- インターフェースの実装（同じ構造体の同じインターフェースのメソッドを、1つの `impl` にまとめる） -/
def implTexts (ss : Structs) (fns : List Fn) : List String :=
  let pairs := (fns.filterMap fun f => match f.self, f.iface with | some s, some i => some (s, i) | _, _ => none).eraseDups
  pairs.map fun (s, i) =>
    let ms := fns.filter fun f => f.self == some s && f.iface == some i
    "\n".intercalate ([s!"impl {s} for {i} \{"] ++ ms.flatMap (fun f => inner ((fnText ss { f with self := none }).splitOn "\n")) ++ ["}"])

/-- グローバル変数の宣言（整数のリテラルには `as` を付けない） -/
def globalText (ss : Structs) (g : String × Ty × Expr) : String :=
  let plain : Expr → String := fun e => match e with | .lit _ v => toString v | e => exprText ss e
  let value := match g.2.2 with | .agg (.arr _ _) xs => "[" ++ ", ".intercalate (xs.map plain) ++ "]" | e => plain e
  s!"{tyText g.2.1} {g.1} = {value};"

/-- 宣言を書き出す型（型引数の付いた型は、ジェネリックの宣言の方を書く） -/
def own (d : String × α) : Bool := baseName d.1 == d.1

/-- プログラムを検査にする（評価できないプログラムは `none`） -/
def toCase (name what : String) (p : Prog) : Option ExecCase := (run p).map fun out =>
  { name
    decls := (p.structs.filter own).map (fun s => (if p.eqs.contains s.1 then "#[derive(Eq)]\n" else "") ++ structText s) ++ p.raws ++ (p.enums.filter own).map enumText ++ p.ifaces.map ifaceText ++
      p.globals.map (globalText p.structs) ++ implTexts p.structs p.fns ++ (p.fns.filter fun f => f.iface.isNone && !f.hidden).map (fnText p.structs)
    body := p.main.flatMap (stmtLines p.structs)
    expect := out.map fun l => .exact l what }

end CmVerify.Gen.Imp
