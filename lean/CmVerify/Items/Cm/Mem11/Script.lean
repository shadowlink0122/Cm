import CmVerify.Items.Cm.Mem11.Base
import CmVerify.Spec.Compound
import CmVerify.Spec.Step

/-!
# CM-MEM-11 の、検査の組み立て

1つの検査は、値の型、左辺値の根元の書き方（`Root`）、代入の並び（`Act`）から作る。

1. 値の全ての葉へ、違う番号の値を入れる
2. 全ての葉を、1行に出力する
3. 代入を1つ行うたびに、全ての葉を、もう一度出力する

値は、直前と直後に番兵のフィールドを置いた構造体（`near`）の中に置き、番兵も葉として出力する（値の外へはみ出す書き込みが、番兵の変化として現れる）。

Cmの文と、期待する行は、同じ `Act` の並びから作る。
期待する行は、`Spec.Place.set?` で経路の先だけを置き換えた木の、全ての葉である。
-/

namespace CmVerify.Items.Cm.Mem11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Place (Val Path set? leaf?)

/-- 代入の種類 -/
inductive Op where
  /-- `=`（`style` は、右辺の書き方。0は関数の戻り値、1は変数、2は定数の式） -/
  | set (style : Nat)
  /-- 整数の複合代入（右辺は、左辺と同じ型の値） -/
  | comp (op : BinOp) (rhs : Int)
  /-- 浮動小数の複合代入（値を正確に表せる範囲だけで使う） -/
  | scale (op : BinOp) (rhs : Nat)
  /-- 文字列の `+=` -/
  | append (s : String)
  /-- `++` と `--`（`used` は、式の値を使うかどうか） -/
  | step (d : Spec.Step.Dir) (f : Spec.Step.Fix) (used : Bool)
  /-- 同じ値の、別の経路の先からの複製 -/
  | copy (src : Path)
  /-- 同じ値の、別の経路の先との入れ替え（一時の変数を使う3つの文） -/
  | swap (other : Path)
  /-- 整数の葉への、`int` 型の値の代入（葉の型とは、幅が違ってよい。`literal` は、数字のリテラルで書くかどうか） -/
  | wide (value : Int) (literal : Bool)
  /-- 整数の葉への、右辺が `int` 型の数字のリテラルの複合代入（葉の型とは、幅が違ってよい） -/
  | wideComp (op : BinOp) (rhs : Int)
  deriving Repr, Inhabited

/-- 代入1つ -/
structure Act where
  path : Path
  op : Op
  deriving Repr, Inhabited

/-- 代入の文の置き場所 -/
inductive Mode where
  /-- 検査の本体に書く -/
  | inline
  /-- 値の型のメソッドに書き、式 `recv` をレシーバにして呼ぶ -/
  | method (recv : String)
  /-- ポインタの仮引数 `p` を持つ関数に書き、式 `arg` を渡して呼ぶ -/
  | func (arg : String)
  deriving Repr, Inhabited

/-- 左辺値の根元 -/
structure Root where
  tag : String
  /-- トップレベルの宣言 -/
  decls : List String := []
  /-- 値を作る文 -/
  setup : List String
  /-- 左辺値の先頭（`a.`、`p->`、`(*p).` など） -/
  base : String
  /-- 全ての値を、1行に出力する文 -/
  emit : List String
  /-- 出力する値の全体 -/
  tree : Val String
  /-- `tree` の中の、左辺値の根元の位置 -/
  pre : Path := []
  /-- 行の末尾に出る、`tree` に入らない値 -/
  tail : String := ""
  mode : Mode := .inline

/-- 値の直後に置く番兵（1バイトのフィールドだけなので、値との間に詰め物が入らない） -/
def edgeTy : Ty := .struct "Edge" ((["a", "b", "c", "d"] : List String).map fun f => (f, .leaf (.num .utiny)))

/-- 型 `t` の値 `v` の直前と直後に、番兵のフィールドを置いた構造体（`before` は8バイトなので、`v` との間に詰め物が入らない） -/
def near (t : Ty) : Ty :=
  let name := String.ofList (t.cm.toList.map fun c => if c.isAlphanum then c else '_')
  .struct s!"Near_{name}" [("before", .leaf (.num .long)), ("v", t), ("after", edgeTy)]

/-- 行を終える文 -/
def endLine : String := "println(\"\");"

/-- 番兵を置かずに、型 `t` の変数 `a` そのものを左辺値の根元にする根元（`ls` は、変数 `a` の後に置く宣言、`word` は `static` などの、型の前に書く語） -/
def bare (tag : String) (t : Ty) (base : String) (ls : List String := []) (mode : Mode := .inline) (decls : List String := []) (word : String := "") : Root :=
  { tag, decls, base, mode
    setup := s!"{word}{t.cm} a = {t.make "1" 0};" :: ls
    emit := [t.print "a" 0, endLine]
    tree := t.value 1 }

