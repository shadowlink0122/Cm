import CmVerify.Attr
import CmVerify.Spec.Int

/-!
# ラムダとキャプチャの意味論

ラムダを呼び出したときに本体が見る変数の値と、呼び出しの結果を、小さな言語の評価として書く。
言語が扱う値は、`int` の値と、変数を指すポインタだけである（型ごとの値の受け渡しは、検査の側で確かめる）。

根拠にした文書は、`docs/tutorials/ja/advanced/lambda.md` の次の節である。
`docs/design/CANONICAL_SPEC.md` には、ラムダのキャプチャそのものを定めた節が無い（10.14節の同名の変数の規則と、10.20節のインラインアセンブリのオペランドの規則だけがある）。

- 「クロージャのキャプチャは値コピー（読み取り専用）」
  - 「ラムダ式が外側の変数を参照すると、その変数は**値としてキャプチャ（コピー）**されます。」
  - キャプチャした変数への代入は、コンパイルエラー `Cannot assign to captured variable 'x' inside a closure` になる
  - 「ポインタ値のコピーは元の変数を指したままなので変更が伝播します」
- 「キャプチャになる変数」
  - 「外側の関数のローカル変数や仮引数、グローバル変数を本体で使うと、キャプチャになります」
  - 「ラムダ自身の仮引数と、本体の中で宣言したローカル変数は、キャプチャになりません」
  - 「キャプチャした値は、クロージャを呼び出すたびに、その時点の外側の変数からコピーされます」
  - 外側で見えている変数と同じ名前は、コンパイルエラー `Variable 'x' is already declared in an enclosing scope` になる
- 「キャプチャ付きクロージャの束縛は宣言時に固定」
  - 再代入のエラー `Cannot reassign variable 'f' that holds a capturing closure`
  - 別のラムダによるキャプチャのエラー `Cannot capture the capturing closure 'g' in another lambda`
  - 「内側のラムダだけが使うのが外側の関数の通常の変数であれば、外側のラムダもその変数を推移的にキャプチャするため、正しく動作します」
  - 「ラムダ式の即時呼び出し」と「宣言の初期化でコピーした変数からの直接呼び出し」ができる

規則は次のとおりである。

1. ラムダのキャプチャは、本体が、仮引数でも、先に宣言した本体のローカル変数でもないものとして使った変数である（入れ子のラムダのキャプチャも含む）
2. ラムダを呼び出すと、キャプチャのそれぞれについて、その時点の外側の変数の値を、新しい変数へ複製する
3. 本体は、複製した変数、仮引数、本体のローカル変数だけを見る
4. ポインタの複製は、元と同じ変数を指す（ポインタ越しの書き込みは、元の変数へ届く）
5. ラムダを入れた変数の複製は、元と同じラムダになる

値を規定しないもの（結果を `none` にする）は、次のとおりである。

- `int` の範囲に収まらない演算（あふれは、先に決める仕様の一覧にある）
- 見えない変数の読み書き、個数の合わない実引数、`return` の無い経路の値の使用
- ラムダを入れた変数への再代入の後の呼び出し（キャプチャしないラムダの再代入は、チュートリアルが認めている。この言語では扱わず、期待する行を手で書いた検査で確かめる）
- クロージャを、外側の変数が無くなった後に呼び出すこと（文書は、持ち出す形の全てをコンパイルエラーと定めているので、この言語では書けない）
-/

namespace CmVerify.Spec.Closure

open CmVerify.Spec

/-- 値の型 -/
inductive Ty where
  | int
  /-- `int` の変数を指すポインタ -/
  | ptr
  deriving Repr, BEq, Inhabited

/-- 整数の二項演算 -/
inductive Op where
  | add
  | sub
  | mul
  deriving Repr, BEq, Inhabited

mutual

