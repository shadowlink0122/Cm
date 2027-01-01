import CmVerify.Witness

/-!
# デストラクタを持つ値の破棄の意味論

デストラクタを持つ値の宣言、代入、`move`、一時の値、制御の流れだけを持つ小さい言語の構文と、関数を呼び出したときに標準出力へ出る行を求める評価器を置く。
デストラクタは、値の番号（`id`）を付けた1行を出すものとし、どの値が、いつ、何回破棄されたかを、行の並びで表す。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.5節（`defer` のスコープと、「デストラクタの実行順と破棄の時点」）
  1. スコープの中の変数は、`defer` の実行の後に、宣言の逆順で破棄する
  2. `for` の初期化の宣言の変数は、ループを抜けた時点で破棄する
  3. 構造体は、フィールドを宣言の逆順に破棄する（明示のデストラクタを持つ構造体は、その本体を実行した後に、フィールドを破棄する）
  4. 固定長配列は、末尾の要素から破棄し、ペイロード付きenumは、保持しているバリアントのペイロードを破棄する
  5. 代入は、右辺を評価した後、書き込みの前に、代入先の旧い値を破棄する
  6. 初期化子の無い変数とフィールドが持つゼロ値も、1つの値として破棄する
  7. 一時の値は、文の終わり（条件の式では分岐の前、`return` の式では戻り値が決まった後）に、作られた逆順で破棄する
- `docs/tutorials/ja/types/ownership.md`
  - 「デストラクタ持ち構造体の暗黙コピー診断」: `move` した変数のデストラクタは実行されなくなり、`move` を付けない複製では、両方の値のデストラクタが実行される
  - 「move引数のcallee所有」: 値渡しの引数へ `move` で渡した値は、呼び出し先を抜けるときに破棄する
  - 「moveで取り出した場所とmatchの束縛」: フィールドや固定長配列の要素から `move` で取り出した場所には、ゼロ値が残る
  - 「一時オブジェクトの破棄」: 変数へ束縛せずに、メソッドのレシーバとフィールドの読み出しに使った値と、式の文として捨てた値が、一時の値である
- `docs/tutorials/ja/types/enums.md` の「?演算子（エラー伝播）」: `?` による早期の `return` でも、通常の `return` と同じ順序で、`defer` とデストラクタを実行する

次の場合は、結果を定めた文書が無いので、評価できないもの（`none`）とする。

- 部分式の評価の順序によって、出力の行の順が変わりうる式（呼び出しを含む実引数か、リテラルの部分が、2つ以上あるもの）
- ペイロード付きenumのゼロ値（初期化子の無い宣言と、`move` で取り出した後の場所）

次の形は、文書が書けないと定めているので、評価できないものとする。

- `move` した後の変数の使用と、代入
- 実行を待つ `defer` が参照する変数の `move`

仕様に明記が無く、次のように決めた（人が確認する点）。

- 仮引数は、本体の変数より先に、左から順に宣言した変数として扱う（本体の変数の後に、逆順で破棄する）
- `return` の式の中の一時の値は、`defer` と変数より先に破棄する（文の終わりに破棄する、という通常の規則を、`return` の文にも当てはめた）
- 変数の一部を `move` で取り出した後も、変数の残りの部分は、その変数の持つ値である（変数を破棄するときに、取り出した場所のゼロ値と一緒に破棄する）
-/

namespace CmVerify.Spec.Drop

/-! ## 型と値 -/

/-- 値の型 -/
inductive Ty where
  /-- 構造体（`mark` があれば、`mark` で始まる行を出すデストラクタを持つ。`numbered` なら、先頭に番号のフィールド `id` を持ち、デストラクタの行に番号も付ける） -/
  | record (name : String) (mark : Option String) (numbered : Bool) (fields : List (String × Ty))
  /-- 固定長配列 -/
  | array (count : Nat) (elem : Ty)
  /-- ペイロード付きenum（バリアントの名前と、ペイロードの型の並び） -/
  | enum (name : String) (variants : List (String × Option Ty))
  /-- デストラクタを持たない型（Cmの型の名前と、値のリテラル） -/
  | plain (type literal : String)
  deriving Repr, BEq, Inhabited