/-- 番兵の間に置いた値 `a.v` を、左辺値の根元にする根元 -/
def single (tag : String) (t : Ty) (base : String) (ls : List String := []) (mode : Mode := .inline) (decls : List String := []) (word : String := "") : Root :=
  { bare tag (near t) base ls mode ((near t).decls ++ decls) word with pre := [.field "v"] }

/-- 2つの値 `b.v` と `a.v` のうち、`a.v` を左辺値の根元にする根元（`b` が変わらないことも確かめる） -/
def double (tag : String) (t : Ty) (base : String) (ls : List String) (decls : List String := []) (mode : Mode := .inline) : Root :=
  let n := near t
  { tag, base, mode
    decls := n.decls ++ decls
    setup := [s!"{n.cm} b = {n.make "1" 0};", s!"{n.cm} a = {n.make "1" n.size};"] ++ ls
    emit := [n.print "b" 0, n.print "a" 0, endLine]
    tree := (Ty.array n 2).value 1
    pre := [.index 1, .field "v"] }

/-- 3個の要素の配列 `a` の、1番の要素を左辺値の根元にする根元（前後の要素が、番兵の働きをする） -/
def middle (tag : String) (t : Ty) (base : String) (ls : List String := []) (mode : Mode := .inline) : Root :=
  { bare tag (.array t 3) base ls mode with pre := [.index 1] }

/-- 番兵を置かないグローバル変数 `g_<uid>` -/
def bareGlobal (tag : String) (t : Ty) (uid base : String) (mode : Mode := .inline) : Root :=
  { tag, base, mode
    decls := [s!"{t.cm} g_{uid} = {t.make "1" 0};"]
    setup := []
    emit := [t.print s!"g_{uid}" 0, endLine]
    tree := t.value 1 }

/-- 番兵の間に値を置いたグローバル変数（値は `g_<uid>.v`） -/
def globalRoot (tag : String) (t : Ty) (uid base : String) (mode : Mode := .inline) : Root :=
  let r := bareGlobal tag (near t) uid base mode
  { r with decls := (near t).decls ++ r.decls, pre := [.field "v"] }

/-- 構造体の値の、左辺値の根元の書き方の一覧（`uid` は、検査ごとに違う名前） -/
def structRoots (t : Ty) (uid : String) : List Root :=
  let n := t.cm
  let hold := [s!"struct Hold_{n} \{ short pad; {n}* ptr; {n}*[2] refs; tiny tail; }"]
  let holdInit := s!"Hold_{n} h = Hold_{n}\{pad: -21555, ptr: &a.v, refs: [&b.v, &a.v], tail: -86};"
  let held (r : Root) : Root := { r with emit := r.emit.dropLast ++ ["println(\"{h.pad} {h.tail}\");"], tail := "-21555 -86" }
  [single "local" t "a.v.",
   single "arrow" t "p->" [s!"{n}* p = &a.v;"],
   single "star" t "(*p)." [s!"{n}* p = &a.v;"],
   globalRoot "global" t uid s!"g_{uid}.v.",
   single "static" t "a.v." (word := "static "),
   single "self" t "self." (mode := .method "a.v"),
   globalRoot "selfglobal" t uid "self." (.method s!"g_{uid}.v"),
   middle "selfelem" t "self." (mode := .method "a[1]"),
   single "param" t "p->" (mode := .func "&a.v"),
   globalRoot "paramglobal" t uid "(*p)." (.func s!"&g_{uid}.v"),
   middle "paramindex" t "p[1]." (mode := .func "&a[0]"),
   middle "elem" t "a[1].",
   middle "index" t "p[1]." [s!"{n}* p = &a[0];"],
   double "refarray" t "ps[1]->" ["Ref_" ++ n ++ "[2] ps = [&b.v, &a.v];"] [s!"typedef Ref_{n} = {n}*;"],
   held (double "field" t "h.ptr->" [holdInit] hold),
   held (double "fieldrefs" t "h.refs[1]->" [holdInit] hold),
   held (double "fieldarrow" t "hp->refs[1]->" [holdInit, s!"Hold_{n}* hp = &h;"] hold),
   single "twice" t "(*pp)->" [s!"{n}* p = &a.v;", s!"({n}*)* pp = &p;"],
   single "address" t "(&a)->v.",
   single "paren" t "(a).v.",
   single "call" t s!"pass_{n}(&a.v)->" [] .inline [s!"{n}* pass_{n}({n}* p) \{ return p; }"]]

