import CmVerify.Gen.Batches

/-!
# CM-LIFE-05 への追加: 引数へ渡した値は、受け取る側の種類によらず、ちょうど1回だけ破棄される

`move` で渡した値の所有者は、呼び出し先の仮引数になり、呼び出し先を抜けるときに1回だけ破棄される。
呼び出し先が `move` で返した値は、受け取った変数が所有者になる。

- 検査の名前は `passed_<値の種類>_<受け取る側>_<実引数の書き方>_<呼び出し先の処理>` である
- 値の種類: デストラクタを持つ8バイト以下の構造体、40バイトの構造体、そのような値をフィールドに持つ構造体、ペイロードに持つenum
- 呼び出し先の処理
  - `drop`: 引数を使わずに、値を返す（呼び出し先を抜けるときに、破棄される）
  - `text`: 引数を使わずに、文字列を返す
  - `early`: 複数の `return` がある
  - `give`: 引数を `move` で返す
  - `local`: 引数を、変数へ `move` してから返す

型と関数の名前は、検査ごとに変える。
-/

namespace CmVerify.Items.Cm.Life05Passed

open CmVerify.Gen

/-- 値の種類（`@T` は型の名前。`make` は、番号から値を作る式） -/
structure Kind where
  tag : String
  title : String
  decls : List String
  make : String → String
  /-- 取り出した場所に残るゼロ値の破棄を、文書が定めているかどうか（ペイロード付きenumのゼロ値は、文書に無い） -/
  zero : Bool := true

def closing (t : String) : String := "impl " ++ t ++ " { ~self() { println(\"closed {self.id}\"); } }"
def inner : List String := ["struct Inner@T { int id; }", closing "Inner@T"]

def kinds : List Kind := [
  { tag := "direct", title := "デストラクタを持つ構造体", decls := ["struct @T { int id; }", closing "@T"], make := fun k => "@T{id: " ++ k ++ "}" },
  { tag := "wide", title := "デストラクタを持つ40バイトの構造体", decls := ["struct @T { int id; long[4] z; }", closing "@T"], make := fun k => "@T{id: " ++ k ++ ", z: [1, 2, 3, 4]}" },
  { tag := "holder", title := "デストラクタを持つ値をフィールドに持つ構造体", decls := inner ++ ["struct @T { int n; Inner@T r; }"], make := fun k => "@T{n: 5, r: Inner@T{id: " ++ k ++ "}}" },
  { tag := "payload", title := "デストラクタを持つ値をペイロードに持つenum", decls := inner ++ ["enum @T { Full(Inner@T), Nil }"], make := fun k => "@T::Full(Inner@T{id: " ++ k ++ "})", zero := false } ]

/-- 呼び出し先の処理（`result` の `@E` は、渡す値の型。`kept` は、値が呼び出しの後も残るかどうか） -/
structure Work where
  tag : String
  title : String
  result : String
  body : String
  kept : Bool := false

def works : List Work := [
  { tag := "drop", title := "使わずに、数値を返す", result := "int", body := "println(\"in\"); return 5;" },
  { tag := "text", title := "使わずに、文字列を返す", result := "string", body := "println(\"in\"); return \"t\";" },
  { tag := "early", title := "使わずに、途中の `return` で抜ける", result := "int", body := "println(\"in\"); if (true) { return 1; } return 5;" },
  { tag := "give", title := "`move` で返す", result := "@E", body := "println(\"in\"); return move v;", kept := true },
  { tag := "local", title := "変数へ移してから返す", result := "@E", body := "println(\"in\"); @E w = move v; return move w;", kept := true } ]

/-- 受け取る側（`@E` は渡す値の型、`@R` は戻り値の型、`@B` は本体、`@A` は実引数、`@K` は検査の番号） -/
structure Owner where
  tag : String
  title : String
  decls : List String
  setup : List String := []
  call : String
  /-- 型パラメータで受け取るかどうか（本体の中では、渡す値の型も型パラメータで書く） -/
  generic : Bool := false
  /-- コンストラクタかどうか（`call` は変数の宣言で、値を返さない） -/
  builds : Bool := false

def tool : String := "struct Tool@K { int n; }"
def bin : String := "struct Bin@K<Item> { int n; }"
def toolLocal : String := "Tool@K t = Tool@K{n: 1};"
def binLocal : String := "Bin@K<@T> t = Bin@K<@T>{n: 1};"
def eater : List String := ["interface Eater@K { @R eat(@E v); }", tool, "impl Tool@K for Eater@K { @R eat(@E v) { @B } }"]