/-- 値 -/
inductive Value where
  /-- 構造体（デストラクタが出す行の先頭の文字列、番号、フィールド） -/
  | record (mark : Option String) (id : Option Int) (fields : List Value)
  | array (items : List Value)
  /-- ペイロード付きenum（保持しているバリアントの番号と、ペイロード） -/
  | variant (index : Nat) (payload : Option Value)
  | plain
  deriving Repr, BEq, Inhabited

mutual

/-- 番号を `n` から順に付けた、型 `t` の値と、次に使う番号（enumは、`pick` 番目のバリアントを使う） -/
def Ty.fill (pick : Nat) : Ty → Int → Value × Int
  | .record _ mark numbered fields, n =>
    let (vs, next) := fillAll pick fields (if numbered then n + 1 else n)
    (.record mark (if numbered then some n else none) vs, next)
  | .array count elem, n =>
    let (vs, next) := (List.range count).foldl (init := (([] : List Value), n)) fun (vs, n) _ =>
      let (v, next) := elem.fill pick n
      (vs ++ [v], next)
    (.array vs, next)
  | .enum _ variants, n =>
    let k := pick % variants.length
    let (payload, next) := fillPick pick variants k n
    (.variant k payload, next)
  | .plain .., n => (.plain, n)

/-- フィールドの値の並び -/
def fillAll (pick : Nat) : List (String × Ty) → Int → List Value × Int
  | [], n => ([], n)
  | (_, t) :: rest, n =>
    let (v, n) := t.fill pick n
    let (vs, n) := fillAll pick rest n
    (v :: vs, n)

/-- `k` 番目のバリアントのペイロード -/
def fillPick (pick : Nat) : List (String × Option Ty) → Nat → Int → Option Value × Int
  | [], _, n => (none, n)
  | (_, some t) :: _, 0, n =>
    let (v, n) := t.fill pick n
    (some v, n)
  | (_, none) :: _, 0, n => (none, n)
  | _ :: rest, k + 1, n => fillPick pick rest k n

end

/-- デストラクタを持つ部分（とenum）を `vs` から順に取って、型 `t` の値を組み立てる（過不足があれば `none`） -/
def Ty.assemble (pick : Nat) (n : Int) (vs : List Value) : Ty → Option Value
  | .record _ mark numbered fields =>
    let rec go : List (String × Ty) → List Value → Option (List Value)
      | [], [] => some []
      | (_, .plain ..) :: rest, vs => return .plain :: (← go rest vs)
      | _ :: rest, v :: vs => return v :: (← go rest vs)
      | _, _ => none
    return .record mark (if numbered then some n else none) (← go fields vs)
  | .array count _ => if vs.length == count then some (.array vs) else none
  | .enum _ variants =>
    let k := pick % variants.length
    match variants[k]?, vs with
    | some (_, some _), [v] => some (.variant k (some v))
    | some (_, none), [] => some (.variant k none)
    | _, _ => none
  | .plain .. => none

mutual

/-- 値を破棄したときに出る行（規則3と4） -/
def Value.ends : Value → List String
  | .record (some mark) id fields => (mark ++ (id.map toString).getD "") :: endsAll fields
  | .record none _ fields => endsAll fields
  | .array items => endsAll items
  | .variant _ (some v) => v.ends
  | .variant _ none | .plain => []

/-- 並んだ値を、後ろのものから破棄したときに出る行 -/
def endsAll : List Value → List String
  | [] => []
  | v :: vs => endsAll vs ++ v.ends

end

mutual

/-- 同じ型のゼロ値（ペイロード付きenumのゼロ値は、文書に無いので `none`） -/
def Value.zero : Value → Option Value
  | .record mark id fields => do return .record mark (id.map fun _ => 0) (← zeroAll fields)
  | .array items => do return .array (← zeroAll items)
  | .variant .. => none
  | .plain => some .plain

def zeroAll : List Value → Option (List Value)
  | [] => some []
  | v :: vs => do return (← v.zero) :: (← zeroAll vs)

end

/-- フィールドと要素を、順に番号で辿った場所 -/
abbrev Path := List Nat

/-- 1段だけ内側の値の並び -/
def Value.parts : Value → List Value
  | .record _ _ vs | .array vs => vs
  | .variant .. | .plain => []

/-- 場所にある値 -/
def Value.at (v : Value) : Path → Option Value
  | [] => some v
  | i :: rest => do (← v.parts[i]?).at rest