/-- 式 -/
inductive Expr where
  | lit (v : Int)
  | var (x : String)
  /-- `&x` -/
  | addr (x : String)
  /-- `*p` -/
  | deref (p : Expr)
  | bin (op : Op) (a b : Expr)
  /-- ラムダを入れた変数の呼び出し `f(args)` -/
  | call (f : String) (args : List Expr)
  /-- ラムダの即時の呼び出し `((int x) => body)(args)` -/
  | now (params : List String) (body : List Stmt) (args : List Expr)

/-- 文 -/
inductive Stmt where
  /-- ローカル変数の宣言 -/
  | declare (ty : Ty) (x : String) (e : Expr)
  /-- ラムダで初期化した変数の宣言（`void` は、戻り値の無いラムダ） -/
  | bind (f : String) (void : Bool) (params : List String) (body : List Stmt)
  /-- ラムダを入れた変数による初期化 `auto g = f;` -/
  | copy (g f : String)
  /-- ラムダを入れた変数への、別のラムダの代入（キャプチャ付きクロージャのエラーを `diagnose` で求めるために置く。代入した後の値は、この定義では扱わない） -/
  | rebind (f : String) (params : List String) (body : List Stmt)
  | assign (x : String) (e : Expr)
  /-- `*p = e;` -/
  | store (p e : Expr)
  /-- 式の値を1行に出力する -/
  | say (e : Expr)
  /-- 式を評価して、値を捨てる（戻り値の無いラムダの呼び出し） -/
  | invoke (e : Expr)
  /-- `if (a < b) { yes } else { no }` -/
  | branch (a b : Expr) (yes no : List Stmt)
  | ret (e : Expr)

end

instance : Inhabited Expr := ⟨.lit 0⟩
instance : Inhabited Stmt := ⟨.ret (.lit 0)⟩

/-! ## キャプチャになる変数（規則1） -/

mutual

/-- 式が使う外側の名前（`own` は、ラムダ自身の仮引数とローカル変数） -/
def exprFree (own : List String) : Expr → List String
  | .lit _ => []
  | .var x => if own.contains x then [] else [x]
  | .addr x => if own.contains x then [] else [x]
  | .deref p => exprFree own p
  | .bin _ a b => exprFree own a ++ exprFree own b
  | .call f args => (if own.contains f then [] else [f]) ++ argsFree own args
  | .now params body args => bodyFree (params ++ own) body ++ argsFree own args

/-- 実引数の並びが使う外側の名前 -/
def argsFree (own : List String) : List Expr → List String
  | [] => []
  | e :: es => exprFree own e ++ argsFree own es

/-- 文の並びが使う外側の名前（宣言した名前は、後の文では自分のローカル変数になる） -/
def bodyFree (own : List String) : List Stmt → List String
  | [] => []
  | .declare _ x e :: rest => exprFree own e ++ bodyFree (x :: own) rest
  | .bind f _ params body :: rest => bodyFree (params ++ own) body ++ bodyFree (f :: own) rest
  | .copy g f :: rest => (if own.contains f then [] else [f]) ++ bodyFree (g :: own) rest
  | .rebind f params body :: rest => (if own.contains f then [] else [f]) ++ bodyFree (params ++ own) body ++ bodyFree own rest
  | .assign x e :: rest => (if own.contains x then [] else [x]) ++ exprFree own e ++ bodyFree own rest
  | .store p e :: rest => exprFree own p ++ exprFree own e ++ bodyFree own rest
  | .say e :: rest => exprFree own e ++ bodyFree own rest
  | .invoke e :: rest => exprFree own e ++ bodyFree own rest
  | .branch a b yes no :: rest => exprFree own a ++ exprFree own b ++ bodyFree own yes ++ bodyFree own no ++ bodyFree own rest
  | .ret e :: rest => exprFree own e ++ bodyFree own rest

end

/-- ラムダのキャプチャ（本体で使った順。同じ名前は1回だけ） -/
def captures (params : List String) (body : List Stmt) : List String :=
  (bodyFree params body).foldl (fun acc x => if acc.contains x then acc else acc ++ [x]) []