def owners : List Owner := [
  { tag := "function", title := "関数", decls := ["@R eat@K(@E v) { @B }"], call := "eat@K(@A)" },
  { tag := "default", title := "デフォルト引数のある関数", decls := ["@R eat@K(@E v, int k = 3) { @B }"], call := "eat@K(@A)" },
  { tag := "pointer_to_function", title := "関数ポインタ", decls := ["typedef Eat@K = @R*(@E);", "@R eat@K(@E v) { @B }"], setup := ["Eat@K f = eat@K;"], call := "f(@A)" },
  { tag := "lambda", title := "ラムダ", decls := [], setup := ["auto f = (@E v) => { @B };"], call := "f(@A)" },
  { tag := "method", title := "メソッド", decls := [tool, "impl Tool@K { @R eat(@E v) { @B } }"], setup := [toolLocal], call := "t.eat(@A)" },
  { tag := "method_pointer", title := "ポインタから呼ぶメソッド", decls := [tool, "impl Tool@K { @R eat(@E v) { @B } }"], setup := [toolLocal, "Tool@K* p = &t;"], call := "p->eat(@A)" },
  { tag := "method_enum", title := "enumのメソッド", decls := ["enum Mode@K { Red, Blue }", "impl Mode@K { @R eat(@E v) { @B } }"], setup := ["Mode@K t = Mode@K::Blue;"], call := "t.eat(@A)" },
  { tag := "method_interface", title := "インターフェースを実装したメソッド", decls := eater, setup := [toolLocal], call := "t.eat(@A)" },
  { tag := "method_bound", title := "境界を付けた型パラメータから呼ぶメソッド", decls := eater ++ ["<Each: Eater@K> @R feed@K(Each e, @E v) { return e.eat(move v); }"], setup := [toolLocal], call := "feed@K(t, @A)" },
  { tag := "static", title := "静的メソッドの第1引数", decls := [tool, "impl Tool@K { static @R eat(@E v) { @B } }"], call := "Tool@K::eat(@A)" },
  { tag := "static_second", title := "静的メソッドの第2引数", decls := [tool, "impl Tool@K { static @R eat(int k, @E v) { @B } }"], call := "Tool@K::eat(0, @A)" },
  { tag := "static_own", title := "同じ型の静的メソッドの第1引数", decls := ["impl @T { static @R eat(@E v) { @B } }"], call := "@T::eat(@A)" },
  { tag := "static_enum", title := "enumの静的メソッドの第1引数", decls := ["enum Mode@K { Red, Blue }", "impl Mode@K { static @R eat(@E v) { @B } }"], call := "Mode@K::eat(@A)" },
  { tag := "generic_function", title := "ジェネリック関数", decls := ["<Item> @R eat@K(Item v) { @B }"], call := "eat@K(@A)", generic := true },
  { tag := "generic_method", title := "ジェネリック構造体のメソッド", decls := [bin, "impl<Item> Bin@K<Item> { @R eat(Item v) { @B } }"], setup := [binLocal], call := "t.eat(@A)", generic := true },
  { tag := "generic_method_second", title := "ジェネリック構造体のメソッドの第2引数", decls := [bin, "impl<Item> Bin@K<Item> { @R eat(int k, Item v) { @B } }"], setup := [binLocal], call := "t.eat(0, @A)", generic := true },
  { tag := "generic_method_fixed", title := "ジェネリック構造体のメソッドの、型パラメータでない引数", decls := [bin, "impl<Item> Bin@K<Item> { @R eat(@E v) { @B } }"], setup := ["Bin@K<int> t = Bin@K<int>{n: 1};"], call := "t.eat(@A)" },
  { tag := "generic_method_same", title := "インターフェースのメソッドと同じ名前の、ジェネリック構造体のメソッド", decls := ["interface Other@K { void eat(int k); }", bin, "impl<Item> Bin@K<Item> { @R eat(Item v) { @B } }"], setup := [binLocal], call := "t.eat(@A)", generic := true },
  { tag := "generic_method_operator", title := "`op_` で始まる名前の、ジェネリック構造体のメソッド", decls := [bin, "impl<Item> Bin@K<Item> { @R op_eat(Item v) { @B } }"], setup := [binLocal], call := "t.op_eat(@A)", generic := true },
  { tag := "generic_static", title := "ジェネリック構造体の静的メソッドの第1引数", decls := [bin, "impl<Item> Bin@K<Item> { static @R eat(Item v) { @B } }"], call := "Bin@K<@T>::eat(@A)", generic := true },
  { tag := "generic_static_second", title := "ジェネリック構造体の静的メソッドの第2引数", decls := [bin, "impl<Item> Bin@K<Item> { static @R eat(int k, Item v) { @B } }"], call := "Bin@K<@T>::eat(0, @A)", generic := true },
  { tag := "generic_static_fixed", title := "ジェネリック構造体の静的メソッドの、型パラメータでない第1引数", decls := [bin, "impl<Item> Bin@K<Item> { static @R eat(@E v) { @B } }"], call := "Bin@K<int>::eat(@A)" },
  { tag := "constructor", title := "コンストラクタ", decls := [tool, "impl Tool@K { self(@E v) { println(\"in\"); self.n = 5; } }"], call := "Tool@K r(@A)", builds := true },
  { tag := "generic_constructor", title := "ジェネリック構造体のコンストラクタ", decls := [bin, "impl<Item> Bin@K<Item> { self(Item v) { println(\"in\"); self.n = 5; } }"], call := "Bin@K<@T> r(@A)", generic := true, builds := true } ]