/-- 場所の値だけを置き換える -/
def Value.put (v : Value) : Path → Value → Option Value
  | [], new => some new
  | i :: rest, new => do
    let part ← (← v.parts[i]?).put rest new
    match v with
    | .record mark id vs => some (.record mark id (vs.set i part))
    | .array vs => some (.array (vs.set i part))
    | _ => none

/-- 構造体の番号 -/
def Value.number : Value → Option Int
  | .record _ id _ => id
  | _ => none

mutual

/-- 値の中の、宣言の順で最初の番号 -/
def Value.first : Value → Option Int
  | .record _ (some n) _ => some n
  | .record _ none vs | .array vs => firstAll vs
  | .variant _ (some v) => v.first
  | .variant _ none | .plain => none

def firstAll : List Value → Option Int
  | [] => none
  | v :: vs => v.first <|> firstAll vs

end

/-! ## 構文 -/

/-- 変数と、その中の場所 -/
structure Place where
  var : String
  path : Path := []
  deriving Repr, BEq, Inhabited

mutual

/-- 番号の式 -/
inductive Num where
  | lit (n : Int)
  | var (x : String)
  /-- 場所にある構造体の番号 `p.id` -/
  | id (p : Place)
  /-- 一時の値のメソッドの呼び出し `m.first()`（値の中の最初の番号を返す） -/
  | first (m : Make)
  /-- 一時の値の、場所 `path` にある構造体の番号の読み出し `m.….id` -/
  | field (m : Make) (path : Path)
  /-- `a + k` -/
  | plus (a : Num) (k : Int)

/-- デストラクタを持ちうる値を作る式 -/
inductive Make where
  /-- リテラル（番号は、宣言の順に `n`、`n + 1`、…。`n` に呼び出しを含められるのは、番号が1つの型だけである） -/
  | literal (t : Ty) (pick : Nat) (n : Num)
  | call (f : String) (args : List Arg)
  /-- `move p` -/
  | take (p : Place)
  /-- `move` を付けない `p`（複製も1つの値として破棄されるので、元の値と合わせて2回破棄される） -/
  | copy (p : Place)
  /-- デストラクタを持つ部分を、式で書いたリテラル（部分は、宣言の順に並べる。`n` は、値そのものの番号） -/
  | build (t : Ty) (pick : Nat) (n : Int) (parts : List Make)

/-- 実引数 -/
inductive Arg where
  | num (n : Num)
  | own (m : Make)

end

deriving instance Repr, Inhabited for Num, Make, Arg

/-- 条件 -/
inductive Cond where
  | bool (b : Bool)
  /-- `a < k` -/
  | less (a : Num) (k : Int)
  /-- `a == k` -/
  | same (a : Num) (k : Int)
  | not (c : Cond)
  | and (a b : Cond)
  | or (a b : Cond)
  deriving Repr, Inhabited

/-- 文 -/
inductive Stmt where
  /-- `println("text");` -/
  | say (text : String)
  /-- `println("text{n}");` -/
  | tell (text : String) (n : Num)
  /-- `int x = n;` -/
  | num (x : String) (n : Num)
  /-- `x = n;` -/
  | setNum (x : String) (n : Num)
  /-- `x += n;` -/
  | addNum (x : String) (n : Num)
  /-- `T x = m;` -/
  | bind (x : String) (t : Ty) (m : Make)
  /-- `T x;` -/
  | zero (x : String) (t : Ty)
  /-- `p = m;` -/
  | set (p : Place) (m : Make)
  /-- `p.id = n;` -/
  | setId (p : Place) (n : Num)
  /-- 値を使わない式の文 `m;` -/
  | discard (m : Make)
  /-- 値を返さない関数の呼び出し `f(args);` -/
  | call (f : String) (args : List Arg)
  /-- enumの値の `match`（ペイロードを束縛して、その最初の番号を、`text` に続けて出力する。番号が無ければ、`text` と `-` を出力する） -/
  | look (p : Place) (t : Ty) (text : String)
  | branch (c : Cond) (yes : List Stmt) (no : Option (List Stmt))
  /-- `switch (n) { case (k) { … } … else { … } }` -/
  | switchOn (n : Num) (arms : List (Int × List Stmt)) (other : List Stmt)
  /-- `match (n) { k => { … } … _ => { … } }` -/
  | matchOn (n : Num) (arms : List (Int × List Stmt)) (other : List Stmt)
  | whileLoop (c : Cond) (body : List Stmt)
  /-- `for (init; c; next) { … }` -/
  | forLoop (init : Stmt) (c : Cond) (next : Stmt) (body : List Stmt)
  /-- `for (int x in [xs]) { … }` -/
  | forIn (x : String) (xs : List Int) (body : List Stmt)
  | block (body : List Stmt)
  /-- `must { … }` -/
  | must (body : List Stmt)
  | defer (s : Stmt)
  | brk
  | cont
  /-- `return;` -/
  | ret
  /-- `return n;`（`Result` を返す関数では `return Result::Ok(n);`） -/
  | retNum (n : Num)
  /-- `return m;` -/
  | retOwn (m : Make)
  /-- `return Result::Err(n);` -/
  | fail (n : Num)
  /-- `int x = f(args)?;` -/
  | attempt (x : String) (f : String) (args : List Arg)
  deriving Repr, Inhabited