/-! ## 評価（規則2から規則5） -/

/-- 変数の値 -/
inductive Val where
  | int (v : Int)
  /-- 変数を指すポインタ（変数の番号） -/
  | ptr (cell : Nat)
  deriving Repr, BEq, Inhabited

/-- 名前が指すもの -/
inductive Bound where
  /-- 変数（番号） -/
  | cell (i : Nat)
  /-- ラムダ（キャプチャは、呼び出すときに、宣言した場所の環境 `home` から読む） -/
  | lambda (params : List String) (body : List Stmt) (home : List (String × Bound))

/-- 環境（名前から、指すものへ。後に宣言したものが先頭になる） -/
abbrev Env := List (String × Bound)

/-- 変数の値の並びと、出力した行 -/
structure State where
  cells : List Val := []
  out : List Int := []
  deriving Repr, BEq, Inhabited

/-- `int` の範囲に収まる値だけを返す（収まらなければ、規定しない） -/
def inInt (v : Int) : Option Int := if IntTy.int.minVal ≤ v && v ≤ IntTy.int.maxVal then some v else none

/-- 整数の二項演算の値 -/
def arith (op : Op) (a b : Int) : Option Int :=
  inInt (match op with
    | .add => a + b
    | .sub => a - b
    | .mul => a * b)

/-- 変数の番号 -/
def cellOf (env : Env) (x : String) : Option Nat :=
  match env.lookup x with
  | some (.cell i) => some i
  | _ => none

/-- 新しい変数を1つ足す -/
def alloc (env : Env) (st : State) (x : String) (v : Val) : Env × State :=
  ((x, .cell st.cells.length) :: env, { st with cells := st.cells ++ [v] })

/-- 仮引数へ、実引数の値を入れる（個数が合わなければ、規定しない） -/
def passArgs (env : Env) (st : State) : List String → List Val → Option (Env × State)
  | [], [] => some (env, st)
  | x :: xs, v :: vs => let (env, st) := alloc env st x v; passArgs env st xs vs
  | _, _ => none

/--
キャプチャした名前を、外側の環境 `home` から複製する（規則2）。
変数は、今の値を新しい変数へ写し、ラムダを入れた変数は、同じラムダを指す。
-/
def capture (home : Env) (st : State) : List String → Option (Env × State)
  | [] => some ([], st)
  | x :: xs => do
    let (env, st) ← capture home st xs
    match ← home.lookup x with
    | .cell i => some (alloc env st x (← st.cells[i]?))
    | b => some ((x, b) :: env, st)

mutual

/-- 式の値と、評価した後の状態（`fuel` は、入れ子の深さの上限） -/
def eval (fuel : Nat) (env : Env) (st : State) (e : Expr) : Option (Val × State) :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    match e with
    | .lit v => (inInt v).map fun v => (.int v, st)
    | .var x => do some (← st.cells[← cellOf env x]?, st)
    | .addr x => do some (.ptr (← cellOf env x), st)
    | .deref p => do
      match ← eval fuel env st p with
      | (.ptr i, st) => some (← st.cells[i]?, st)
      | _ => none
    | .bin op a b => do
      match ← eval fuel env st a with
      | (.int x, st) =>
        match ← eval fuel env st b with
        | (.int y, st) => some (.int (← arith op x y), st)
        | _ => none
      | _ => none
    | .call f args => do
      match ← env.lookup f with
      | .lambda params body home =>
        let (vs, st) ← evalArgs fuel env st args
        let (r, st) ← enter fuel home params body vs st
        some (← r, st)
      | _ => none
    | .now params body args => do
      let (vs, st) ← evalArgs fuel env st args
      let (r, st) ← enter fuel env params body vs st
      some (← r, st)

