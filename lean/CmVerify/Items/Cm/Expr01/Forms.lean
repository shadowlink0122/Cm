import CmVerify.Gen.Constant
import CmVerify.Spec.Precedence

/-!
# CM-EXPR-01 の、式の形と、式から検査を作る関数

式は、字句の並びで書く（`Spec/Precedence.lean` の `Tok`）。
同じ字句の並びから、ソースの文字列と、文書の優先順位で読んだ木の両方を作り、木の値を期待値にする。

- 変数は、`a`、`b`、…の順に、関数の仮引数にする（後置の式は、関数の先頭で宣言した変数を使って書く）
- 実引数は、別の結び付きで読むと違う値になる組を、先に選ぶ
- 文書の結び付きでは型が合わず、別の結び付きなら型が合う式は、コンパイルエラーになることを確かめる
-/

namespace CmVerify.Items.Cm.Expr01

open CmVerify.Gen
open CmVerify.Gen.Constant (litLeaf lineOf printOf helpers)
open CmVerify.Spec
open CmVerify.Spec.Constant
open CmVerify.Spec.Precedence

/-- `int` の値 -/
def i (v : Int) : Expr := .num .int v

/-- 変数の型と、値の候補 -/
structure Kind where
  ty : Ty
  /-- 関数の名前に使う1文字 -/
  letter : String
  pool : List Expr
  deriving Repr, BEq, Inhabited

/-- `int` の変数 -/
def int : Kind := { ty := .int .int, letter := "i", pool := [i 7, i 2, i 3, i 12, i (-5)] }

/-- `bool` の変数 -/
def bool : Kind := { ty := .bool, letter := "b", pool := [.bool true, .bool false] }

/-- `uint` の変数（幅を広げる変換で、符号の反転とビットの反転の順が分かる値） -/
def uint : Kind := { ty := .int .uint, letter := "u", pool := [.num .uint 1, .num .uint 0, .num .uint 4000000000] }

/-- `utiny` に入らない値を含む `int` の変数 -/
def big : Kind := { int with letter := "g", pool := [i 1000, i 300, i 7, i 2, i (-5)] }

/-- 変数の名前 -/
def varNames : List String := ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]

def varName (j : Nat) : String := varNames.getD j "z"

/-- 変数の値の、全ての組 -/
def combos : List Kind → List (List Expr)
  | [] => [[]]
  | k :: ks => k.pool.flatMap fun v => (combos ks).map (v :: ·)

/-- 葉の値 -/
def leafVal : Expr → Option Val
  | .num t v => some (.num (.known t) (bitsOf t.width v))
  | .bool b => some (.bool b)
  | .flt t bits => some (.flt t bits)
  | _ => none

/-- 変数に値を入れたときの、名前と値の対応 -/
def envOf (args : List Expr) : Env := args.zipIdx.filterMap fun (e, j) => (leafVal e).map fun v => (varName j, v)

/-- 値の型 -/
def tyOf : Val → Option Ty
  | .num (.known t) _ => some (.int t)
  | .num (.loose _) _ => none
  | .bool _ => some .bool
  | .flt t _ => some (.flt t)

/-- 検査にする式 -/
structure Form where
  /-- 関数の名前 -/
  name : String
  /-- 変数の型と、値の候補 -/
  kinds : List Kind
  /-- 式の字句（変数は `.ref` の葉で書く） -/
  toks : List Tok
  /-- 別の結び付きで読んだ木（無ければ、区別する相手が無い） -/
  other : Option Expr := none
  /-- 式の前に置く文 -/
  setup : List String := []
  /-- 関数の前に置く宣言 -/
  decls : List String := []
  /-- 返す値の木（字句の並びを読んだ木と違うときだけ書く。返す前の文で変えた変数を返すときに使う） -/
  meaning : Option Expr := none
  /-- 使う実引数の組（空なら、値の候補の全ての組から選ぶ） -/
  given : List (List Expr) := []
  deriving Inhabited

namespace Form