/-- 関数の戻り値の種類 -/
inductive Kind where
  | unit
  | num
  | own (t : Ty)
  /-- `Result<int, int>` -/
  | result
  deriving Repr, BEq, Inhabited

/-- 関数の定義 -/
structure Fn where
  name : String
  /-- 仮引数の名前と型（番号の仮引数は `none`） -/
  params : List (String × Option Ty) := []
  kind : Kind := .unit
  body : List Stmt
  deriving Repr, Inhabited

/-! ## 評価 -/

/-- 変数が持つもの -/
inductive Slot where
  | num (n : Int)
  | own (v : Value)
  /-- `move` した後 -/
  | gone
  deriving Repr, BEq, Inhabited

/-- 評価の途中の状態 -/
structure St where
  /-- 見えている変数（後に宣言したものが先頭） -/
  vars : List (String × Slot) := []
  /-- 実行を待つ `defer` が参照する変数 -/
  pinned : List String := []
  /-- 実行している文が作った一時の値（後に作ったものが先頭） -/
  temps : List Value := []
  /-- 標準出力の行（後に出したものが先頭） -/
  out : List String := []
  deriving Repr, Inhabited

/-- 状態を持ち、評価できない場合に `none` になる計算 -/
abbrev M := StateT St Option

/-- 評価できない -/
def stuck : M α := StateT.lift none

def require (b : Bool) : M Unit := if b then pure () else stuck

def lift (x : Option α) : M α := StateT.lift x

/-- 1行を出力する -/
def emit (line : String) : M Unit := modify fun s => { s with out := line :: s.out }

/-- 値を破棄する -/
def destroy (v : Value) : M Unit := v.ends.forM emit

/-- 変数を宣言する -/
def declare (x : String) (slot : Slot) : M Unit := do
  require ((← get).vars.lookup x).isNone
  modify fun s => { s with vars := (x, slot) :: s.vars }

/-- 変数の数が `depth` になるまで、後に宣言したものから順に破棄する（規則1） -/
def leave (depth : Nat) : M Unit := do
  let s ← get
  let inner := s.vars.take (s.vars.length - depth)
  inner.forM fun (_, slot) => match slot with
    | .own v => destroy v
    | .num _ | .gone => pure ()
  modify fun s => { s with vars := s.vars.drop (s.vars.length - depth) }

/-- 1つの文（か条件の式）を評価し、その間に作った一時の値を、作られた逆順に破棄する（規則7） -/
def whole (act : M α) : M α := do
  let outer := (← get).temps
  modify fun s => { s with temps := [] }
  let a ← act
  (← get).temps.forM destroy
  modify fun s => { s with temps := outer }
  pure a

/-- 変数の持つものを置き換える -/
def store (x : String) (slot : Slot) : M Unit :=
  modify fun s => { s with vars := s.vars.map fun (y, old) => if y == x then (y, slot) else (y, old) }

/-- 変数の持つ値 -/
def owned (x : String) : M Value := do
  match (← get).vars.lookup x with
  | some (.own v) => pure v
  | _ => stuck

/-- 番号の変数の値 -/
def numberOf (x : String) : M Int := do
  match (← get).vars.lookup x with
  | some (.num n) => pure n
  | _ => stuck