/-- 実引数の値の並び -/
def evalArgs (fuel : Nat) (env : Env) (st : State) (args : List Expr) : Option (List Val × State) :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    match args with
    | [] => some ([], st)
    | e :: es => do
      let (v, st) ← eval fuel env st e
      let (vs, st) ← evalArgs fuel env st es
      some (v :: vs, st)

/-- ラムダの呼び出し（キャプチャを複製し、仮引数へ値を入れて、本体を実行する。規則2と規則3） -/
def enter (fuel : Nat) (home : Env) (params : List String) (body : List Stmt) (args : List Val) (st : State) : Option (Option Val × State) :=
  match fuel with
  | 0 => none
  | fuel + 1 => do
    let (env, st) ← capture home st (captures params body)
    let (env, st) ← passArgs env st params args
    exec fuel env st body

/-- 文の並びの実行（`return` した値と、実行した後の状態） -/
def exec (fuel : Nat) (env : Env) (st : State) (body : List Stmt) : Option (Option Val × State) :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    match body with
    | [] => some (none, st)
    | s :: rest =>
      match s with
      | .declare _ x e => do
        let (v, st) ← eval fuel env st e
        let (env, st) := alloc env st x v
        exec fuel env st rest
      | .bind f _ params body => exec fuel ((f, .lambda params body env) :: env) st rest
      | .copy g f => do exec fuel ((g, ← env.lookup f) :: env) st rest
      | .rebind _ _ _ => none
      | .assign x e => do
        let (v, st) ← eval fuel env st e
        let i ← cellOf env x
        exec fuel env { st with cells := st.cells.set i v } rest
      | .store p e => do
        match ← eval fuel env st p with
        | (.ptr i, st) =>
          let (v, st) ← eval fuel env st e
          exec fuel env { st with cells := st.cells.set i v } rest
        | _ => none
      | .say e => do
        match ← eval fuel env st e with
        | (.int v, st) => exec fuel env { st with out := st.out ++ [v] } rest
        | _ => none
      -- 値を捨てる呼び出しだけは、`return` の無い経路で終わってよい
      | .invoke (.call f args) => do
        match ← env.lookup f with
        | .lambda params body home =>
          let (vs, st) ← evalArgs fuel env st args
          let (_, st) ← enter fuel home params body vs st
          exec fuel env st rest
        | _ => none
      | .invoke (.now params body args) => do
        let (vs, st) ← evalArgs fuel env st args
        let (_, st) ← enter fuel env params body vs st
        exec fuel env st rest
      | .invoke e => do
        let (_, st) ← eval fuel env st e
        exec fuel env st rest
      | .branch a b yes no => do
        match ← eval fuel env st a with
        | (.int x, st) =>
          match ← eval fuel env st b with
          | (.int y, st) =>
            match ← exec fuel env st (if x < y then yes else no) with
            | (some v, st) => some (some v, st)
            | (none, st) => exec fuel env st rest
          | _ => none
        | _ => none
      | .ret e => do
        let (v, st) ← eval fuel env st e
        some (some v, st)

end

/-- 関数の本体を実行したときに、出力する値の並び（`pre` は、関数の仮引数とグローバル変数の値。値を規定しない動作があれば `none`） -/
def output (pre : List (String × Int)) (body : List Stmt) : Option (List Int) :=
  let (env, st) := pre.foldl (init := (([] : Env), ({} : State))) fun (env, st) (x, v) => alloc env st x (.int v)
  (exec 200 env st body).map (·.2.out)

/-! ## 拒否される形 -/

/-- チュートリアルが文面を書いているコンパイルエラー -/
inductive Reject where
  /-- キャプチャした変数への代入 -/
  | assignsCapture (x : String)
  /-- 外側で見えている変数と同じ名前の、仮引数やローカル変数 -/
  | redeclares (x : String)
  /-- キャプチャ付きクロージャを入れた変数の、別のラムダによるキャプチャ -/
  | capturesClosure (g : String)
  /-- キャプチャ付きクロージャを入れた変数への再代入 -/
  | rebinds (f : String)
  deriving Repr, BEq, Inhabited

