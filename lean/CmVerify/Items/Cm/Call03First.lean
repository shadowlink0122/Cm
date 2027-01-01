import CmVerify.Gen.Batches

/-!
# CM-CALL-03 への追加: 静的メソッドの第1引数も、普通の関数の引数と同じ値渡しである

静的メソッドはレシーバを持たないので、第1引数は、ほかの引数と同じように複製される。
第1引数をレシーバとして扱うと、呼び出し先で変えた値が呼び出し元へ届くか、呼び出し先がポインタを通して変えた元の値が失われる。

- 検査の名前は `first_<型>_<呼ぶもの>_<実引数の書き方>_<呼び出し先の処理>` である
- 型: 8バイトの構造体、56バイトの構造体、ペイロード付きのenum、ジェネリック構造体
- 呼ぶもの: その型の静的メソッド、別の型の静的メソッド、対照の普通の関数と、別の型の静的メソッドの第2引数
- ジェネリック構造体のグローバル変数は、`typedef` の別名で宣言する（型引数を直接書いた宣言は、今の `cm` では構文エラーになる）
- 呼び出し先の処理
  - `grow`: 引数の値を変えて返す（元の値は変わらない）
  - `poke`: 元の値を、ポインタを通して変えてから、引数を読む（引数は変わらず、元の値は変わる）
  - `give`: 引数の値を変えて、値の全体を返す
-/

namespace CmVerify.Items.Cm.Call03First

open CmVerify.Gen

/-- 渡す値の型（`@S` は型の名前。値は `1` で始める。`set` の `@V` は新しい値） -/
structure Kind where
  tag : String
  title : String
  decl : List String
  name : String
  make : String → String
  read : String → String
  set : String → String → String
  /-- その型の静的メソッドを書く `impl` の頭と、呼ぶときの修飾 -/
  head : String
  call : String
  deriving Inhabited

def kinds : List Kind := [
  { tag := "small", title := "8バイトの構造体", name := "@S", decl := ["struct @S { int x; int y; }"], make := fun v => "@S{x: " ++ v ++ ", y: 2}", read := (· ++ ".x"), set := fun p v => p ++ ".x = " ++ v ++ ";", head := "impl @S", call := "@S" },
  { tag := "wide", title := "56バイトの構造体", name := "@S", decl := ["struct @S { int x; int y; long[6] z; }"], make := fun v => "@S{x: " ++ v ++ ", y: 2, z: [7, 0, 0, 0, 0, 8]}", read := (· ++ ".x"), set := fun p v => p ++ ".x = " ++ v ++ ";", head := "impl @S", call := "@S" },
  { tag := "payload", title := "ペイロード付きのenum", name := "@S", decl := ["enum @S { Near(int), Far }", "int look@S(@S s) { return match (s) { @S::Near(n) => n, @S::Far => 0 }; }"], make := fun v => "@S::Near(" ++ v ++ ")", read := fun p => "look@S(" ++ p ++ ")"
    set := fun p v => p ++ " = @S::Near(" ++ v ++ ");", head := "impl @S", call := "@S" },
  { tag := "generic", title := "ジェネリック構造体", name := "@S<int>", decl := ["struct @S<Item> { Item x; int y; }", "typedef Name@S = @S<int>;", "int look@S(@S<int> s) { return s.x; }"], make := fun v => "@S<int>{x: " ++ v ++ ", y: 2}", read := fun p => "look@S(" ++ p ++ ")", set := fun p v => p ++ ".x = " ++ v ++ ";", head := "", call := "" } ]

/-- 呼び出し先の処理（`@N` は型、`@1` は `s` を読む式、`@2` は `s` に代入する文、`@3` は `q` の指す先に代入する文） -/
structure Work where
  tag : String
  title : String
  result : String
  params : String
  body : String
  args : String
  want : String

def works : List Work := [
  { tag := "grow", title := "引数を変えて返す", result := "int", params := "@N s", body := "@2 return @1;", args := "@A", want := "51 1" },
  { tag := "poke", title := "元の値を、ポインタを通して変える", result := "int", params := "@N s, @N* q", body := "@3 return @1;", args := "@A, @P", want := "1 9" },
  { tag := "give", title := "引数を変えて、値の全体を返す", result := "@N", params := "@N s", body := "@2 return s;", args := "@A", want := "51 1" } ]

/-- 実引数の書き方（`arg` は渡す式、`address` は元の値のアドレス、`origin` は元の値） -/
structure Place where
  tag : String
  title : String
  decl : List String := []
  pre : List String
  arg : String
  address : String
  origin : String