/-- 場所の旧い値を破棄してから、新しい値を書く（規則5） -/
def assign (p : Place) (new : Value) : M Unit := do
  let v ← owned p.var
  destroy (← lift (v.at p.path))
  store p.var (.own (← lift (v.put p.path new)))

/-- 場所から値を取り出す（変数の全体なら、変数は値を持たなくなる。一部なら、その場所にゼロ値が残る） -/
def take (p : Place) : M Value := do
  let s ← get
  require (!s.pinned.contains p.var)
  let v ← owned p.var
  let part ← lift (v.at p.path)
  if p.path.isEmpty then store p.var .gone
  else store p.var (.own (← lift (v.put p.path (← lift part.zero))))
  pure part

mutual

/-- 呼び出しを含む式かどうか -/
def Num.active : Num → Bool
  | .lit _ | .var _ | .id _ => false
  | .first m | .field m _ => m.active
  | .plus a _ => a.active

def Make.active : Make → Bool
  | .literal _ _ n => n.active
  | .call .. => true
  | .take _ | .copy _ => false
  | .build _ _ _ parts => activeAny parts

def activeAny : List Make → Bool
  | [] => false
  | m :: rest => m.active || activeAny rest

def Arg.active : Arg → Bool
  | .num n => n.active
  | .own m => m.active

end

mutual

/-- 式の中で使う変数 -/
def Num.uses : Num → List String
  | .lit _ => []
  | .var x => [x]
  | .id p => [p.var]
  | .first m | .field m _ => m.uses
  | .plus a _ => a.uses

def Make.uses : Make → List String
  | .literal _ _ n => n.uses
  | .call _ args => usesAll args
  | .take p | .copy p => [p.var]
  | .build _ _ _ parts => usesParts parts

def usesParts : List Make → List String
  | [] => []
  | m :: rest => m.uses ++ usesParts rest

def usesAll : List Arg → List String
  | [] => []
  | .num n :: rest => n.uses ++ usesAll rest
  | .own m :: rest => m.uses ++ usesAll rest

end

/-- `defer` の本体が使う変数（`defer` には、入れ子の文を書かない） -/
def Stmt.uses : Stmt → List String
  | .tell _ n | .num _ n | .retNum n | .fail n => n.uses
  | .setNum x n | .addNum x n => x :: n.uses
  | .bind _ _ m | .discard m | .retOwn m => m.uses
  | .set p m => p.var :: m.uses
  | .setId p n => p.var :: n.uses
  | .call _ args | .attempt _ _ args => usesAll args
  | .look p _ _ => [p.var]
  | _ => []

/-- 文の実行の終わり方 -/
inductive Exit where
  /-- 次の文へ進む -/
  | next
  | brk
  | cont
  | ret (v : Option Slot)
  /-- `Err` を返す -/
  | fail (n : Int)
  deriving Repr, BEq, Inhabited

/-- 計算の後で、その間に宣言した変数を破棄する -/
def inScope (act : M α) : M α := do
  let depth := (← get).vars.length
  let a ← act
  leave depth
  pure a

mutual

/-- 番号の式の値 -/
def evalNum (fns : List Fn) : Nat → Num → M Int
  | 0, _ => stuck
  | fuel + 1, e =>
    match e with
    | .lit n => pure n
    | .var x => numberOf x
    | .id p => do lift ((← owned p.var).at p.path >>= Value.number)
    | .first m => do
      let v ← temporary fns fuel m
      lift v.first
    | .field m path => do
      let v ← temporary fns fuel m
      lift (v.at path >>= Value.number)
    | .plus a k => do return (← evalNum fns fuel a) + k

/-- 変数へ束縛しない値を作り、一時の値として覚えておく -/
def temporary (fns : List Fn) : Nat → Make → M Value
  | 0, _ => stuck
  | fuel + 1, m => do
    let v ← evalMake fns fuel m
    modify fun s => { s with temps := v :: s.temps }
    pure v