/-- 添字の書き方（`style` から始めて、段ごとに変える） -/
def indexText (style : Nat) (pos k : Nat) : String :=
  match (style + pos) % 6 with
  | 0 => toString k
  | 1 => s!"i{k}"
  | 2 => s!"w{k}"
  | 3 => s!"i{k + 1} - 1"
  | 4 => s!"ix[{k}]"
  | _ => s!"u{k}"

/-- 文の並びが使う添字の変数の宣言（`z` は、値が `0` の、`int` の変数の名前） -/
def indexDecls (z : String) (stmts : List String) : List String :=
  let used (s : String) : Bool := stmts.any fun l => Str.hasSub l s
  let vars (ty pre : String) : List String :=
    ((List.range 6).filter fun k => used s!"[{pre}{k}]" || used s!"[{pre}{k} ").map fun k => s!"{ty} {pre}{k} = ({z} + {k}) as {ty};"
  vars "int" "i" ++ vars "long" "w" ++ vars "utiny" "u" ++ (if used "[ix[" then ["int[5] ix = [0, 1, 2, 3, 4];"] else [])

/-- 葉の型 `k` の、番号 `n` の値を表す定数の式（定数で書けない型は `none`） -/
def constant? (n : Nat) (k : Kind) : Option String :=
  match k with
  | .num .ulong => none
  | .num t => some s!"({k.num? n}) as {t.name}"
  | .bool => some (k.shown n)
  | .text => some ("\"" ++ k.shown n ++ "\"")
  | .tone => some ("Tone::" ++ ["Red", "Green", "Blue", "Gray"].getD (n % 4) "Red")
  | .ref => some s!"&pool[{n % 64}]"
  | _ => none

/-- 代入1つの、Cmの文と、代入の後の値 -/
structure Done where
  /-- 右辺の型と、右辺の値を作る式（仮引数か変数で渡すとき） -/
  arg : Option (String × String) := none
  /-- 左辺値の式から、代入の文を作る（`x` は、右辺の値の名前） -/
  stmts : (place x : String) → List String
  /-- 代入の文が出力する行 -/
  lines : List Line := []
  new : Val String
  /-- `new` のほかに変わる場所と、その値 -/
  also : Option (Path × Val String) := none

/-- 代入1つを、型と、代入の前の値から求める（`num` は、書く値の番号の先頭、`place` は、別の経路の左辺値の式を作る） -/
def perform (t : Ty) (v : Val String) (a : Act) (num : Nat) (place : Path → String) : Option Done := do
  let sub ← t.at? a.path
  let old := (leaf? v a.path).getD ""
  match a.op, sub with
  | .copy src, _ => return { stmts := fun p _ => [s!"{p} = {place src};"], new := ← Place.get? v src }
  | .swap other, _ =>
    let mine ← Place.get? v a.path
    return { stmts := fun p _ => [s!"{sub.cm} t{num} = {p};", s!"{p} = {place other};", s!"{place other} = t{num};"], new := ← Place.get? v other, also := some (other, mine) }
  | .wide n lit, .leaf (.num ty) =>
    if n < ty.minVal || ty.maxVal < n then none
    let new := Val.leaf (toString n)
    if lit then return { stmts := fun p _ => [s!"{p} = {n};"], new }
    return { arg := some ("int", toString n), stmts := fun p x => [s!"{p} = {x};"], new }
  | .set style, .leaf k =>
    let n := k.fresh num old
    let new := Val.leaf (k.shown n)
    match style, constant? n k with
    | 2, some c => return { stmts := fun p _ => [s!"{p} = {c};"], new }
    | 1, _ => return { arg := some (k.cm, s!"gen_{k.tag}({n})"), stmts := fun p x => [s!"{p} = {x};"], new }
    | _, _ => return { stmts := fun p _ => [s!"{p} = gen_{k.tag}({n});"], new }
  | .set _, .struct s _ => return { stmts := fun p _ => [s!"{p} = make_{s}({num});"], new := sub.value num }
  | .set _, .array _ _ | .set _, .slice _ _ | .set _, .alias _ _ => return { arg := some (sub.cm, sub.make (toString num) 0), stmts := fun p x => [s!"{p} = {x};"], new := sub.value num }
  | .comp op rhs, .leaf (.num ty) =>
    let r := Compound.intInt op ty ty (← old.toInt?) rhs
    if r.panic || r.unspec then none
    return { stmts := fun p _ => [s!"{p} {op.symbol}= ({rhs}) as {ty.name};"], new := .leaf (toString r.val) }
  | .wideComp op rhs, .leaf (.num ty) =>
    let r := Compound.intInt op ty .int (← old.toInt?) rhs
    if r.panic || r.unspec then none
    return { stmts := fun p _ => [s!"{p} {op.symbol}= {rhs};"], new := .leaf (toString r.val) }
  | .scale op rhs, .leaf k =>
    let x ← old.toInt?
    let r ← match op with
      | .add => some (x + rhs)
      | .sub => some (x - rhs)
      | .mul => some (x * rhs)
      | .div => if x % rhs == 0 then some (x / rhs) else none
      | _ => none
    return { stmts := fun p _ => [s!"{p} {op.symbol}= {rhs}.0 as {k.cm};"], new := .leaf (toString r) }
  | .append s, .leaf .text => return { stmts := fun p _ => [s!"{p} += \"{s}\";"], new := .leaf (old ++ s) }
  | .step d f used, .leaf (.num ty) =>
    let x ← old.toInt?
    let r := Spec.Step.intStoredOf d ty x
    let value := Spec.Step.intValueOf f d ty x
    if r.unspec || value.unspec then none
    return { new := .leaf (toString r.val)
             stmts := fun p _ => if used then ["println(\"" ++ hole (Spec.Step.expr f d p) ++ "\");"] else [Spec.Step.expr f d p ++ ";"]
             lines := if used then [.exact (toString value.val)] else [] }
  | _, _ => none

