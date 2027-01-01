/-!
# 制御の流れの意味論

`int` の変数だけを持つ小さい言語の構文と、関数を呼び出したときに標準出力へ出る行と戻り値を求める評価器を置く。
制御の流れの検証項目は、この言語でプログラムを書き、期待値を評価器で求める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/basics/control-flow.md`
  - 「if文」、「三項演算子」、「while文」、「for文」、「switch文」、「break/continue」の説明と、例の出力
  - 「switch文」: 「自動的にbreak（フォールスルーなし）」、`else` は「デフォルトケース」、範囲は `(1 <= x <= 5) || x == 10 || (20 <= x <= 30)` の形で両端を含む
  - 「範囲ベースfor（for-in）」: 反復対象の式は「ループの開始時に1回だけ評価されます」
- `docs/design/CANONICAL_SPEC.md`
  - 10.5節: `defer` は「宣言されたブロックの退出時に実行」し、同じブロックの中では「登録の逆順（LIFO）」、早期の脱出では「内側のスコープから順に」実行する
  - 10.13節: `return` を実行せずに関数の末尾へ到達したときの戻り値は、整数では `0` になる
  - 10.15節: `match` のアームは「記述順に評価し、最初に一致したアームを選ぶ」（「文形式と式形式で共通」）、ガードが偽なら「次のアームへ進む」
- `docs/tutorials/ja/advanced/match.md` の「戻り値を返す（式形式）」: `match` の判別式は「1回だけ評価される」
- `docs/tutorials/ja/types/enums.md` の「?演算子（エラー伝播）」
  - `expr?` は、`Ok` か `Some` なら中の値になり、`Err` か `None` なら「現在の関数からそのまま早期return」する
  - この早期の `return` でも、「通常の `return` と同じ順序で」`defer` を実行する
- `docs/tutorials/ja/advanced/must.md`: `must { … }` の中の文は、最適化で削除されない（出力と値は、波括弧だけのブロックと同じである）
- `docs/architecture/codegen/operators/comparison-logical.md` の「短絡評価 `&&` `||`」: 左辺だけで値が決まるときは、右辺を評価しない
- `docs/architecture/codegen/control-flow/return-defer-must.md` の「defer: 逆順インライン展開」: 「戻り値式（`x * 2`）の評価はdefer展開より前に行われる」
- `docs/architecture/codegen/operators/arithmetic.md` と、`docs/design/CANONICAL_SPEC.md` の10.10節: 符号付きの `%` は `srem` で、余りの符号は被除数と同じになる（最小値を `-1` で割った余りは `0`）

次の場合は、結果を定めた文書が無いので、評価できないもの（`none`）とする。

- `int` の範囲を外れる `+`、`-`、`*`
- 部分式の評価の順序によって、結果が変わりうる式（実引数、二項演算の左右、複合代入の左辺と右辺）
  - 呼び出しを含む部分式か、グローバル変数を読む部分式が2つ以上あり、どちらかが呼び出しを含めば、実際には結果が変わらない式も、評価できないものにする（再帰の関数では、途中の値を変数へ取り出す）
- `switch` の `case` の中の `break`（`switch` とループのどちらを抜けるかを定めた文書が無い）
- `defer` の本体から、`return`、`break`、`continue`、`?` で抜ける形
- `Option` か `Result` を返す関数が、`return` を実行せずに末尾へ到達する形（10.13節は、enumの値を挙げていない）

次の形は、文書が書けないと定めているので、評価できないものとする。

- 見えているローカル変数と同じ名前の宣言（10.14節）
- `?` を、`Option` と `Result` の違う型の関数の中で使う形（`enums.md` の「Resultの`?`はResultを返す関数の中で、Optionの`?`はOptionを返す関数の中でのみ使用できます」）
- 式形式の `match` のアームの値の中に、判別式が呼び出しを含む式形式の `match` を置く形（`match.md` の「そのscrutineeに関数呼び出しを書くことはできない」）

式の型は調べない（`int` の式を条件に書いたプログラムなどは、検査がコンパイルエラーになって分かる）。

仕様に明記が無く、次のように決めた（人が確認する点）。

- `defer` の本体の変数は、登録したときではなく、実行したときの値を読む（10.5節は、`move` の後に実行される `defer` が「move済みの値を使うことになる」と説明している）
- `for` の条件を省くと、条件はいつも真である（チュートリアルの「C風のforループ」という見出しから、Cと同じに決めた）
-/

namespace CmVerify.Spec.Flow

/-- 二項演算 -/
inductive Op where
  | add
  | sub
  | mul
  | mod
  | eq
  | ne
  | lt
  | le
  | gt
  | ge
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 値のパターン -/
inductive Pat where
  | one (n : Int)
  /-- 両端を含む範囲 `lo...hi` -/
  | range (lo hi : Int)
  deriving Repr, BEq, Inhabited

/-- `match` のアームのパターン -/
inductive Head where
  /-- `_` -/
  | any
  /-- 変数束縛 -/
  | bind (x : String)
  /-- 値のパターンを `|` で並べたもの -/
  | pats (ps : List Pat)
  deriving Repr, BEq, Inhabited

/-- 式（`bool` の値は、偽を `0`、真を `1` で表す） -/
inductive Expr where
  | lit (n : Int)
  /-- `true` か `false` -/
  | bool (b : Bool)
  | var (x : String)
  | bin (o : Op) (a b : Expr)
  | not (a : Expr)
  | and (a b : Expr)
  | or (a b : Expr)
  /-- 三項演算子 `c ? a : b` -/
  | cond (c a b : Expr)
  | call (f : String) (args : List Expr)
  /-- `f(args)?`（`f` は、`Option` か `Result` を返す関数） -/
  | attempt (f : String) (args : List Expr)
  /-- 式形式の `match`（アームは、パターン、ガード、値の組） -/
  | select (e : Expr) (arms : List (Head × Option Expr × Expr))
  deriving Repr, Inhabited

/-- `for-in` の反復の対象の書き方（どの書き方でも、値の並びは同じである） -/
inductive Form where
  /-- その場に書いた配列リテラル -/
  | literal
  /-- 固定長の配列の変数 -/
  | array
  /-- スライスの変数 -/
  | slice
  /-- スライスを返す関数の呼び出し -/
  | made
  /-- `std::iter` の `range` の呼び出し -/
  | range
  /-- `iter()` を持つ構造体の値 -/
  | iterator
  deriving Repr, BEq, DecidableEq, Inhabited

/-- `for-in` で反復する値の並び -/
inductive Items where
  /-- 書いた値の並び -/
  | these (form : Form) (xs : List Int)
  /-- `0` から `e - 1` までの整数（`e` は、反復を始める前に1回だけ評価する） -/
  | upto (form : Form) (e : Expr)
  deriving Repr, Inhabited

/-- 文 -/
inductive Stmt where
  /-- `println("text");` -/
  | mark (text : String)
  /-- `println("text {e}");` -/
  | print (text : String) (e : Expr)
  /-- `int x = e;` -/
  | decl (x : String) (e : Expr)
  /-- `x = e;` -/
  | set (x : String) (e : Expr)
  /-- `x += e;` など（`o` は `add`、`sub`、`mul`、`mod`） -/
  | update (x : String) (o : Op) (e : Expr)
  /-- `x++;`（`up` が偽なら `x--;`） -/
  | step (x : String) (up : Bool)
  /-- 値を使わない式の文 `e;` -/
  | eval (e : Expr)
  /-- `if (…) { … } else if (…) { … } else { … }` -/
  | branch (arms : List (Expr × List Stmt)) (other : Option (List Stmt))
  | whileLoop (c : Expr) (body : List Stmt)
  /-- `for (int x = e; c; next) { … }`（初期化、条件、更新は、それぞれ省ける） -/
  | forLoop (init : Option (String × Expr)) (c : Option Expr) (next : Option Stmt) (body : List Stmt)
  /-- `for (int x in 並び) { … }` -/
  | forIn (x : String) (items : Items) (body : List Stmt)
  | switchOn (e : Expr) (arms : List (List Pat × List Stmt)) (other : Option (List Stmt))
  /-- アームは、パターン、ガード、本体の組 -/
  | matchOn (e : Expr) (arms : List (Head × Option Expr × List Stmt))
  | brk
  | cont
  /-- `return e;`（`Option` を返す関数では `Option::Some(e)`、`Result` を返す関数では `Result::Ok(e)` を返す） -/
  | ret (e : Option Expr)
  /-- `return Result::Err(e);` か `return Option::None;`（`Option` を返す関数では、`e` を使わない） -/
  | fail (e : Expr)
  | defer (s : Stmt)
  | block (body : List Stmt)
  /-- `must { … }` -/
  | must (body : List Stmt)
  deriving Repr, Inhabited

/-- 関数の戻り値の型 -/
inductive Kind where
  | int
  | void
  /-- `Option<int>` -/
  | option
  /-- `Result<int, int>` -/
  | result
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 関数の定義（仮引数は全て `int`） -/
structure Fn where
  name : String
  params : List String
  body : List Stmt
  kind : Kind := .int
  deriving Repr, Inhabited

/-! ## 評価 -/

/-- 評価の途中の状態 -/
structure St where
  /-- 見えているローカル変数（内側のブロックのものが先頭） -/
  vars : List (String × Int) := []
  globals : List (String × Int) := []
  /-- 実行している関数の戻り値の型 -/
  kind : Kind := .int
  /-- 標準出力の行（新しい行が先頭） -/
  out : List String := []
  deriving Repr, Inhabited

/-- 状態を持ち、評価できない場合に `none` になる計算（例外は、`?` による早期の `return` と、`Err` の中の値を表す） -/
abbrev M := ExceptT Int (StateT St Option)

/-- 評価できない -/
def stuck : M α := ExceptT.lift (StateT.lift none)

/-- 条件が成り立たなければ、評価できない -/
def require (b : Bool) : M Unit := if b then pure () else stuck

/-- 文の実行の終わり方 -/
inductive Exit where
  /-- 次の文へ進む -/
  | next
  | brk
  | cont
  | ret (v : Option Int)
  /-- `Err` か `None` を返す -/
  | fail (v : Int)
  deriving Repr, BEq, Inhabited

/-- 関数の呼び出しの結果 -/
inductive Outcome where
  /-- 戻り値が無い -/
  | unit
  /-- 値（`Some` と `Ok` の中の値を含む） -/
  | value (v : Int)
  /-- `Err` の中の値（`None` では `0`） -/
  | fail (v : Int)
  deriving Repr, BEq, Inhabited

/-- `int` の範囲に入る値だけを返す -/
def inInt (n : Int) : M Int := if -2147483648 ≤ n && n ≤ 2147483647 then pure n else stuck

/-- 真偽を `0` と `1` で表す -/
def ofBool (b : Bool) : Int := if b then 1 else 0

/-- 二項演算の値（`mod` は、余りの符号が被除数と同じになる。0で割る形は評価できない） -/
def Op.apply (o : Op) (a b : Int) : M Int :=
  match o with
  | .add => inInt (a + b)
  | .sub => inInt (a - b)
  | .mul => inInt (a * b)
  | .mod => if b == 0 then stuck else pure (a.tmod b)
  | .eq => pure (ofBool (a == b))
  | .ne => pure (ofBool (a != b))
  | .lt => pure (ofBool (a < b))
  | .le => pure (ofBool (a ≤ b))
  | .gt => pure (ofBool (a > b))
  | .ge => pure (ofBool (a ≥ b))

/-- パターンが値に一致するかどうか -/
def Pat.hit (p : Pat) (v : Int) : Bool :=
  match p with
  | .one n => v == n
  | .range lo hi => lo ≤ v && v ≤ hi

/-- 呼び出しを含まない式かどうか（式形式の `match` は、含むものとして扱う） -/
def Expr.quiet : Expr → Bool
  | .lit _ | .bool _ | .var _ => true
  | .bin _ a b | .and a b | .or a b => a.quiet && b.quiet
  | .not a => a.quiet
  | .cond c a b => c.quiet && a.quiet && b.quiet
  | .call _ _ | .attempt _ _ | .select _ _ => false

mutual

/-- 判別式が呼び出しを含む式形式の `match` が、式の中にあるかどうか -/
def Expr.selectsCall : Expr → Bool
  | .lit _ | .bool _ | .var _ => false
  | .bin _ a b | .and a b | .or a b => a.selectsCall || b.selectsCall
  | .not a => a.selectsCall
  | .cond c a b => c.selectsCall || a.selectsCall || b.selectsCall
  | .call _ args | .attempt _ args => listSelectsCall args
  | .select e arms => !e.quiet || armsSelectCall arms

/-- 式の並びの中にあるかどうか -/
def listSelectsCall : List Expr → Bool
  | [] => false
  | e :: es => e.selectsCall || listSelectsCall es

/-- アームの値とガードの中にあるかどうか -/
def armsSelectCall : List (Head × Option Expr × Expr) → Bool
  | [] => false
  | (_, some g, e) :: rest => g.selectsCall || e.selectsCall || armsSelectCall rest
  | (_, none, e) :: rest => e.selectsCall || armsSelectCall rest

end

/-- `for` の更新に書ける文かどうか -/
def Stmt.simple : Stmt → Bool
  | .set _ _ | .update _ _ _ | .step _ _ | .eval _ => true
  | _ => false

/-- 他の部分式を先に評価しても、値が変わらない式かどうか（呼び出しを含まず、グローバル変数を読まない） -/
def Expr.steady (globals : List String) : Expr → Bool
  | .lit _ | .bool _ => true
  | .var x => !globals.contains x
  | .bin _ a b | .and a b | .or a b => a.steady globals && b.steady globals
  | .not a => a.steady globals
  | .cond c a b => c.steady globals && a.steady globals && b.steady globals
  | .call _ _ | .attempt _ _ | .select _ _ => false

/-- 並んだ部分式の値が、評価の順序によらずに決まることを確かめる -/
def ordered (es : List Expr) : M Unit := do
  let gs := (← get).globals.map (·.1)
  require (es.all Expr.quiet || (es.filter (!·.steady gs)).length ≤ 1)

/-- 1行を出力する -/
def emit (line : String) : M Unit := modify fun s => { s with out := line :: s.out }

/-- 変数の値 -/
def readVar (x : String) : M Int := do
  let s ← get
  match s.vars.lookup x, s.globals.lookup x with
  | some v, _ => pure v
  | none, some v => pure v
  | none, none => stuck

/-- 変数へ代入する -/
def writeVar (x : String) (v : Int) : M Unit := do
  let s ← get
  let put := fun (vs : List (String × Int)) => vs.map fun (y, w) => if y == x then (y, v) else (y, w)
  if (s.vars.lookup x).isSome then set { s with vars := put s.vars }
  else if (s.globals.lookup x).isSome then set { s with globals := put s.globals }
  else stuck

/-- 計算の後で、その間に宣言したローカル変数を捨てる（`?` で抜けるときも捨てる） -/
def inScope (act : M α) : M α := do
  let depth := (← get).vars.length
  let r ← tryCatch (Except.ok <$> act) (fun v => pure (Except.error v))
  modify fun s => { s with vars := s.vars.drop (s.vars.length - depth) }
  match r with
  | .ok a => pure a
  | .error v => throw v

/-- ローカル変数を宣言する（同じ名前のローカル変数が見えていれば、評価できない） -/
def declare (x : String) (v : Int) : M Unit := do
  require ((← get).vars.lookup x).isNone
  modify fun s => { s with vars := (x, v) :: s.vars }

mutual

/-- 式の値（値を決めるのに要らない側は評価しない） -/
def eval (fns : List Fn) : Nat → Expr → M Int
  | 0, _ => stuck
  | fuel + 1, e =>
    match e with
    | .lit n => inInt n
    | .bool b => pure (ofBool b)
    | .var x => readVar x
    | .not a => do pure (1 - (← eval fns fuel a))
    | .and a b => do if (← eval fns fuel a) == 0 then pure 0 else eval fns fuel b
    | .or a b => do if (← eval fns fuel a) != 0 then pure 1 else eval fns fuel b
    | .cond c a b => do if (← eval fns fuel c) != 0 then eval fns fuel a else eval fns fuel b
    | .bin o a b => do
      ordered [a, b]
      let x ← eval fns fuel a
      let y ← eval fns fuel b
      o.apply x y
    | .call f args => do
      ordered args
      let vs ← evalAll fns fuel args
      let some fn := fns.find? (·.name == f) | stuck
      require (fn.kind == .int)
      let .value v ← invoke fns fuel fn vs | stuck
      pure v
    | .attempt f args => do
      ordered args
      let vs ← evalAll fns fuel args
      let some fn := fns.find? (·.name == f) | stuck
      require ((fn.kind == .option || fn.kind == .result) && fn.kind == (← get).kind)
      match ← invoke fns fuel fn vs with
      | .value v => pure v
      | .fail v => throw v
      | .unit => stuck
    | .select e arms => do
      require (arms.all fun (_, _, value) => !value.selectsCall)
      evalArms fns fuel (← eval fns fuel e) arms

/-- 式形式の `match` の、選ばれたアームの値 -/
def evalArms (fns : List Fn) : Nat → Int → List (Head × Option Expr × Expr) → M Int
  | 0, _, _ => stuck
  | _ + 1, _, [] => stuck
  | fuel + 1, v, (head, guarded, e) :: rest => do
    let hit := match head with
      | .any | .bind _ => true
      | .pats ps => ps.any (·.hit v)
    if !hit then evalArms fns fuel v rest
    else
      let chosen ← inScope do
        if let .bind x := head then declare x v
        match guarded with
        | some g => if (← eval fns fuel g) == 0 then pure none else some <$> eval fns fuel e
        | none => some <$> eval fns fuel e
      match chosen with
      | some r => pure r
      | none => evalArms fns fuel v rest

/-- 式の並びの値 -/
def evalAll (fns : List Fn) : Nat → List Expr → M (List Int)
  | 0, _ => stuck
  | _ + 1, [] => pure []
  | fuel + 1, e :: es => do
    let v ← eval fns fuel e
    pure (v :: (← evalAll fns fuel es))

/-- 関数を呼び出す -/
def invoke (fns : List Fn) : Nat → Fn → List Int → M Outcome
  | 0, _, _ => stuck
  | fuel + 1, fn, args => do
    require (fn.params.length == args.length)
    let caller ← get
    modify fun s => { s with vars := fn.params.zip args, kind := fn.kind }
    let exit ← execBlock fns fuel fn.body
    modify fun s => { s with vars := caller.vars, kind := caller.kind }
    match exit, fn.kind with
    | .ret (some v), .int | .ret (some v), .option | .ret (some v), .result => pure (.value v)
    | .next, .int => pure (.value 0)
    | .ret none, .void | .next, .void => pure .unit
    | .fail _, .option => pure (.fail 0)
    | .fail v, .result => pure (.fail v)
    | _, _ => stuck

/-- ブロックを実行する（どの終わり方でも、登録した `defer` を実行してから、ブロックの中の変数を捨てる） -/
def execBlock (fns : List Fn) : Nat → List Stmt → M Exit
  | 0, _ => stuck
  | fuel + 1, body => inScope do
    let (exit, pending) ← execList fns fuel body []
    runPending fns fuel pending
    pure exit

/-- 文を順に実行し、終わり方と、登録した `defer`（後に登録したものが先頭）を返す（`?` で抜けた文は、`Err` か `None` を返して終わる） -/
def execList (fns : List Fn) : Nat → List Stmt → List Stmt → M (Exit × List Stmt)
  | 0, _, _ => stuck
  | _ + 1, [], pending => pure (.next, pending)
  | fuel + 1, s :: rest, pending =>
    match s with
    | .defer d => execList fns fuel rest (d :: pending)
    | _ => do
      match ← tryCatch (exec fns fuel s) (fun v => pure (.fail v)) with
      | .next => execList fns fuel rest pending
      | exit => pure (exit, pending)

/-- 登録した `defer` を順に実行する -/
def runPending (fns : List Fn) : Nat → List Stmt → M Unit
  | 0, _ => stuck
  | _ + 1, [] => pure ()
  | fuel + 1, d :: ds => do
    require ((← tryCatch (exec fns fuel d) (fun _ => stuck)) == .next)
    runPending fns fuel ds

/-- 条件が真の最初の枝を実行する -/
def execArms (fns : List Fn) : Nat → List (Expr × List Stmt) → Option (List Stmt) → M Exit
  | 0, _, _ => stuck
  | fuel + 1, (c, body) :: rest, other => do
    if (← eval fns fuel c) != 0 then execBlock fns fuel body else execArms fns fuel rest other
  | fuel + 1, [], some body => execBlock fns fuel body
  | _ + 1, [], none => pure .next

/-- パターンが一致し、ガードが真の、最初のアームを実行する（どのアームも選ばれない `match` は、網羅していないので扱わない） -/
def execMatch (fns : List Fn) : Nat → Int → List (Head × Option Expr × List Stmt) → M Exit
  | 0, _, _ => stuck
  | _ + 1, _, [] => stuck
  | fuel + 1, v, (head, guarded, body) :: rest => do
    let hit := match head with
      | .any | .bind _ => true
      | .pats ps => ps.any (·.hit v)
    if !hit then execMatch fns fuel v rest
    else
      let chosen ← inScope do
        if let .bind x := head then declare x v
        match guarded with
        | some g =>
          if (← eval fns fuel g) == 0 then pure none else some <$> execBlock fns fuel body
        | none => some <$> execBlock fns fuel body
      match chosen with
      | some exit => pure exit
      | none => execMatch fns fuel v rest

/-- 条件が真の間、本体と `next` を繰り返す -/
def repeatLoop (fns : List Fn) : Nat → Expr → Option Stmt → List Stmt → M Exit
  | 0, _, _, _ => stuck
  | fuel + 1, c, next, body => do
    if (← eval fns fuel c) == 0 then return .next
    match ← execBlock fns fuel body with
    | .brk => pure .next
    | .next | .cont =>
      if let some s := next then require ((← exec fns fuel s) == .next)
      repeatLoop fns fuel c next body
    | exit => pure exit

/-- 要素を1つずつ `x` に入れて、本体を繰り返す -/
def repeatIn (fns : List Fn) : Nat → String → List Int → List Stmt → M Exit
  | 0, _, _, _ => stuck
  | _ + 1, _, [], _ => pure .next
  | fuel + 1, x, v :: vs, body => do
    let exit ← inScope do
      declare x v
      execBlock fns fuel body
    match exit with
    | .brk => pure .next
    | .next | .cont => repeatIn fns fuel x vs body
    | exit => pure exit

/-- 1つの文を実行する（`defer` は `execList` が登録する） -/
def exec (fns : List Fn) : Nat → Stmt → M Exit
  | 0, _ => stuck
  | fuel + 1, s =>
    match s with
    | .mark text => do emit text; pure .next
    | .print text e => do
      let v ← eval fns fuel e
      emit s!"{text} {v}"
      pure .next
    | .decl x e => do
      declare x (← eval fns fuel e)
      pure .next
    | .set x e => do
      writeVar x (← eval fns fuel e)
      pure .next
    | .update x o e => do
      ordered [.var x, e]
      let old ← readVar x
      writeVar x (← o.apply old (← eval fns fuel e))
      pure .next
    | .step x up => do
      writeVar x (← inInt ((← readVar x) + (if up then 1 else -1)))
      pure .next
    | .eval e => do
      match e with
      | .call f args =>
        ordered args
        let vs ← evalAll fns fuel args
        let some fn := fns.find? (·.name == f) | stuck
        let _ ← invoke fns fuel fn vs
      | _ => let _ ← eval fns fuel e
      pure .next
    | .branch arms other => execArms fns fuel arms other
    | .whileLoop c body => repeatLoop fns fuel c none body
    | .forLoop init c next body => inScope do
      require (next.all Stmt.simple)
      if let some (x, e) := init then declare x (← eval fns fuel e)
      repeatLoop fns fuel (c.getD (.bool true)) next body
    | .forIn x items body => do
      let xs ← match items with
        | .these _ xs => pure xs
        | .upto _ e => do pure ((List.range (← eval fns fuel e).toNat).map Int.ofNat)
      repeatIn fns fuel x xs body
    | .switchOn e arms other => do
      let v ← eval fns fuel e
      let body := match arms.find? fun (ps, _) => ps.any (·.hit v) with
        | some (_, body) => some body
        | none => other
      match body with
      | none => pure .next
      | some body =>
        let exit ← execBlock fns fuel body
        require (exit != .brk)
        pure exit
    | .matchOn e arms => do execMatch fns fuel (← eval fns fuel e) arms
    | .brk => pure .brk
    | .cont => pure .cont
    | .ret (some e) => do pure (.ret (some (← eval fns fuel e)))
    | .ret none => pure (.ret none)
    | .fail e => do
      -- `Option::None` は、`e` を書かない
      if (← get).kind == .option then pure (.fail 0) else pure (.fail (← eval fns fuel e))
    | .defer _ => stuck
    | .block body | .must body => execBlock fns fuel body

end

/-- 呼び出しの結果 -/
structure Result where
  /-- 標準出力の行 -/
  lines : List String
  outcome : Outcome
  /-- 呼び出しの後のグローバル変数 -/
  globals : List (String × Int)
  deriving Repr, BEq, Inhabited

/-- 戻り値（`Some` と `Ok` の中の値を含む。値を返さなければ `none`） -/
def Result.value (r : Result) : Option Int :=
  match r.outcome with
  | .value v => some v
  | _ => none

/-- 関数 `f` を1回呼び出した結果（評価できなければ `none`。`fuel` は、入れ子と反復の深さの上限） -/
def run (fns : List Fn) (globals : List (String × Int)) (f : String) (args : List Int) (fuel : Nat := 4000) : Option Result := do
  let fn ← fns.find? (·.name == f)
  let (outcome, s) ← (invoke fns fuel fn args).run.run { globals }
  match outcome with
  | .ok outcome => pure { lines := s.out.reverse, outcome, globals := s.globals }
  | .error _ => none

end CmVerify.Spec.Flow