/-- 値を作る式の値（作った値の持ち主は、式を使うところで決まる） -/
def evalMake (fns : List Fn) : Nat → Make → M Value
  | 0, _ => stuck
  | fuel + 1, m =>
    match m with
    | .literal t pick n => do
      -- 番号の式は、値の中の番号の数だけ書くので、呼び出しを含む式は、番号が1つの型だけに書ける
      require (!n.active || (t.fill pick 0).2 == 1)
      return (t.fill pick (← evalNum fns fuel n)).1
    | .take p => take p
    | .copy p => do lift ((← owned p.var).at p.path)
    | .build t pick n parts => do
      require ((parts.filter Make.active).length ≤ 1)
      lift (t.assemble pick n (← evalParts fns fuel parts))
    | .call f args => do
      match ← invoke fns fuel f args with
      | .ret (some (.own v)) => pure v
      | _ => stuck

/-- リテラルの部分の値 -/
def evalParts (fns : List Fn) : Nat → List Make → M (List Value)
  | 0, _ => stuck
  | _ + 1, [] => pure []
  | fuel + 1, m :: rest => do
    let v ← evalMake fns fuel m
    return v :: (← evalParts fns fuel rest)

/-- 実引数の値 -/
def evalArgs (fns : List Fn) : Nat → List Arg → M (List Slot)
  | 0, _ => stuck
  | _ + 1, [] => pure []
  | fuel + 1, .num n :: rest => do
    let v ← evalNum fns fuel n
    return .num v :: (← evalArgs fns fuel rest)
  | fuel + 1, .own m :: rest => do
    let v ← evalMake fns fuel m
    return .own v :: (← evalArgs fns fuel rest)

/-- 関数を呼び出す（仮引数は、呼び出された関数の変数である） -/
def invoke (fns : List Fn) : Nat → String → List Arg → M Exit
  | 0, _, _ => stuck
  | fuel + 1, f, args => do
    let some fn := fns.find? (·.name == f) | stuck
    require (fn.params.length == args.length && (args.filter Arg.active).length ≤ 1)
    let slots ← evalArgs fns fuel args
    let caller ← get
    modify fun s => { s with vars := ((fn.params.map (·.1)).zip slots).reverse, pinned := [], temps := [] }
    let exit ← execBlock fns fuel fn.body
    leave 0
    modify fun s => { s with vars := caller.vars, pinned := caller.pinned, temps := caller.temps }
    match exit, fn.kind with
    | .next, .unit | .ret none, .unit => pure (.ret none)
    | .ret (some (.num n)), .num | .ret (some (.num n)), .result => pure (.ret (some (.num n)))
    | .next, .num => pure (.ret (some (.num 0)))
    | .ret (some (.own v)), .own _ => pure (.ret (some (.own v)))
    | .fail n, .result => pure (.fail n)
    | _, _ => stuck

/-- 条件の値（値を決めるのに要らない側は評価しない） -/
def evalCond (fns : List Fn) : Nat → Cond → M Bool
  | 0, _ => stuck
  | fuel + 1, c =>
    match c with
    | .bool b => pure b
    | .less a k => do return (← evalNum fns fuel a) < k
    | .same a k => do return (← evalNum fns fuel a) == k
    | .not c => do return !(← evalCond fns fuel c)
    | .and a b => do if ← evalCond fns fuel a then evalCond fns fuel b else pure false
    | .or a b => do if ← evalCond fns fuel a then pure true else evalCond fns fuel b

/-- ブロックを実行する（どの終わり方でも、登録した `defer` を実行してから、ブロックの中の変数を破棄する） -/
def execBlock (fns : List Fn) : Nat → List Stmt → M Exit
  | 0, _ => stuck
  | fuel + 1, body => inScope do
    let pinned := (← get).pinned
    let (exit, pending) ← execList fns fuel body []
    runPending fns fuel pending
    modify fun s => { s with pinned }
    pure exit

/-- 文を順に実行し、終わり方と、登録した `defer`（後に登録したものが先頭）を返す -/
def execList (fns : List Fn) : Nat → List Stmt → List Stmt → M (Exit × List Stmt)
  | 0, _, _ => stuck
  | _ + 1, [], pending => pure (.next, pending)
  | fuel + 1, s :: rest, pending =>
    match s with
    | .defer d => do
      modify fun s => { s with pinned := d.uses ++ s.pinned }
      execList fns fuel rest (d :: pending)
    | _ => do
      match ← exec fns fuel s with
      | .next => execList fns fuel rest pending
      | exit => pure (exit, pending)