/-- 実引数の書き方（`after` は、スコープの終わりに破棄される、残りの値の行） -/
structure Arg where
  tag : String
  title : String
  setup : List String := []
  arg : String
  after : List String := []
  /-- 取り出した場所にゼロ値が残る書き方かどうか -/
  part : Bool := false
  /-- 呼び出し先の処理を、値を捨てる形と返す形の2つだけにするかどうか -/
  brief : Bool := false

def args (k : Kind) : List Arg := [
  { tag := "variable", title := "`move` を付けた変数", setup := ["@T a = " ++ k.make "1" ++ ";"], arg := "move a" },
  { tag := "field", title := "`move` を付けたフィールド", setup := ["Box@T b = Box@T{k: 3, v: " ++ k.make "1" ++ "};"], arg := "move b.v", after := ["closed 0"], part := true },
  { tag := "element", title := "`move` を付けた固定長配列の要素", setup := ["@T[2] b = [" ++ k.make "1" ++ ", " ++ k.make "7" ++ "];"], arg := "move b[0]", after := ["closed 7", "closed 0"], part := true },
  { tag := "result", title := "関数の戻り値", arg := "make@T(1)" },
  { tag := "literal", title := "リテラル", arg := k.make "1" },
  { tag := "handed", title := "受け取った値を返す関数の戻り値", setup := ["@T a = " ++ k.make "1" ++ ";"], arg := "hand@T(move a)", brief := true },
  { tag := "method_result", title := "メソッドの戻り値", setup := ["Maker@T m = Maker@T{n: 1};"], arg := "m.build(1)", brief := true },
  { tag := "static_result", title := "静的メソッドの戻り値", arg := "Maker@T::fresh(1)", brief := true },
  { tag := "ternary", title := "三項演算子の式", setup := ["bool yes = true;"], arg := "yes ? make@T(1) : make@T(2)", brief := true } ].filter fun a => k.zero || !a.part

/-- 実引数の書き方で使う宣言（最初の文字列が、`arg` か `setup` にあるときだけ、プログラムへ入れる） -/
def helpers (k : Kind) : List (List String × String) := [
  (["make@T", "Maker@T"], "@T make@T(int k) { return " ++ k.make "k" ++ "; }"),
  (["Box@T"], "struct Box@T { int k; @T v; }"),
  (["hand@T"], "@T hand@T(@T v) { return move v; }"),
  (["Maker@T"], "struct Maker@T { int n; }"),
  (["Maker@T"], "impl Maker@T {\n    @T build(int k) { return make@T(k); }\n    static @T fresh(int k) { return make@T(k); }\n}") ]

def helperDecls (k : Kind) (a : Arg) : List String :=
  ((helpers k).filter fun (keys, _) => keys.any fun key => (a.arg :: a.setup).any fun t => (t.splitOn key).length > 1).map (·.2)

def passedCase (k : Kind) (o : Owner) (a : Arg) (w : Work) (i : Nat) : ExecCase :=
  let fill (t : String) : String :=
    let t := (((t.replace "@A" a.arg).replace "@R" w.result).replace "@B" w.body).replace "@E" (if o.generic then "Item" else "@T")
    (t.replace "@T" s!"Unit{i}").replace "@K" s!"{i}"
  let result := if w.kept then "@T" else w.result
  { name := s!"passed_{k.tag}_{o.tag}_{a.tag}_{w.tag}"
    decls := (k.decls ++ helperDecls k a ++ o.decls).map fill
    body := ["{"] ++ ((o.setup ++ a.setup ++ [(if o.builds then "" else result ++ " r = ") ++ o.call ++ ";", "println(\"after\");"]).map fun l => "    " ++ fill l) ++ ["}", "println(\"end\");"]
    expect := ((if w.kept then ["in", "after", "closed 1"] else ["in", "closed 1", "after"]) ++ a.after ++ ["end"]).map fun l => .exact l s!"{k.title}（{a.title}）を、{o.title}へ渡す。呼び出し先は、{w.title}" }

def passedCases (o : Owner) : List ExecCase :=
  (kinds.flatMap fun k => (args k).flatMap fun a => (works.filter fun w => w.tag == "drop" || !o.builds && (!a.brief || w.tag == "give")).map fun w => (k, a, w)).zipIdx.map fun ((k, a, w), i) => passedCase k o a w i

/-- 受け取る側ごとに、別のプログラムにする（プログラムにあるインターフェースのメソッドの名前で、結果が変わることがあるため） -/
def batches (_ : Level) (_ : Nat) : List Batch := owners.map fun o => { name := s!"passed-{o.tag}", cases := passedCases o }

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-LIFE-05", minCases := 2752, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Life05Passed