/-- エラーの文面（チュートリアルの例の注釈に書かれた部分） -/
def Reject.message : Reject → String
  | .assignsCapture x => s!"Cannot assign to captured variable '{x}' inside a closure"
  | .redeclares x => s!"Variable '{x}' is already declared in an enclosing scope"
  | .capturesClosure g => s!"Cannot capture the capturing closure '{g}' in another lambda"
  | .rebinds f => s!"Cannot reassign variable '{f}' that holds a capturing closure"

/-- 検査中の関数か、ラムダの本体 -/
structure Scope where
  /-- ラムダ自身の仮引数とローカル変数 -/
  own : List String
  /-- 外側で見えている名前 -/
  outer : List String := []
  /-- キャプチャ付きクロージャを入れた変数 -/
  closures : List String := []

/-- 名前の宣言が、外側で見えている名前と重なるかどうか -/
def Scope.taken (s : Scope) (xs : List String) : List Reject := (xs.filter s.outer.contains).map .redeclares

/-- 名前を1つ足す -/
def Scope.add (s : Scope) (x : String) (closure : Bool := false) : Scope :=
  { s with own := x :: s.own, closures := if closure then x :: s.closures else s.closures }

/-- ラムダの本体の中 -/
def Scope.inside (s : Scope) (params : List String) : Scope :=
  { own := params, outer := s.own ++ s.outer, closures := s.closures }

/-- ラムダの仮引数とキャプチャのエラー -/
def Scope.lambda (s : Scope) (params : List String) (body : List Stmt) : List Reject :=
  (s.inside params).taken params ++ ((captures params body).filter s.closures.contains).map .capturesClosure

mutual

/-- 式の中のラムダのエラー -/
def exprRejects (s : Scope) : Expr → List Reject
  | .lit _ | .var _ | .addr _ => []
  | .deref p => exprRejects s p
  | .bin _ a b => exprRejects s a ++ exprRejects s b
  | .call _ args => argsRejects s args
  | .now params body args => s.lambda params body ++ rejects (s.inside params) body ++ argsRejects s args

/-- 実引数の並びのエラー -/
def argsRejects (s : Scope) : List Expr → List Reject
  | [] => []
  | e :: es => exprRejects s e ++ argsRejects s es

/-- 文の並びのエラー（書いた順） -/
def rejects (s : Scope) : List Stmt → List Reject
  | [] => []
  | .declare _ x e :: rest => s.taken [x] ++ exprRejects s e ++ rejects (s.add x) rest
  | .bind f _ params body :: rest =>
    s.taken [f] ++ s.lambda params body ++ rejects (s.inside params) body ++ rejects (s.add f (!(captures params body).isEmpty)) rest
  | .copy g f :: rest => s.taken [g] ++ rejects (s.add g (s.closures.contains f)) rest
  | .rebind f params body :: rest =>
    (if s.closures.contains f then [.rebinds f] else []) ++ s.lambda params body ++ rejects (s.inside params) body ++ rejects s rest
  | .assign x e :: rest => (if s.outer.contains x then [.assignsCapture x] else []) ++ exprRejects s e ++ rejects s rest
  | .store p e :: rest => exprRejects s p ++ exprRejects s e ++ rejects s rest
  | .say e :: rest | .invoke e :: rest | .ret e :: rest => exprRejects s e ++ rejects s rest
  | .branch a b yes no :: rest => exprRejects s a ++ exprRejects s b ++ rejects s yes ++ rejects s no ++ rejects s rest

end

/-- 関数の本体のエラー（`pre` は、関数の仮引数とグローバル変数の名前） -/
def diagnose (pre : List String) (body : List Stmt) : List Reject := rejects { own := pre } body

end CmVerify.Spec.Closure
