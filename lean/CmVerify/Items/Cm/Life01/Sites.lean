import CmVerify.Gen.Zero.Source

/-!
# CM-LIFE-01 のうち、宣言の場所と型の組

初期化子を書かない宣言を、いろいろな場所に置き、読んだ値がゼロ値であることと、書いた値が読めることを確かめる。

- 最初に `dirty` を呼び出して、スタックを `0` でない値で埋める
- 同じ関数を続けて2回呼び出す（1回目に書いた値が、2回目の宣言に残っていれば見える）
- 型と、値を1行の文字列にする関数（`text_<型>`）は、`CmVerify/Gen/Zero.lean` にある
- `dirty` と、値を書く文を作る関数（`Kind.put`）は、`CmVerify/Gen/Zero/Source.lean` にある
-/

namespace CmVerify.Items.Cm.Life01

open CmVerify.Gen
open CmVerify.Gen.Zero

/-- 宣言の場所の1つ -/
structure Site where
  name : String
  /-- 確かめる型 -/
  kinds : List Kind
  /-- 検査の名前と型から、関数より前に置く宣言を作る -/
  decls : String → Kind → List String
  /-- 出力する式の並び（1つの式が1行になる） -/
  calls : String → Kind → List String
  /-- 期待する行（内容の説明と、文字列） -/
  expect : Kind → List (String × String)

/-- 1つの場所と型の検査 -/
def Site.case (s : Site) (k : Kind) : ExecCase :=
  let name := s!"{s.name}_{k.tag}"
  { name
    decls := [dirty] ++ k.helpers ++ s.decls name k
    body := ["dirty(5);"] ++ (s.calls name k).map fun e => s!"println({e});"
    expect := (s.expect k).map fun (what, t) => Line.exact t what }

/-- 関数を2回呼び出す -/
def twice (name : String) (_ : Kind) : List String := [s!"{name}()", s!"{name}()"]

/-- 2回の呼び出しで、同じ行を期待する -/
def bothTimes (f : Kind → String) (k : Kind) : List (String × String) := [("1回目", f k), ("2回目", f k)]

/-- 変数 `v` のゼロ値を読んでから、値を書いて読む文 -/
def readThenWrite (k : Kind) : List String :=
  [s!"string before = {k.text}(v);"] ++ k.put ++ [s!"return before + \" \" + {k.text}(v);"]

/-- ゼロ値と、書いた値 -/
def zeroThenGiven (k : Kind) : String := s!"{k.zero} {k.given}"

/-- 前後にフィールドのある構造体 -/
def holder (k : Kind) : String := s!"struct In_{k.tag} \{ tiny front; {k.type} v; tiny back; }"

/-- 型の一覧の全てで確かめる場所 -/
def wideSites : List Site := [
  -- ローカル変数（前後と、同じ型のもう1つの変数が、互いに影響しない）
  { name := "local", kinds := kinds, calls := twice
    decls := fun name k => [fn s!"string {name}()" ([
      "long front = -1;", s!"{k.type} v;", s!"{k.type} w;", "long back = -1;", s!"string before = {k.text}(v) + \" \" + {k.text}(w);"] ++ k.put ++
      [s!"return before + \" \" + {k.text}(v) + \" \" + {k.text}(w) + \" \{front + back}\";"])]
    expect := bothTimes fun k => s!"{k.zero} {k.zero} {k.given} {k.zero} -2" },
  -- 片方の枝でだけ値を書いた変数
  { name := "partly", kinds := kinds, calls := fun name _ => [s!"{name}(0)", s!"{name}(3)", s!"{name}(-1)"]
    decls := fun name k => [fn s!"string {name}(int n)" ([s!"{k.type} v;", "if (n > 0) {"] ++ inner k.put ++ ["}", s!"return {k.text}(v);"])]
    expect := fun k => [("書かない経路", k.zero), ("書く経路", k.given), ("もう一度、書かない経路", k.zero)] },
  -- 構造体のフィールド
  { name := "field", kinds := kinds, calls := twice
    decls := fun name k => [holder k, fn s!"string {name}()" [
      s!"In_{k.tag} h;", s!"string before = \"\{h.front} \" + {k.text}(h.v) + \" \{h.back}\";",
      "h.front = 1;", "h.back = 2;", s!"string middle = {k.text}(h.v);", s!"h.v = {k.source};",
      s!"return before + \" \" + middle + \" \" + {k.text}(h.v) + \" \{h.front} \{h.back}\";"]]
    expect := bothTimes fun k => s!"0 {k.zero} 0 {k.zero} {k.given} 1 2" },
  -- 固定長配列の要素
  { name := "element", kinds := plainKinds.map fun k => if k.tag == "struct_pointer" then k.byName "Where" else k
    calls := twice
    decls := fun name k => [fn s!"string {name}()" [
      s!"{k.type}[3] a;", s!"string before = {k.text}(a[0]) + \" \" + {k.text}(a[1]) + \" \" + {k.text}(a[2]);", s!"a[1] = {k.source};",
      s!"return before + \" \" + {k.text}(a[0]) + \" \" + {k.text}(a[1]) + \" \" + {k.text}(a[2]);"]]
    expect := bothTimes fun k => s!"{k.zero} {k.zero} {k.zero} {k.zero} {k.given} {k.zero}" },
  -- `static` 変数（1回だけゼロ値で始まり、書いた値が次の呼び出しまで残る）
  { name := "static", kinds := noSlices plainKinds, calls := twice
    decls := fun name k => [fn s!"string {name}()" [
      s!"static {k.type} v;", s!"string before = {k.text}(v);", s!"{k.type} next = {k.source};", "v = next;", s!"return before + \" \" + {k.text}(v);"]]
    expect := fun k => [("1回目", s!"{k.zero} {k.given}"), ("2回目", s!"{k.given} {k.given}")] },
  -- 宣言子で宣言したグローバルの構造体のフィールド（グローバル変数は、この形だけが初期化子を省ける）
  { name := "global", kinds := kinds, calls := twice
    decls := fun name k => [s!"struct \{ tiny front; {k.type} v; tiny back; } g_{name};", fn s!"string {name}()" [
      s!"string before = \"\{g_{name}.front} \" + {k.text}(g_{name}.v) + \" \{g_{name}.back}\";", s!"{k.type} next = {k.source};", s!"g_{name}.v = next;",
      s!"return before + \" \" + {k.text}(g_{name}.v);"]]
    expect := fun k => [("1回目", s!"0 {k.zero} 0 {k.given}"), ("2回目", s!"0 {k.given} 0 {k.given}")] },
  -- ジェネリック関数の `T z;`（10.6節の `zero_like`）
  { name := "generic", kinds := kinds, calls := twice
    decls := fun name k => ["<T> T zero_like(T sample) {\n    T z;\n    return z;\n}", fn s!"string {name}()" [
      s!"{k.type} given = {k.source};", s!"{k.type} got = zero_like(given);", s!"return {k.text}(got) + \" \" + {k.text}(given);"]]
    expect := bothTimes zeroThenGiven } ]