/-- 登録した `defer` を順に実行する -/
def runPending (fns : List Fn) : Nat → List Stmt → M Unit
  | 0, _ => stuck
  | _ + 1, [] => pure ()
  | fuel + 1, d :: ds => do
    require ((← exec fns fuel d) == .next)
    runPending fns fuel ds

/-- 条件が真の間、本体と `next` を繰り返す（条件の中の一時の値は、反復ごとに、分岐の前に破棄する） -/
def repeatLoop (fns : List Fn) : Nat → Cond → Option Stmt → List Stmt → M Exit
  | 0, _, _, _ => stuck
  | fuel + 1, c, next, body => do
    if !(← whole (evalCond fns fuel c)) then return .next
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
  | fuel + 1, x, n :: ns, body => do
    let exit ← inScope do
      declare x (.num n)
      execBlock fns fuel body
    match exit with
    | .brk => pure .next
    | .next | .cont => repeatIn fns fuel x ns body
    | exit => pure exit

/-- 1つの文を実行する（`defer` は `execList` が登録する） -/
def exec (fns : List Fn) : Nat → Stmt → M Exit
  | 0, _ => stuck
  | fuel + 1, s =>
    match s with
    | .say text => do emit text; pure .next
    | .tell text n => whole do emit s!"{text}{← evalNum fns fuel n}"; pure .next
    | .num x n => whole do declare x (.num (← evalNum fns fuel n)); pure .next
    | .setNum x n => whole do let v ← evalNum fns fuel n; let _ ← numberOf x; store x (.num v); pure .next
    | .addNum x n => whole do let v ← evalNum fns fuel n; store x (.num ((← numberOf x) + v)); pure .next
    | .bind x _ m => whole do declare x (.own (← evalMake fns fuel m)); pure .next
    | .zero x t => do declare x (.own (← lift (t.fill 0 0).1.zero)); pure .next
    | .set p m => whole do assign p (← evalMake fns fuel m); pure .next
    | .setId p n => whole do
      let new ← evalNum fns fuel n
      let v ← owned p.var
      let .record mark (some _) fields ← lift (v.at p.path) | stuck
      store p.var (.own (← lift (v.put p.path (.record mark (some new) fields))))
      pure .next
    | .discard m => whole do let _ ← temporary fns fuel m; pure .next
    | .call f args => whole do require ((← invoke fns fuel f args) == .ret none); pure .next
    | .look p _ text => do
      let .variant _ payload ← lift ((← owned p.var).at p.path) | stuck
      emit (text ++ ((payload.bind Value.first).map toString).getD "-")
      pure .next
    | .branch c yes no => do
      if ← whole (evalCond fns fuel c) then execBlock fns fuel yes
      else match no with
        | some body => execBlock fns fuel body
        | none => pure .next
    | .switchOn n arms other | .matchOn n arms other => do
      let v ← whole (evalNum fns fuel n)
      execBlock fns fuel ((arms.find? (·.1 == v)).elim other (·.2))
    | .whileLoop c body => repeatLoop fns fuel c none body
    | .forLoop init c next body => inScope do
      require ((← exec fns fuel init) == .next)
      repeatLoop fns fuel c (some next) body
    | .forIn x xs body => repeatIn fns fuel x xs body
    | .block body | .must body => execBlock fns fuel body
    | .defer _ => stuck
    | .brk => pure .brk
    | .cont => pure .cont
    | .ret => pure (.ret none)
    | .retNum n => whole do return .ret (some (.num (← evalNum fns fuel n)))
    | .retOwn m => whole do return .ret (some (.own (← evalMake fns fuel m)))
    | .fail n => whole do return .fail (← evalNum fns fuel n)
    | .attempt x f args => whole do
      match ← invoke fns fuel f args with
      | .ret (some (.num n)) => declare x (.num n); pure .next
      | .fail n => pure (.fail n)
      | _ => stuck

end

/-- 関数 `f` を、番号の実引数で1回呼び出したときの、標準出力の行と、終わり方（`fuel` は、入れ子と反復の深さの上限） -/
def run (fns : List Fn) (f : String) (args : List Int) (fuel : Nat := 2000) : Option (List String × Exit) := do
  let (exit, s) ← (invoke fns fuel f (args.map fun n => .num (.lit n))).run {}
  pure (s.out.reverse, exit)

/-! ## 定義の確認 -/

