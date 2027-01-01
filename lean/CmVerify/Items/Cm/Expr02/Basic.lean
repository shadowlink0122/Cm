import CmVerify.Item

/-!
# CM-EXPR-02 の組み立て

検査は、「式の形」（同じ値になる、違う書き方の式）と「書く場所」（式の値を使う所）の組である。

- 式の形は、値の型ごとに、決めた1つの値になる式を並べる（`int` なら、どの形も `5` になる）
- 書く場所は、その値を使って、決めた行を出力する
- 関数を呼ぶ形は、呼ばれた回数を `calls_made` に数え、場所ごとの評価の回数と比べる
-/

namespace CmVerify.Items.Cm.Expr02

/-- 式の形 -/
structure Form where
  tag : String
  expr : String
  /-- 式が使う変数の宣言 -/
  setup : List String := []
  /-- 1回の評価で、数える関数を呼ぶ回数 -/
  calls : Nat := 0
  /-- 結び付きの弱さ（0 はかっこが要らない形、1 は単項の演算子と間接参照、2 は `as`、3 は2項の演算子、4 は三項演算子と `match`） -/
  level : Nat := 0
  /-- 引用符を含む（文字列の補間の中に書けない） -/
  quoted : Bool := false
  /-- 評価のたびに変わる変数と、1回だけ評価した後の値（評価の回数が1回の場所だけで使う） -/
  after : Option (String × String) := none
  deriving Inhabited

/--
書く場所。
`#E` は式、`#P` は演算子の隣に書く式（かっこの要らない形でなければ、かっこで包む）、`#T` は三項演算子の枝に書く式（三項演算子と `match` だけを、かっこで包む）である。
`inside` があるときは、式の変数の宣言と、`inside` の文を、その型を返す関数に書き、`#R` がその関数の名前になる。
-/
structure Place where
  tag : String
  decls : List String := []
  body : List String
  want : List String
  /-- 式を評価する回数 -/
  times : Nat := 1
  /-- 文字列の補間の中に書く -/
  inText : Bool := false
  inside : Option (String × List String) := none
  deriving Inhabited

/-- 値の型1つぶんの、式の形と書く場所 -/
structure Kind where
  tag : String
  prelude : List String
  forms : List Form
  places : List Place
  /-- 組にしない、式の形と場所の名前（文書が使えないと書いている組と、型の決まらない組） -/
  skip : String → String → Bool := fun _ _ => false

/-- 式を、場所の文に埋める -/
def fill (f : Form) (s : String) : String :=
  let wrap := fun (n : Nat) => if f.level ≥ n then "(" ++ f.expr ++ ")" else f.expr
  ((s.replace "#E" f.expr).replace "#P" (wrap 1)).replace "#T" (wrap 4)

/-- 組にできるかどうか -/
def fits (f : Form) (p : Place) : Bool := !(f.quoted && p.inText) && (f.after.isNone || p.times == 1)

/-- 1件の検査 -/
def build (k : Kind) (f : Form) (p : Place) : ExecCase :=
  let name := s!"{k.tag}_{p.tag}_from_{f.tag}"
  let run := s!"run_{name}"
  let own := match p.inside with
    | none => []
    | some (ty, lines) => [s!"{ty} {run}() \{\n" ++ String.join ((f.setup ++ lines.map (fill f)).map fun l => "    " ++ l ++ "\n") ++ "}"]
  let (show2, seen) : List String × List Line := match f.after, p.inside with
    | some (e, v), none => ([s!"println(\"\{{e}}\");"], [.exact v "1回だけ評価した後の、変数の値"])
    | _, _ => ([], [])
  let (show3, count) : List String × List Line :=
    if f.calls == 0 then ([], []) else (["println(\"{calls_made}\");"], [.exact (toString (f.calls * p.times)) "関数を呼んだ回数"])
  { name, decls := k.prelude ++ p.decls ++ own
    body := (if f.calls == 0 then [] else ["calls_made = 0;"]) ++ (if p.inside.isSome then [] else f.setup) ++ p.body.map (fun l => (fill f l).replace "#R" run) ++ show2 ++ show3
    expect := (p.want.map fun w => Line.exact w s!"`{f.expr}` を書いた所の結果") ++ seen ++ count }

def cases (k : Kind) : List ExecCase := k.places.flatMap fun p => (k.forms.filter fun f => fits f p && !k.skip f.tag p.tag).map fun f => build k f p

/-- 値の型の名前と、その検査 -/
def group (k : Kind) : String × List ExecCase := (k.tag, cases k)

end CmVerify.Items.Cm.Expr02