/-- 代表の型で確かめる場所 -/
def mainSites : List Site := [
  -- 同じ名前の変数を、前のブロックで使った後
  { name := "sibling", kinds := mainKinds, calls := fun name _ => [s!"{name}(1)", s!"{name}(2)"]
    decls := fun name k => [fn s!"string {name}(int n)" (["string r = \"\";", "if (n > 0) {"] ++ inner ([s!"{k.type} v;"] ++ k.put ++ [s!"r = {k.text}(v);"]) ++ ["}",
      "if (n > 0) {"] ++ inner [s!"{k.type} v;", s!"r = r + \" \" + {k.text}(v);"] ++ ["}", "{"] ++ inner [s!"{k.type} v;", s!"r = r + \" \" + {k.text}(v);"] ++ ["}", "return r;"])]
    expect := bothTimes fun k => s!"{k.given} {k.zero} {k.zero}" },
  -- `if` と `else if`、`switch`、`match` の枝
  { name := "arm", kinds := mainKinds, calls := fun name _ => (List.range 5).map fun i => s!"{name}({i})"
    decls := fun name k =>
      let own := [s!"{k.type} v;"] ++ readThenWrite k
      [fn s!"string {name}(int n)" (["if (n == 0) {"] ++ inner own ++ ["} else if (n > 3) {"] ++ inner own ++ ["}", "switch (n) {", "    case(1) {"] ++ inner (inner own) ++ ["    }", "}",
        "match (n) {", "    2 => {"] ++ inner (inner own) ++ ["    }", "    _ => {"] ++ inner (inner own) ++ ["    }", "}", "return \"\";"])]
    expect := fun k => ["`if`", "`case`", "`match` の腕", "`_` の腕", "`else if`"].map fun t => (t, zeroThenGiven k) },
  -- `must` のブロックと、`defer` のブロック（`defer` は、呼び出し元へ結果を渡せるように、グローバル変数へ書く）
  { name := "block", kinds := mainKinds, calls := fun name _ => [s!"{name}()", s!"g_{name}", s!"{name}()", s!"g_{name}"]
    decls := fun name k => [s!"string g_{name} = \"\";", fn s!"string {name}()" (["string r = \"\";", "defer {"] ++
      inner ([s!"{k.type} v;", s!"string before = {k.text}(v);"] ++ k.put ++ [s!"g_{name} = before + \" \" + {k.text}(v);"]) ++ ["}", "must {"] ++
      inner ([s!"{k.type} w;", s!"string before = {k.text}(w);"] ++ k.put "w" ++ [s!"r = before + \" \" + {k.text}(w);"]) ++ ["}", "return r;"])]
    expect := fun k => ["1回目の `must`", "1回目の `defer`", "2回目の `must`", "2回目の `defer`"].map fun t => (t, zeroThenGiven k) },
  -- メソッド
  { name := "method", kinds := mainKinds, calls := fun name _ => [s!"m_{name}.run()", s!"m_{name}.run()"]
    decls := fun name k => [s!"struct M_{name} \{ int n; }", fn s!"impl M_{name}" (["string run() {"] ++ inner ([s!"{k.type} v;"] ++ readThenWrite k) ++ ["}"]),
      s!"M_{name} m_{name} = M_{name} \{ n: 1 };"]
    expect := bothTimes zeroThenGiven },
  -- 再帰（呼び出しごとに、別のゼロ値で始まる）
  { name := "recursion", kinds := mainKinds, calls := fun name _ => [s!"{name}(2)"]
    decls := fun name k => [fn s!"string {name}(int n)" ([s!"{k.type} v;", s!"string before = {k.text}(v);"] ++ k.put ++
      ["string deeper = \"\";", "if (n > 0) {", s!"    deeper = {name}(n - 1);", "}", s!"return before + \" \" + deeper + {k.text}(v) + \" \";"])]
    expect := fun k => [("3段の呼び出し", s!"{k.zero} {k.zero} {k.zero} {k.given} {k.given} {k.given} ")] },
  -- ジェネリック構造体のメソッドの `T z;`
  { name := "generic_method", kinds := mainKinds, calls := fun name k => [s!"{k.text}({name}())", s!"{k.text}({name}())"]
    decls := fun name k => ["struct Cell<T> { T v; }", "impl<T> Cell<T> {\n    T fresh() {\n        T z;\n        return z;\n    }\n}",
      fn s!"{k.type} {name}()" [s!"Cell<{k.type}> c;", s!"c.v = {k.source};", "return c.fresh();"]]
    expect := bothTimes (·.zero) },
  -- ジェネリック構造体のフィールド
  { name := "generic_field", kinds := mainKinds, calls := twice
    decls := fun name k => ["struct Two<A, B> { A a; B b; }", fn s!"string {name}()" [
      s!"Two<{k.type}, long> p;", s!"Two<tiny, {k.type}> q;", s!"string before = {k.text}(p.a) + \" \{p.b} \{q.a} \" + {k.text}(q.b);",
      s!"p.a = {k.source};", s!"q.b = {k.source};", s!"return before + \" \" + {k.text}(p.a) + \" \" + {k.text}(q.b);"]]
    expect := bothTimes fun k => s!"{k.zero} 0 0 {k.zero} {k.given} {k.given}" },
  -- フィールドを省いた構造体リテラル
  { name := "omitted", kinds := mainKinds, calls := twice
    decls := fun name k => [holder k, fn s!"string {name}()" [
      s!"In_{k.tag} h = In_{k.tag} \{ back: 2, front: 1 };", s!"string before = {k.text}(h.v);", s!"h.v = {k.source};",
      s!"h = In_{k.tag} \{ front: 3, back: 4 };", s!"return before + \" \" + {k.text}(h.v) + \" \{h.front} \{h.back}\";"]]
    expect := bothTimes fun k => s!"{k.zero} {k.zero} 3 4" },
  -- 関数から返したゼロ値
  { name := "returned", kinds := mainKinds, calls := fun name k => [s!"{k.text}({name}())", s!"{k.text}({name}())"]
    decls := fun name k => [fn s!"{k.type} {name}()" [s!"{k.type} v;", "return v;"]]
    expect := bothTimes (·.zero) },
  -- ラムダの中（ラムダの本体から関数を呼び出さずに、値を返す）
  { name := "lambda", kinds := mainKinds.filter fun k => k.type.all Char.isAlphanum && k.family != .slice
    calls := fun name k => [s!"{k.text}({name}())", s!"{k.text}({name}())"]
    decls := fun name k => [fn s!"{k.type} {name}()" [s!"const {k.type}*(int) f = (int n) => \{ {k.type} v; return v; };", "return f(9);"]]
    expect := bothTimes (·.zero) },
  -- 構造体の配列の要素のフィールドと、構造体の中の構造体のフィールド
  { name := "nested", kinds := mainKinds, calls := twice
    decls := fun name k => [holder k, s!"struct Out_{k.tag} \{ tiny head; In_{k.tag}[2] rows; In_{k.tag} one; }", fn s!"string {name}()" [
      s!"Out_{k.tag} o;", s!"string before = \"\{o.head} \" + {k.text}(o.rows[0].v) + \" \" + {k.text}(o.rows[1].v) + \" \" + {k.text}(o.one.v);",
      s!"o.rows[1].v = {k.source};", s!"return before + \" \" + {k.text}(o.rows[0].v) + \" \" + {k.text}(o.rows[1].v) + \" \" + {k.text}(o.one.v) + \" \{o.rows[1].back}\";"]]
    expect := bothTimes fun k => s!"0 {k.zero} {k.zero} {k.zero} {k.zero} {k.given} {k.zero} 0" },
  -- ポインタ越しに読み書きする
  { name := "address", kinds := mainKinds.map fun k => if k.tag == "points" then k.byName "Spots" else k
    calls := twice
    decls := fun name k => [fn s!"void put_{name}({k.type}* p)" [s!"*p = {k.source};"], fn s!"string {name}()" [
      s!"{k.type} v;", s!"{k.type}* p = &v;", s!"string before = {k.text}(*p);", s!"put_{name}(&v);", s!"return before + \" \" + {k.text}(v);"]]
    expect := bothTimes zeroThenGiven } ]

end CmVerify.Items.Cm.Life01
