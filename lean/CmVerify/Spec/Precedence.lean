import CmVerify.Spec.Constant

/-!
# 演算子の優先順位と結び付き

ソースに並べた字句から、どの演算がどの値に当たるかを決める規則を、字句の並びを式の木へ読む関数（`parse`）で表す。
木の値は、`CmVerify/Spec/Constant.lean` の定義で求める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/operators.md` の「演算子の優先順位」: 括弧、単項演算子、乗除、加減、シフト、比較、等価、`&`、`^`、`|`、`&&`、`||`、三項演算子の順に、先に結び付く
- `docs/design/cm_grammar.md` の「演算子の優先順位（低→高）」
  - 二項演算子は、左の被演算子にだけ同じ段の式を書けるので、左から結び付く
  - 三項演算子は、最後の枝にだけ同じ段の式を書けるので、右から結び付く（真ん中の枝には、どの段の式も書ける）
  - 単項演算子の被演算子は、同じ段の式である（`- -a` と `!!b` を、括弧なしで書ける）
- `docs/architecture/types/casts.md` の「概要」: `as` は、単項演算子の次に、乗除より先に結び付き、左から続けて書ける（`x as int as double`）

規則は次のとおりである。

1. 段の数が大きい演算ほど、先に結び付く
2. 同じ段の二項演算子は、左から結び付く
-/

namespace CmVerify.Spec.Precedence

open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 二項演算子 -/
inductive Infix where
  /-- 算術、ビット演算、シフト -/
  | arith (op : BinOp)
  /-- 比較 -/
  | cmp (op : CmpOp)
  /-- `&&` -/
  | land
  /-- `||` -/
  | lor
  deriving Repr, DecidableEq, BEq, Inhabited

namespace Infix

/-- Cmのソースでの演算子 -/
def symbol : Infix → String
  | .arith op => op.symbol
  | .cmp op => op.symbol
  | .land => "&&"
  | .lor => "||"

/-- 検査の名前に使う語（`&&` と `||` は、ビット演算の `and`、`or` と分ける） -/
def name : Infix → String
  | .arith op => op.name
  | .cmp op => op.name
  | .land => "land"
  | .lor => "lor"

/-- 演算子の段（`operators.md` の表の3番から12番を、下から数えたもの。大きいほど先に結び付く） -/
def level : Infix → Nat
  | .arith .mul | .arith .div | .arith .mod => 10
  | .arith .add | .arith .sub => 9
  | .arith .shl | .arith .shr => 8
  | .cmp .lt | .cmp .le | .cmp .gt | .cmp .ge => 7
  | .cmp .eq | .cmp .ne => 6
  | .arith .band => 5
  | .arith .bxor => 4
  | .arith .bor => 3
  | .land => 2
  | .lor => 1

/-- 2つの式を、演算子でつないだ木 -/
def join : Infix → Expr → Expr → Expr
  | .arith op, a, b => .bin op a b
  | .cmp op, a, b => .cmp op a b
  | .land, a, b => .land a b
  | .lor, a, b => .lor a b

/-- 算術、ビット演算、シフトの演算子 -/
def ariths : List Infix := [.mul, .div, .mod, .add, .sub, .shl, .shr, .band, .bxor, .bor].map .arith

/-- 比較の演算子 -/
def cmps : List Infix := [.lt, .le, .gt, .ge, .eq, .ne].map .cmp

/-- 全ての二項演算子 -/
def all : List Infix := ariths ++ cmps ++ [.land, .lor]

end Infix

/-- 三項演算子の段 -/
def condLevel : Nat := 0

/-- `as` の段 -/
def castLevel : Nat := 11

/-- 単項演算子の段 -/
def unaryLevel : Nat := 12

/-- 名前、リテラル、括弧で囲んだ式、後置の式の段 -/
def primaryLevel : Nat := 13

/-- 式の字句 -/
inductive Tok where
  /-- 1つの値として読む字句の並び（変数、リテラル、`xs[1]` や `f(a)` のような後置の式）。ソースの書き方と、値を持つ -/
  | atom (text : String) (value : Expr)
  /-- 演算子、括弧、`?`、`:` -/
  | sym (s : String)
  /-- `as` と、その後の型 -/
  | asTy (t : Ty)
  deriving Repr, BEq, Inhabited

/-- 単項演算子の記号から、式の木を作る関数を引く（単項の `+` は、被演算子の値をそのまま返す） -/
def prefixOf : String → Option (Expr → Expr)
  | "-" => some (.un .neg)
  | "+" => some id
  | "~" => some (.un .bnot)
  | "!" => some .lnot
  | _ => none

mutual

/-- 段 `k` の式を1つ読み、残りの字句と一緒に返す（最初の引数は、読む深さの上限） -/
def readAt : Nat → Nat → List Tok → Option (Expr × List Tok)
  | 0, _, _ => none
  | fuel + 1, k, ts =>
    if k == condLevel then do
      let (c, rest) ← readAt fuel (k + 1) ts
      match rest with
      | .sym "?" :: rest => do
        let (x, rest) ← readAt fuel condLevel rest
        match rest with
        | .sym ":" :: rest => do
          let (y, rest) ← readAt fuel condLevel rest
          some (.cond c x y, rest)
        | _ => none
      | _ => some (c, rest)
    else if k < castLevel then do
      let (l, rest) ← readAt fuel (k + 1) ts
      readInfix fuel k l rest
    else if k == castLevel then do
      let (a, rest) ← readAt fuel unaryLevel ts
      readCasts fuel a rest
    else if k == unaryLevel then
      match ts with
      | .sym s :: rest =>
        match prefixOf s with
        | some f => do
          let (a, rest) ← readAt fuel unaryLevel rest
          some (f a, rest)
        | none => readAt fuel primaryLevel ts
      | _ => readAt fuel primaryLevel ts
    else
      match ts with
      | .atom _ v :: rest => some (v, rest)
      | .sym "(" :: rest => do
        let (e, rest) ← readAt fuel condLevel rest
        match rest with
        | .sym ")" :: rest => some (e, rest)
        | _ => none
      | _ => none

/-- 段 `k` の二項演算子が続く間、左から順に木を作る -/
def readInfix : Nat → Nat → Expr → List Tok → Option (Expr × List Tok)
  | 0, _, _, _ => none
  | fuel + 1, k, l, ts =>
    match ts with
    | .sym s :: rest =>
      match Infix.all.find? fun o => o.symbol == s && o.level == k with
      | some o => do
        let (r, rest) ← readAt fuel (k + 1) rest
        readInfix fuel k (o.join l r) rest
      | none => some (l, ts)
    | _ => some (l, ts)

/-- `as 型` が続く間、左から順に木を作る -/
def readCasts : Nat → Expr → List Tok → Option (Expr × List Tok)
  | 0, _, _ => none
  | fuel + 1, a, ts =>
    match ts with
    | .asTy t :: rest => readCasts fuel (.cast t a) rest
    | _ => some (a, ts)

end

/-- 字句の並びの全体を、1つの式として読む -/
def parse (ts : List Tok) : Option Expr := do
  let (e, rest) ← readAt (16 * (ts.length + 1)) condLevel ts
  if rest.isEmpty then some e else none

/-- 括弧で囲む -/
def paren (ts : List Tok) : List Tok := [.sym "("] ++ ts ++ [.sym ")"]

/--
式の木を、要る括弧だけを付けて、字句の並びにする。

- `leaf` は、葉の書き方である
- `outer` は、置く場所に書ける段の下限である（それより小さい段の式を、括弧で囲む）
-/
def write (leaf : Expr → String) (outer : Nat) : Expr → List Tok
  | .cond c x y =>
    guarded condLevel (write leaf 1 c ++ [.sym "?"] ++ write leaf condLevel x ++ [.sym ":"] ++ write leaf condLevel y)
  | .bin op a b => infixed (.arith op) (write leaf (Infix.arith op).level a) (write leaf ((Infix.arith op).level + 1) b)
  | .cmp op a b => infixed (.cmp op) (write leaf (Infix.cmp op).level a) (write leaf ((Infix.cmp op).level + 1) b)
  | .land a b => infixed .land (write leaf Infix.land.level a) (write leaf (Infix.land.level + 1) b)
  | .lor a b => infixed .lor (write leaf Infix.lor.level a) (write leaf (Infix.lor.level + 1) b)
  | .cast t a => guarded castLevel (write leaf castLevel a ++ [.asTy t])
  | .un op a => guarded unaryLevel ([.sym op.symbol] ++ write leaf unaryLevel a)
  | .lnot a => guarded unaryLevel ([.sym "!"] ++ write leaf unaryLevel a)
  | e => [.atom (leaf e) e]
where
  /-- 段 `k` の字句の並びに、要るときだけ括弧を付ける -/
  guarded (k : Nat) (ts : List Tok) : List Tok := if k < outer then paren ts else ts
  /-- 演算子でつなぐ -/
  infixed (o : Infix) (l r : List Tok) : List Tok := guarded o.level (l ++ [.sym o.symbol] ++ r)

/--
字句の並びを、ソースの文字列にする。
単項演算子は後ろの字句に付けて書き、同じ記号が続くときだけ間を空ける（`- -a` が `--` と読まれないようにする）。
-/
def text (ts : List Tok) : String := go true ts
where
  /-- 最初の引数は、値の始まる位置（単項演算子を書ける位置）かどうか -/
  go : Bool → List Tok → String
    | _, [] => ""
    | _, .atom s _ :: rest => s ++ sep rest ++ go false rest
    | _, .asTy t :: rest => s!"as {t.name}" ++ sep rest ++ go false rest
    | _, .sym "(" :: rest => "(" ++ go true rest
    | _, .sym ")" :: rest => ")" ++ sep rest ++ go false rest
    | start, .sym s :: rest =>
      if start then
        let gap := match rest with
          | .sym t :: _ => if s == t then " " else ""
          | _ => ""
        s ++ gap ++ go true rest
      else s ++ " " ++ go true rest
  /-- 値の後ろに置く空白 -/
  sep : List Tok → String
    | [] => ""
    | .sym ")" :: _ => ""
    | _ => " "

/-- 検査に使う、`int` の変数 -/
private def v (s : String) : Tok := .atom s (.ref s)

-- 表のとおりに結び付く（`operators.md` の例）
#guard parse [v "a", .sym "+", v "b", .sym "*", v "c"] == some (.bin .add (.ref "a") (.bin .mul (.ref "b") (.ref "c")))
#guard parse [.sym "(", v "a", .sym "+", v "b", .sym ")", .sym "*", v "c"] ==
  some (.bin .mul (.bin .add (.ref "a") (.ref "b")) (.ref "c"))
#guard parse [v "a", .sym "||", v "b", .sym "&&", v "c"] == some (.lor (.ref "a") (.land (.ref "b") (.ref "c")))
-- 同じ段は、左から結び付く
#guard parse [v "a", .sym "-", v "b", .sym "-", v "c"] == some (.bin .sub (.bin .sub (.ref "a") (.ref "b")) (.ref "c"))
-- 比較は、ビット演算より先に結び付く
#guard parse [v "a", .sym "&", v "b", .sym "==", v "c"] == some (.bin .band (.ref "a") (.cmp .eq (.ref "b") (.ref "c")))
-- 三項演算子は、右から結び付く
#guard parse [v "a", .sym "?", v "b", .sym ":", v "c", .sym "?", v "d", .sym ":", v "e"] ==
  some (.cond (.ref "a") (.ref "b") (.cond (.ref "c") (.ref "d") (.ref "e")))
-- `as` は、単項演算子の次に、乗除より先に結び付く
#guard parse [.sym "-", v "a", .asTy (.int .long), .sym "/", v "b"] ==
  some (.bin .div (.cast (.int .long) (.un .neg (.ref "a"))) (.ref "b"))
#guard parse [v "a", .asTy (.int .int), .asTy (.int .long)] == some (.cast (.int .long) (.cast (.int .int) (.ref "a")))
#guard parse [v "a", .asTy (.int .long), .sym "*", v "b"] == some (.bin .mul (.cast (.int .long) (.ref "a")) (.ref "b"))
-- 単項の `+` は、値を変えない
#guard parse [v "a", .sym "-", .sym "+", v "b"] == some (.bin .sub (.ref "a") (.ref "b"))
-- 字句が余れば、読めない
#guard parse [v "a", v "b"] == none && parse [v "a", .sym "+"] == none && parse [.sym "(", v "a"] == none
-- 要る括弧だけを付けて書く
#guard text (write (fun | .ref s => s | _ => "") 0
  (.bin .sub (.ref "a") (.bin .sub (.un .neg (.un .neg (.ref "b"))) (.bin .mul (.cast (.int .long) (.ref "c")) (.ref "d"))))) ==
  "a - (- -b - c as long * d)"
#guard text (write (fun | .ref s => s | _ => "") 0
  (.cond (.lnot (.cmp .lt (.ref "a") (.ref "b"))) (.cond (.ref "p") (.ref "c") (.ref "d")) (.cond (.ref "q") (.ref "e") (.ref "f")))) ==
  "!(a < b) ? p ? c : d : q ? e : f"
-- 全ての二項演算子が、`all` に1回ずつある
#guard Infix.all.length == 18 && (Infix.all.map (·.symbol)).eraseDups.length == 18

end CmVerify.Spec.Precedence