def places : List Place := [
  { tag := "variable", title := "変数", pre := ["@N v = @M;"], arg := "v", address := "&v", origin := "v" },
  { tag := "pointer", title := "ポインタの指す先", pre := ["@N v = @M;", "@N* p = &v;"], arg := "*p", address := "p", origin := "v" },
  { tag := "field", title := "フィールド", decl := ["struct Hold@S { int k; @N s; }"], pre := ["Hold@S h = Hold@S{k: 3, s: @M};"], arg := "h.s", address := "&h.s", origin := "h.s" },
  { tag := "pointer_field", title := "ポインタの指す先のフィールド", decl := ["struct Hold@S { int k; @N s; }"], pre := ["Hold@S h = Hold@S{k: 3, s: @M};", "Hold@S* p = &h;"], arg := "p->s", address := "&p->s", origin := "h.s" },
  { tag := "array", title := "固定長配列の要素", pre := ["@N[2] vs = [@M, @M];"], arg := "vs[1]", address := "&vs[1]", origin := "vs[1]" },
  { tag := "slice", title := "スライスの要素", pre := ["@N[] vs = [@M, @M];"], arg := "vs[1]", address := "&vs[1]", origin := "vs[1]" },
  { tag := "element_pointer", title := "要素を指すポインタの指す先", pre := ["@N[2] vs = [@M, @M];", "@N* p = &vs[1];"], arg := "*p", address := "p", origin := "vs[1]" },
  { tag := "global", title := "グローバル変数", decl := ["@G g@S = @M;"], pre := [], arg := "g@S", address := "&g@S", origin := "g@S" } ]

/-- 呼ぶもの（`true` は、第1引数に渡すもの） -/
def owners : List (String × String) := [("own", "その型の静的メソッドの第1引数"), ("other", "別の型の静的メソッドの第1引数"), ("function", "普通の関数の第1引数"), ("second", "別の型の静的メソッドの第2引数")]

def firstCase (k : Kind) (o : String × String) (p : Place) (w : Work) (i : Nat) : ExecCase :=
  let replace (t a b : String) : String := t.replace a b
  let s := s!"Unit{i}"
  let fill (t : String) : String :=
    let t := replace (replace (replace t "@A" p.arg) "@P" p.address) "@M" (k.make "1")
    let t := replace (replace (replace t "@1" (k.read "s")) "@2" (k.set "s" "51")) "@3" (if k.tag == "payload" then "*q = @S::Near(9);" else "q->x = 9;")
    replace (replace (replace t "@G" (if k.tag == "generic" then "Name@S" else k.name)) "@N" k.name) "@S" s
  let sign := w.result ++ " run(" ++ (if o.1 == "second" then "int z, " else "") ++ w.params ++ ") { " ++ w.body ++ " }"
  let args := (if o.1 == "second" then "0, " else "") ++ w.args
  let (decl, call) : List String × String :=
    if o.1 == "function" then ([w.result ++ " run@S(" ++ w.params ++ ") { " ++ w.body ++ " }"], "run@S(" ++ args ++ ")")
    else if o.1 == "own" then
      if k.tag == "generic" then
        let item (t : String) : String := t.replace "@N" "@S<Item>"
        let result := if w.result == "int" then "Item" else item w.result
        ([("impl<Item> @S<Item> { static " ++ result ++ " run(" ++ item w.params ++ ", Item n) { " ++ (((item w.body).replace "@1" "s.x").replace "@2" "s.x = n;").replace "@3" "q->x = n;" ++ " }") ++ " }"], "@S<int>::run(" ++ args ++ (if w.tag == "poke" then ", 9)" else ", 51)"))
      else ([k.head ++ " { static " ++ sign ++ " }"], k.call ++ "::run(" ++ args ++ ")")
    else (["struct Tool@S { int n; }", "impl Tool@S { static " ++ sign ++ " }"], "Tool@S::run(" ++ args ++ ")")
  { name := s!"first_{k.tag}_{o.1}_{p.tag}_{w.tag}"
    decls := (k.decl ++ p.decl ++ decl).map fill
    body := (p.pre ++ [w.result ++ " r = " ++ call ++ ";", "println(\"{" ++ (if w.tag == "give" then k.read "r" else "r") ++ "} {" ++ k.read p.origin ++ "}\");"]).map fill
    expect := [.exact w.want s!"{k.title}の値（{p.title}）を、{o.2}に渡し、{w.title}"] }

def firstCases : List ExecCase :=
  (kinds.flatMap fun k => owners.flatMap fun o => places.flatMap fun p => works.map fun w => (k, o, p, w)).zipIdx.map fun ((k, o, p, w), i) => firstCase k o p w i

def batches (_ : Level) (_ : Nat) : List Batch := Gen.batched "first" 96 firstCases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CALL-03", minCases := 384, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Call03First