/-- 文書の優先順位で読んだ木 -/
def tree (f : Form) : Option Expr := f.meaning <|> parse f.toks

/-- 木の値 -/
def valueOf (e : Option Expr) (args : List Expr) : Out :=
  match e with
  | some e => eval (envOf args) e
  | none => .invalid

/-- 実引数の組の候補 -/
def inputs (f : Form) : List (List Expr) := if f.given.isEmpty then combos f.kinds else f.given

/-- 値が決まる組での、木の値の型（型が合わなければ、無い） -/
def tyOfTree (f : Form) (e : Option Expr) : Option Ty :=
  f.inputs.findSome? fun args =>
    match valueOf e args with
    | .val v => tyOf v
    | _ => none

/-- 結果の型 -/
def ty (f : Form) : Option Ty := f.tyOfTree f.tree

/-- 別の結び付きなら、型が合うかどうか -/
def otherTyped (f : Form) : Bool := f.other.isSome && (f.tyOfTree f.other).isSome

/-- 値が決まる実引数の組（別の結び付きと違う値になる組と、それ以外） -/
def split (f : Form) : List (List Expr) × List (List Expr) :=
  let tree := f.tree
  let settled := f.inputs.filter fun args =>
    match valueOf tree args with
    | .val _ => true
    | _ => false
  settled.partition fun args => f.other.isSome && valueOf f.other args != valueOf tree args

/-- 検査に使う実引数の組 -/
def args (f : Form) : List (List Expr) :=
  let (apart, same) := f.split
  let picked := apart.take 4
  picked ++ same.take (6 - picked.length)

/-- 別の結び付きと、値で区別できるかどうか -/
def distinct (f : Form) : Bool := !f.split.1.isEmpty

/-- 関数の仮引数の並び -/
def params (f : Form) : String := ", ".intercalate (f.kinds.zipIdx.map fun (k, j) => s!"{k.ty.name} {varName j}")

/-- 式を返す関数 -/
def fn (f : Form) (ret : Ty) : String :=
  let last := s!"return {text f.toks};"
  if f.setup.isEmpty then s!"{ret.name} {f.name}({f.params}) \{ {last} }"
  else s!"{ret.name} {f.name}({f.params}) \{\n" ++ String.join ((f.setup ++ [last]).map fun l => s!"    {l}\n") ++ "}"

/-- 式の値を確かめる文と、期待する行（1つの組につき1行） -/
def rows (f : Form) (ret : Ty) : List String × List Line :=
  let tree := f.tree
  (f.args.map fun as =>
    let call := s!"{f.name}({", ".intercalate (as.map litLeaf)})"
    (printOf ret call, lineOf ret s!"`{text f.toks}` の {call}" (valueOf tree as))).unzip

/-- 型が合う式の、値の検査に使う部品 -/
def parts (f : Form) : List String × List String × List Line :=
  match f.ty with
  | some ret =>
    let (body, expect) := f.rows ret
    (f.decls ++ helpers ret ++ [f.fn ret], body, expect)
  | none => ([], [], [])

end Form

/-- 幾つかの式を、1つの検査にする -/
def formCase (name : String) (fs : List Form) : ExecCase :=
  let ps := fs.map (·.parts)
  { name, decls := dedup (ps.flatMap (·.1)), body := ps.flatMap (·.2.1), expect := ps.flatMap (·.2.2) }

/-- 文書の結び付きでは型の合わない式が、コンパイルエラーになる検査（値は `auto` の変数で受けるので、エラーになる理由は、式の型だけである） -/
def refusedCase (f : Form) : ExecCase :=
  { name := s!"reject_{f.name}"
    body := ((f.kinds.zip (f.inputs.headD [])).zipIdx.map fun ((k, v), j) => s!"{k.ty.name} {varName j} = {litLeaf v};") ++ [s!"auto r = {text f.toks};"]
    expect := []
    ending := .reject ["error: ", " --> "] }

end CmVerify.Items.Cm.Expr01