/-- 値の全体の行 -/
def Root.line (r : Root) (tree : Val String) (what : String) : Line := .exact (flat tree ++ r.tail) what

/--
検査を1つ作る。
`style` は添字の書き方の始まりで、代入ごとに1つずつ進める。
`first` は、書く値の番号の先頭である（元の値の番号より大きくする）。
値を定めない代入が混ざっているときは、検査を作れないので、期待する行を空にする（項目の `#guard` で見つける）。
-/
def build (name : String) (t : Ty) (r : Root) (acts : List Act) (style : Nat := 0) (first : Nat := 0) : ExecCase :=
  let uid := name
  let start := if first == 0 then (Place.leaves r.tree).length + 3 else first
  let go := acts.zipIdx.foldlM (init := (r.tree, ([] : List String), ([] : List String), ([] : List Line), start)) fun (tree, tops, body, lines, num) (a, i) => do
    let at' (p : Path) : String := writePath (indexText (style + i)) r.base p
    let v ← Place.get? tree r.pre
    let d ← perform t v a num at'
    let mid ← set? tree (r.pre ++ a.path) d.new
    let tree' ← match d.also with
      | some (q, w) => set? mid (r.pre ++ q) w
      | none => some mid
    let x := s!"x{i}"
    let stmts := d.stmts (at' a.path) x
    let used := match (t.at? a.path) with
      | some s => s.size
      | none => 1
    let (tops', body') := match r.mode with
      | .inline =>
        let vars := (indexDecls "zero" (body ++ stmts)).filter fun l => !body.contains l
        ([], vars ++ (match d.arg with
          | some (ty, e) => [s!"{ty} {x} = {e};"]
          | none => []) ++ stmts)
      | .method _ | .func _ =>
        let ps := (match r.mode with
          | .func _ => [s!"{t.cm}* p"]
          | _ => []) ++ (d.arg.map fun (ty, _) => s!"{ty} {x}").toList ++ ["int z"]
        let fn := s!"void put_{uid}_{i}({", ".intercalate ps}) \{ " ++ " ".intercalate (indexDecls "z" stmts ++ stmts) ++ " }"
        let args := (match r.mode with
          | .func e => [e]
          | _ => []) ++ (d.arg.map (·.2)).toList ++ ["zero"]
        match r.mode with
        | .method recv => ([s!"impl {t.cm} \{ {fn} }"], [s!"{recv}.put_{uid}_{i}({", ".intercalate args});"])
        | _ => ([fn], [s!"put_{uid}_{i}({", ".intercalate args});"])
    pure (tree', tops ++ tops', body ++ body' ++ r.emit, lines ++ d.lines ++ [r.line tree' (writePath (fun _ k => toString k) r.base a.path)], num + used + 1)
  match go with
  | none => { name, expect := [] }
  | some (_, tops, body, lines, _) =>
    { name
      imports := ["std::io::print"]
      decls := ["int zero = 0;"] ++ t.decls ++ r.decls ++ tops
      body := r.setup ++ r.emit ++ body
      expect := r.line r.tree "init" :: lines }

/-- 名前で根元を選ぶ -/
def pickRoot (t : Ty) (uid tag : String) : Root := ((structRoots t uid).find? (·.tag == tag)).getD (single "local" t "a.v.")

/-- 名前の付いた根元で、検査を作る（検査の名前は `<先頭>_<根元>` の形） -/
def onRoot (pre : String) (t : Ty) (tag : String) (acts : List Act) (style : Nat := 0) : ExecCase :=
  let name := s!"{pre}_{tag}"
  build name t (pickRoot t name tag) acts style

end CmVerify.Items.Cm.Mem11