/-- 並んだ値の破棄の行は、値ごとの行を、並びの逆順につないだものになる（規則3と4） -/
theorem endsAll_eq (vs : List Value) : endsAll vs = (vs.reverse.map Value.ends).flatten := by
  induction vs with
  | nil => simp [endsAll]
  | cons v vs ih => simp [endsAll, ih]

mutual

/-- 値の中の、デストラクタを持つ値の数（その値自身も数える） -/
def Value.owners : Value → Nat
  | .record mark _ fields => (if mark.isSome then 1 else 0) + ownersAll fields
  | .array items => ownersAll items
  | .variant _ (some v) => v.owners
  | .variant _ none | .plain => 0

def ownersAll : List Value → Nat
  | [] => 0
  | v :: vs => v.owners + ownersAll vs

end

mutual

/-- 値を1回破棄すると、値の中の、デストラクタを持つ値の数と同じ数の行が出る（それぞれのデストラクタが、ちょうど1回実行される） -/
theorem ends_length : (v : Value) → v.ends.length = v.owners
  | .record (some _) _ fields => by simp [Value.ends, Value.owners, endsAll_length fields, Nat.add_comm]
  | .record none _ fields => by simp [Value.ends, Value.owners, endsAll_length fields]
  | .array items => by simp [Value.ends, Value.owners, endsAll_length items]
  | .variant _ (some v) => by simp [Value.ends, Value.owners, ends_length v]
  | .variant _ none => by simp [Value.ends, Value.owners]
  | .plain => by simp [Value.ends, Value.owners]

theorem endsAll_length : (vs : List Value) → (endsAll vs).length = ownersAll vs
  | [] => by simp [endsAll, ownersAll]
  | v :: vs => by simp [endsAll, ownersAll, ends_length v, endsAll_length vs, Nat.add_comm]

end

mutual

/-- ゼロ値の中にある、デストラクタを持つ値の数は、元の値と同じである（規則6） -/
theorem zero_owners : (v z : Value) → v.zero = some z → z.owners = v.owners
  | .record mark id fields, z, h => by
    simp only [Value.zero, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def, Option.some.injEq] at h
    obtain ⟨fs, hf, rfl⟩ := h
    simp [Value.owners, zeroAll_owners fields fs hf]
  | .array items, z, h => by
    simp only [Value.zero, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def, Option.some.injEq] at h
    obtain ⟨fs, hf, rfl⟩ := h
    simp [Value.owners, zeroAll_owners items fs hf]
  | .variant .., _, h => by simp [Value.zero] at h
  | .plain, z, h => by
    simp only [Value.zero, Option.some.injEq] at h
    subst h
    rfl

theorem zeroAll_owners : (vs zs : List Value) → zeroAll vs = some zs → ownersAll zs = ownersAll vs
  | [], zs, h => by
    simp only [zeroAll, Option.some.injEq] at h
    subst h
    rfl
  | v :: vs, zs, h => by
    simp only [zeroAll, Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def, Option.some.injEq] at h
    obtain ⟨z, hz, rest, hr, rfl⟩ := h
    simp [ownersAll, zero_owners v z hz, zeroAll_owners vs rest hr]

end

witness zero_owners .plain .plain rfl
witness zeroAll_owners [.plain] [.plain] rfl

/-- 値を書いた場所を読むと、書いた値になる -/
theorem at_put (v new w : Value) (p : Path) (h : v.put p new = some w) : w.at p = some new := by
  induction p generalizing v w with
  | nil =>
    simp only [Value.put, Option.some.injEq] at h
    simp [Value.at, h]
  | cons i rest ih =>
    simp only [Value.put, Option.bind_eq_bind, Option.bind_eq_some_iff] at h
    obtain ⟨old, hold, part, hput, h⟩ := h
    have hi := ih old part hput
    have hlt : i < v.parts.length := (List.getElem?_eq_some_iff.mp hold).1
    cases v with
    | record mark id vs =>
      simp only [Option.some.injEq] at h
      subst h
      simp only [Value.parts] at hlt
      simp [Value.at, Value.parts, hlt, hi]
    | array vs =>
      simp only [Option.some.injEq] at h
      subst h
      simp only [Value.parts] at hlt
      simp [Value.at, Value.parts, hlt, hi]
    | variant => simp at h
    | plain => simp at h

witness at_put .plain .plain _ [] rfl

end CmVerify.Spec.Drop
