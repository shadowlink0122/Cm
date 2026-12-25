import CmVerify.Items.Cm.Conv07.Script

/-!
# CM-CONV-07 の使う場所

固定長の配列（と配列リテラル）をスライスへ変換する場所ごとの、検査の形を置く。

- 文書が変換を定めている場所（宣言の初期化と、スライスの仮引数）の形は、`initShape` などの関数である（全ての要素の型と、変換元の全ての経路で使う）
- それ以外の場所は、表 `places` に並べる（設計の文書の「使う場所の一覧」の番号を持つ）
  - `wide` を持つ場所は、文書が変換を定めている場所であり、全ての要素の型で確かめる（ユニオンのスライスの変種への、`as` による格納）
  - `fixed` も `wide` も持たない場所は、少数の要素の型で確かめる（配列がスライスとして読み誤られない場所なので、配列の中身を決まった値にしなくてよい）
  - `fixed` を持つ場所は、今のコンパイラでは変換が入らない場所である
    - 変換されなかった配列をスライスとして読んだときの出力が、動かすたびに変わらないように、要素の型を `int`、長さを4、中身を決まった値にする
    - 配列へのポインタがスライスへのポインタとして読まれると、長さは配列の3つ目の要素の値になるので、3つ目の要素を、期待する長さと違う値にする（要素は出力されない）
    - 配列のバイトそのものがスライスへのポインタとして読まれることもあるので、先頭の2つの要素を `0` にする（ヌルのスライスの長さ `0` が読まれる）
    - ユニオンとして読まれる場所では、先頭の要素がタグとして読まれるので、先頭の要素を、どの変種のタグでもない値にする
  - 配列リテラルを直接書く経路は、リテラルの要素の型をどこから決めるかを定めた文書が無い場所では、リテラルだけで要素の型が決まる `int` と `string` に限る（`litElems`）
- ひな形の中の目印（`@SRC` など）の意味は、`Script.lean` の `Ctx.fill` にある
-/

namespace CmVerify.Items.Cm.Conv07

open CmVerify.Gen
open CmVerify.Spec

/-- スライスの要素を書き換える位置（2つ目の要素。長さが1のときは先頭） -/
def pokeAt (c : Ctx) : Nat := if c.n ≥ 2 then 1 else 0

/--
宣言の初期化（`PL-01`）。

1. 変換の前後に変数を置いて、スライスを宣言する
2. スライスと、前後の変数を出力する
3. 配列へ書ける経路では、配列の要素を書き換えてから、スライスと配列を出力する（スライスは変わらない）
4. スライスの要素を書き換え、`push` してから、スライスと配列を出力する（配列は変わらない）
-/
def initShape (c : Ctx) : Built :=
  let s := Out.sl 0 (c.view "s")
  let g := guard2 "before" "after"
  { acts :=
      [ .conv (["int before = 11;", "@SLICE s = @SRC;", "int after = 22;"].map c.fill),
        .out [g, s] "変換したスライスと、前後に置いた変数" ] ++
      c.follow [g, s] ++
      [ .wrSl 0 (pokeAt c) (c.alt 1) [s!"s[{pokeAt c}] = alt[1];"],
        .push 0 (c.alt 2) ["s.push(alt[2]);"],
        .out ([g, s] ++ c.arrOut) "スライスの要素を書き換えて、`push` した後" ] }

/-- 同じ配列を2回変換する形（`PL-01`）。片方の要素を書き換え、もう片方へ `push` しても、互いに変わらない -/
def twiceShape (c : Ctx) : Built :=
  let s := Out.sl 0 (c.view "s")
  let t := Out.sl 1 (c.view "t")
  { acts :=
      [ .conv [c.fill "@SLICE s = @SRC;"], .conv [c.fill "@SLICE t = @SRC;"],
        .out [s, t] "同じ配列から変換した2つのスライス",
        .wrSl 0 (pokeAt c) (c.alt 1) [s!"s[{pokeAt c}] = alt[1];"],
        .push 1 (c.alt 2) ["t.push(alt[2]);"],
        .out ([s, t] ++ c.arrOut) "片方の要素を書き換えて、もう片方へ `push` した後" ] }

/-- スライスの仮引数へ渡す形（`PL-04`）。呼び出しのたびに変換される -/
def argShape (c : Ctx) : Built := fresh c [] [] "@SHOW(@SRC, @LEN)"

/-- スライスの仮引数へ渡し、呼び出し先が返したスライスを持ち続ける形（`PL-04`） -/
def argKeepShape (c : Ctx) : Built :=
  held c ["@SLICE keep_@G(@SLICE v) { return v; }"] [] ["@SLICE got = keep_@G(@SRC);"] "got"

/-- 呼び出し先が、受け取ったスライスの要素を書き換えて `push` する形（`PL-04`）。呼び出し元の配列は変わらない -/
def argPokeShape (c : Ctx) : Built :=
  { decls := [c.fill "string poke_@G(@SLICE v, @T x, @T y, int n) { v[0] = x; v.push(y); return @SHOW(v, n); }"],
    acts :=
      [ .conv [], .wrSl 0 0 (c.alt 1) [],
        .push 0 (c.alt 2) [c.fill s!"string got = poke_@G(@SRC, alt[1], alt[2], {c.n + 1});"],
        .out ([.sl 0 fun _ => "got"] ++ c.arrOut) "呼び出し先で書き換えたスライスと、呼び出し元の配列" ] }

/-- 文書が変換を定めている場所の形（名前の頭、形） -/
def documented : List (String × (Ctx → Built)) :=
  [("init", initShape), ("twice", twiceShape), ("arg", argShape), ("arg_keep", argKeepShape), ("arg_poke", argPokeShape)]

/-- 使う場所 -/
structure Place where
  /-- 名前（組み合わせの名前の頭） -/
  name : String
  /-- 設計の文書の「使う場所の一覧」の番号 -/
  pl : String
  /-- まとまりを分ける語（同じ語の場所を、要素の型ごとに1つのまとまりにする） -/
  group : String
  /-- 検査の形 -/
  shape : Ctx → Built
  /-- 変換元の経路 -/
  srcs : List Src := [.param, .lit]
  /-- 変換元の経路が形で決まっていて、名前に経路の語を付けないかどうか -/
  bare : Bool := false
  /-- 変換が入らない場所で使う、決まった配列の中身（要素の型は `int` だけにする） -/
  fixed : Option (List Int) := none
  /-- 配列リテラルを直接書く経路で使う要素の型 -/
  litElems : List Elem := Elem.few
  /-- 全ての要素の型で確かめるかどうか（文書が変換を定めている場所） -/
  wide : Bool := false

/--
変換されなかった配列をスライスとして読んでも、出力が決まる中身。

- 配列へのポインタがスライスへのポインタとして読まれると、長さは3つ目の要素の値 `30` になる
- 配列のバイトそのものがスライスへのポインタとして読まれると、先頭の8バイトが `0` なので、ヌルのスライスの長さ `0` になる
-/
def unconverted : Option (List Int) := some [0, 0, 30, 40]

/-- 変換されなかった配列がユニオンとして読まれたときに、先頭の要素の値 `10` が、どの変種のタグでもない中身 -/
def asTag : Option (List Int) := some [10, 20, 30, 40]

/-- ユニオンの変数のタグの位置へ書き込まれても、他の領域へ書き込まれない、要素が1つの中身 -/
def asTagOnly : Option (List Int) := some [10]

/-- 配列リテラルの要素の型が、期待するスライスの要素の型と同じになる型（リテラルの要素の型をどこから決めるかを定めた文書が無い場所で使う） -/
def plainLit : List Elem := [.int .int, .text]

/-- 何行かに分けて書く宣言 -/
def block (lines : List String) : String := "\n".intercalate lines

/-- スライスを受け取るメソッドを持つ構造体 -/
def methodDecl : String := block [
  "struct Mb_@G { int pad; }",
  "impl Mb_@G {",
  "    string take(@SLICE v, int n) { return @SHOW(v, n); }",
  "    @SLICE keep(@SLICE v) { return v; }",
  "}" ]

/-- スライスを受け取る静的メソッドを持つ構造体 -/
def staticDecl : String := block [
  "struct St_@G { int pad; }",
  "impl St_@G {",
  "    static string first(@SLICE v, int n) { return @SHOW(v, n); }",
  "    static string second(int n, @SLICE v) { return @SHOW(v, n); }",
  "}" ]

/-- スライスを受け取るコンストラクタを持つ構造体（受け取ったスライスを、コンストラクタの中で1行にしてフィールドへ入れる） -/
def ctorDecl : String := block [
  "struct Ct_@G { int before; string seen; int after; }",
  "impl Ct_@G {",
  "    self(@SLICE v, int n) { self.before = 11; self.seen = @SHOW(v, n); self.after = 22; }",
  "    overload self(int k, @SLICE v, int n) { self.before = k; self.seen = @SHOW(v, n); self.after = 22; }",
  "}" ]

/-- スライスを受け取るメソッドを持つインターフェースと、その実装 -/
def takerDecl : String := block [
  "interface Taker_@G { string take(@SLICE v, int n); }",
  "struct Im_@G { int pad; }",
  "impl Im_@G for Taker_@G {",
  "    string take(@SLICE v, int n) { return @SHOW(v, n); }",
  "}" ]

/-- フィールドの配列をスライスとして返すメソッドを持つインターフェースと、その実装 -/
def giverDecl : String := block [
  "interface Giver_@G { @SLICE give(); }",
  "struct Ig@N_@G { int before; @ARRAY cells; int after; }",
  "impl Ig@N_@G for Giver_@G {",
  "    @SLICE give() { return self.cells; }",
  "}" ]

/-- スライスを受け取る関数と、その関数へのポインタの型 -/
def takeFnDecls : List String :=
  [ "typedef Sl_@G = @SLICE;", "typedef TakeFn_@G = string*(Sl_@G, int);",
    "string take_@G(@SLICE v, int n) { return @SHOW(v, n); }" ]

/-- スライスのフィールドを持つ構造体 -/
def recDecl : String := "struct Rec_@G { int before; @SLICE target; int after; }"

/-- 型パラメータの型の値を持つ、ジェネリック構造体 -/
def shelfDecl : String := block [
  "struct Shelf<T> { int before; T v; int after; }",
  "impl<T> Shelf<T> {",
  "    void set(T nv) { self.v = nv; }",
  "    T get() { return self.v; }",
  "}" ]

/-- 型パラメータを要素の型にしたスライスを持つ、ジェネリック構造体 -/
def rackDecl : String := block [
  "struct Rack<T> { int before; T[] v; int after; }",
  "impl<T> Rack<T> {",
  "    void put(T[] x) { self.v = x; }",
  "}" ]

/-- スライスのペイロードを持つenumと、ペイロードを1行にする関数 -/
def enumDecls : List String :=
  [ "typedef Sl_@G = @SLICE;", "enum En_@G { Hold(Sl_@G), Empty }",
    block [
      "string open_en_@G(En_@G c, int n) {",
      "    match (c) {",
      "        En_@G::Hold(v) => { return @SHOW(v, n); }",
      "        En_@G::Empty => { return \"empty\"; }",
      "    }",
      "    return \"none\";",
      "}" ] ]

/-- `Option` のペイロードのスライスを1行にする関数 -/
def optionDecl : String := block [
  "string open_opt_@G(Option<@SLICE> o, int n) {",
  "    match (o) {",
  "        Option::Some(v) => { return @SHOW(v, n); }",
  "        Option::None => { return \"none\"; }",
  "    }",
  "    return \"other\";",
  "}" ]

/-- `Result` のペイロードのスライスを1行にする関数 -/
def resultDecl : String := block [
  "string open_res_@G(Result<@SLICE, string> r, int n) {",
  "    match (r) {",
  "        Result::Ok(v) => { return @SHOW(v, n); }",
  "        Result::Err(m) => { return \"err\"; }",
  "    }",
  "    return \"other\";",
  "}" ]

/-- スライスの変種を持つユニオンと、変種のスライスを1行にする関数 -/
def unionDecls : List String :=
  [ "typedef Un_@G = @SLICE | string;",
    block [
      "string open_un_@G(Un_@G u, int n) {",
      "    if (u is @SLICE) {",
      "        @SLICE xs = u as @SLICE;",
      "        return @SHOW(xs, n);",
      "    }",
      "    return \"other\";",
      "}" ] ]

/-- 先に `string` の変種が入っているユニオンの変数へ代入する形（`PL-18`） -/
def unionAssign (c : Ctx) : Built :=
  let x := Out.sl 0 (c.call "open_un_@G(u, @LEN)")
  { decls := unionDecls.map c.fill,
    acts :=
      [ .code [c.fill "Un_@G u = \"x\";"],
        .out [.fixed (c.fill "open_un_@G(u, 0)") "other"] "先に入れた値",
        .conv [c.fill "u = @SRC;"], .out [x] "変換したスライス" ] ++ c.follow [x] }

/-- 変換したスライスと、変換していないもう1つのスライスを並べて出力する形（配列リテラルの要素、`match`、三項演算子） -/
def paired (c : Ctx) (pre conv after : List String) (first second : String) : Built :=
  let x := Out.sl 0 (c.view first)
  let y := Out.slOf (c.other c.n) (c.view second)
  { acts := [.code (pre.map c.fill), .conv (conv.map c.fill), .code (after.map c.fill),
             .out [x, y] "変換したスライスと、もう1つのスライス"] ++ c.follow [x, y] }

/-- もう1つの配列を宣言する文 -/
def otherArray (c : Ctx) : String := s!"{c.e.arrayTy c.n} b2 = {c.e.arrLit (c.other c.n)};"

/-- 要素が1つの、先に入れておくスライスの中身 -/
def oldOne (c : Ctx) : List Atom := c.other 1

/-- 要素が配列より1つ多い、先に入れておくスライスの中身 -/
def oldLong (c : Ctx) : List Atom := c.other (c.n + 1)

/-- スライスを要素に持つ固定長の配列のフィールドを持つ構造体 -/
def rowsDecl : String := "struct Rows_@G { int before; @SLICE[2] pair; int after; }"

/--
スライスを要素に持つ固定長の配列のフィールドの、2つ目の要素へ代入する形。

- `ty` は構造体の名前、`pre` は代入の前に置く文、`store` は代入する文である
- 代入していない1つ目の要素と、フィールドの前後に置いた値が変わらないことも確かめる
-/
def fieldElem (c : Ctx) (decls : List String) (ty : String) (pre store : List String) : Built :=
  let x := Out.sl 0 (c.view "p1")
  let y := Out.slOf (oldOne c) (c.view "p0")
  let g := guard2 "r.before" "r.after"
  { decls := decls.map c.fill,
    acts :=
      [ .code (([s!"@SLICE one = {c.e.arrLit (oldOne c)};", ty ++ " r = {before: 11, pair: [one, one], after: 22};"] ++
                pre).map c.fill),
        .conv (store.map c.fill),
        .code (["@SLICE p0 = r.pair[0];", "@SLICE p1 = r.pair[1];"].map c.fill),
        .out [g, x, y] "代入した要素と、代入していない要素" ] ++ c.follow [g, x, y] }

/-- 使う場所の表 -/
def places : List Place := [
  -- PL-02 ローカル変数への代入
  { name := "assign_empty", pl := "PL-02", group := "main",
    shape := fun c => stored c [] ["@SLICE s = [];"] "s" [] ["s = @SRC;"] },
  { name := "assign_short", pl := "PL-02", group := "main",
    shape := fun c => stored c [] ["@SLICE s = [];", "s.push(alt[2]);"] "s" [c.alt 2] ["s = @SRC;"] },
  { name := "assign_long", pl := "PL-02", group := "main",
    shape := fun c => stored c [] [s!"@SLICE s = {c.e.arrLit (oldLong c)};"] "s" (oldLong c) ["s = @SRC;"] },
  -- PL-05 関数の戻り値
  { name := "ret", pl := "PL-05", group := "main", srcs := [.param],
    shape := fun c => held c ["@SLICE give@N_@G(@ARRAY x) { return x; }"] [] ["@SLICE got = give@N_@G(@SRC);"] "got" },
  { name := "ret_local", pl := "PL-05", group := "main", srcs := [.lit], bare := true,
    shape := fun c =>
      held c ["@SLICE made_@CASE() { @ARRAY loc = @SRC; return loc; }"] [] ["@SLICE got = made_@CASE();"] "got" },
  { name := "ret_direct", pl := "PL-05", group := "main", srcs := [.lit], bare := true,
    shape := fun c => held c ["@SLICE direct_@CASE() { return @SRC; }"] [] ["@SLICE got = direct_@CASE();"] "got" },
  -- PL-06 メソッドの実引数と戻り値
  { name := "method_arg", pl := "PL-06", group := "main", litElems := plainLit,
    shape := fun c => fresh c [methodDecl] ["Mb_@G m = {pad: 1};"] "m.take(@SRC, @LEN)" },
  { name := "method_keep", pl := "PL-06", group := "main", litElems := plainLit,
    shape := fun c => held c [methodDecl] ["Mb_@G m = {pad: 1};"] ["@SLICE got = m.keep(@SRC);"] "got" },
  { name := "method_ret", pl := "PL-06", group := "main", srcs := [.param],
    shape := fun c =>
      held c [block ["struct Mr@N_@G { int pad; }", "impl Mr@N_@G {", "    @SLICE give(@ARRAY x) { return x; }", "}"]]
        ["Mr@N_@G m = {pad: 1};"] ["@SLICE got = m.give(@SRC);"] "got" },
  { name := "method_ret_self", pl := "PL-06", group := "main",
    shape := fun c =>
      held { c with w := some "m.cells", r := some "m.cells" }
        [block ["struct Mf@N_@G { int before; @ARRAY cells; int after; }", "impl Mf@N_@G {",
                "    @SLICE cells_of() { return self.cells; }", "}"]]
        ["Mf@N_@G m = {before: 11, cells: @SRC, after: 22};"] ["@SLICE got = m.cells_of();"] "got"
        [guard2 "m.before" "m.after"] },
  -- PL-07 静的メソッドとコンストラクタの実引数
  { name := "static_arg1", pl := "PL-07", group := "static", fixed := unconverted,
    shape := fun c => fresh c [staticDecl] [] "St_@G::first(@SRC, @LEN)" false },
  { name := "static_arg2", pl := "PL-07", group := "static",
    shape := fun c => fresh c [staticDecl] [] "St_@G::second(@LEN, @SRC)" },
  { name := "ctor_arg1", pl := "PL-07", group := "ctor", fixed := unconverted,
    shape := fun c =>
      heldBy c [ctorDecl] [] ["Ct_@G made(@SRC, @N);"] "made.seen" [guard2 "made.before" "made.after"] false },
  { name := "ctor_arg2", pl := "PL-07", group := "ctor", fixed := unconverted,
    shape := fun c =>
      heldBy c [ctorDecl] [] ["Ct_@G made(11, @SRC, @N);"] "made.seen" [guard2 "made.before" "made.after"] false },
  { name := "ctor_expr", pl := "PL-07", group := "ctor", fixed := unconverted,
    shape := fun c =>
      heldBy c [ctorDecl] [] ["Ct_@G made = Ct_@G(@SRC, @N);"] "made.seen" [guard2 "made.before" "made.after"] false },
  -- PL-08 インターフェース経由の呼び出しの実引数と戻り値
  { name := "iface_arg", pl := "PL-08", group := "iface", fixed := unconverted,
    shape := fun c => fresh c [takerDecl] ["Im_@G m = {pad: 1};", "Taker_@G t = m;"] "t.take(@SRC, @LEN)" false },
  { name := "iface_ret", pl := "PL-08", group := "iface",
    shape := fun c =>
      held { c with w := some "m.cells", r := some "m.cells" } [giverDecl]
        ["Ig@N_@G m = {before: 11, cells: @SRC, after: 22};", "Giver_@G t = m;"] ["@SLICE got = t.give();"] "got" },
  -- PL-09 関数ポインタ経由の呼び出しの実引数と戻り値
  { name := "fnptr_local_arg", pl := "PL-09", group := "fnptr",
    shape := fun c => fresh c takeFnDecls ["TakeFn_@G f = take_@G;"] "f(@SRC, @LEN)" },
  { name := "fnptr_param_arg", pl := "PL-09", group := "fnptr",
    shape := fun c =>
      if c.lit then
        fresh c (takeFnDecls ++ ["string via_@CASE(TakeFn_@G f, int n) { return f(@SRC, n); }"]) []
          "via_@CASE(take_@G, @LEN)"
      else
        fresh c (takeFnDecls ++ ["string via@N_@G(TakeFn_@G f, @ARRAY x, int n) { return f(x, n); }"]) []
          "via@N_@G(take_@G, @SRC, @LEN)" },
  { name := "fnptr_ret", pl := "PL-09", group := "fnptr", srcs := [.lit], bare := true,
    shape := fun c =>
      held c ["typedef Sl_@G = @SLICE;", "typedef GiveFn_@G = Sl_@G*();",
              "@SLICE made_@CASE() { @ARRAY loc = @SRC; return loc; }"]
        ["GiveFn_@G f = made_@CASE;"] ["@SLICE got = f();"] "got" },
  -- PL-10 ラムダの実引数と戻り値（ラムダの仮引数の型に後置の `[]` を書くと構文エラーになるので、スライスの型に別名を付けて書く）
  { name := "lambda_arg", pl := "PL-10", group := "lambda",
    shape := fun c =>
      held c ["typedef Sl_@G = @SLICE;"] ["auto f = (Sl_@G v) => v;"] ["@SLICE got = f(@SRC);"] "got" },
  { name := "lambda_ret", pl := "PL-10", group := "main", srcs := [.param], bare := true,
    shape := fun c => held c [] ["auto f = (int k) => @SRC;"] ["@SLICE got = f(0);"] "got" },
  -- PL-11 ジェネリック関数の実引数と戻り値
  { name := "generic_fixed", pl := "PL-11", group := "generic",
    shape := fun c =>
      fresh c ["<T> string fixed_@G(T pad, @SLICE v, int n) { return @SHOW(v, n); }"] [] "fixed_@G(1, @SRC, @LEN)" },
  { name := "generic_slice", pl := "PL-11", group := "generic", srcs := [.param], bare := true,
    shape := fun c => held c ["<T> T[] gkeep(T[] v) { return v; }"] [] ["@SLICE got = gkeep(@SRC);"] "got" },
  { name := "generic_slice_bound", pl := "PL-11", group := "generic",
    shape := fun c =>
      held c ["<T> T[] gpick(T pad, T[] v) { return v; }"] [] ["@SLICE got = gpick(alt[0], @SRC);"] "got" },
  { name := "generic_bound", pl := "PL-11", group := "generic", srcs := [.param],
    shape := fun c =>
      held c ["<T> T second_of(T first, T second) { return second; }"] ["@SLICE lead = [];"]
        ["@SLICE got = second_of(lead, @SRC);"] "got" },
  { name := "generic_bound", pl := "PL-11", group := "generic-bound", srcs := [.lit], fixed := unconverted,
    shape := fun c =>
      held c ["<T> T second_of(T first, T second) { return second; }"] ["@SLICE lead = [];"]
        ["@SLICE got = second_of(lead, @SRC);"] "got" },
  { name := "generic_explicit", pl := "PL-11", group := "generic", srcs := [.param],
    shape := fun c =>
      held c ["typedef Sl_@G = @SLICE;", "<T> T ident_of(T x) { return x; }"] []
        ["@SLICE got = ident_of<Sl_@G>(@SRC);"] "got" },
  { name := "generic_explicit", pl := "PL-11", group := "generic-explicit", srcs := [.lit], fixed := unconverted,
    shape := fun c =>
      held c ["typedef Sl_@G = @SLICE;", "<T> T ident_of(T x) { return x; }"] []
        ["@SLICE got = ident_of<Sl_@G>(@SRC);"] "got" },
  { name := "generic_method", pl := "PL-11", group := "generic", srcs := [.param],
    shape := fun c =>
      heldBy c [shelfDecl] ["@SLICE lead = [];", "Shelf<@SLICE> b = {before: 11, v: lead, after: 22};"]
        ["b.set(@SRC);"] "@SHOW(b.get(), @LEN)" [guard2 "b.before" "b.after"] },
  { name := "generic_method", pl := "PL-11", group := "generic-method", srcs := [.lit], fixed := unconverted,
    shape := fun c =>
      heldBy c [shelfDecl] ["@SLICE lead = [];", "Shelf<@SLICE> b = {before: 11, v: lead, after: 22};"]
        ["b.set(@SRC);"] "@SHOW(b.get(), @LEN)" [guard2 "b.before" "b.after"] },
  { name := "generic_method_elem", pl := "PL-11", group := "generic-elem", fixed := unconverted,
    shape := fun c =>
      heldBy c [rackDecl] ["@SLICE lead = [];", "Rack<@T> g = {before: 11, v: lead, after: 22};"]
        ["g.put(@SRC);"] "@SHOW(g.v, @LEN)" [guard2 "g.before" "g.after"] false },
  { name := "generic_field", pl := "PL-11", group := "generic",
    shape := fun c =>
      held c [rackDecl] [] ["Rack<@T> g = {before: 11, v: @SRC, after: 22};"] "g.v" [guard2 "g.before" "g.after"] },
  { name := "generic_ret", pl := "PL-11", group := "generic", srcs := [.param], bare := true,
    shape := fun c =>
      held c ["<T> T[] as_slice@N(T[@N] x) { return x; }"] [] ["@SLICE got = as_slice@N(@SRC);"] "got" },
  -- PL-12 構造体リテラルのフィールド
  { name := "field_init", pl := "PL-12", group := "main",
    shape := fun c =>
      held c [recDecl] [] ["Rec_@G r = {before: 11, target: @SRC, after: 22};"] "r.target"
        [guard2 "r.before" "r.after"] },
  { name := "field_init_named", pl := "PL-12", group := "main",
    shape := fun c =>
      held c [recDecl] [] ["Rec_@G r = Rec_@G{before: 11, target: @SRC, after: 22};"] "r.target"
        [guard2 "r.before" "r.after"] },
  -- PL-13 フィールドへの代入
  { name := "field_assign", pl := "PL-13", group := "main",
    shape := fun c =>
      stored c [recDecl] [s!"Rec_@G r = \{before: 11, target: {c.e.arrLit (oldOne c)}, after: 22};"] "r.target"
        (oldOne c) ["r.target = @SRC;"] [guard2 "r.before" "r.after"] },
  -- PL-14 配列リテラルの要素
  { name := "slice_lit", pl := "PL-14", group := "nested",
    shape := fun c => paired c [otherArray c] ["@SLICE[] rows = [@SRC, b2];"] [] "rows[0]" "rows[1]" },
  { name := "array_lit", pl := "PL-14", group := "nested",
    shape := fun c =>
      paired c [otherArray c] ["@SLICE[2] pair = [@SRC, b2];"] ["@SLICE p0 = pair[0];", "@SLICE p1 = pair[1];"]
        "p0" "p1" },
  -- PL-15 配列とスライスの要素への代入（スライスを要素に持つ固定長の配列の要素）
  { name := "elem_assign", pl := "PL-15", group := "nested",
    shape := fun c =>
      let x := Out.sl 0 (c.view "p1")
      let y := Out.slOf (oldOne c) (c.view "p0")
      { acts :=
          [ .code ([s!"@SLICE one = {c.e.arrLit (oldOne c)};", "@SLICE[2] pair = [one, one];"].map c.fill),
            .conv [c.fill "pair[1] = @SRC;"],
            .code (["@SLICE p0 = pair[0];", "@SLICE p1 = pair[1];"].map c.fill),
            .out [x, y] "代入した要素と、代入していない要素" ] ++ c.follow [x, y] } },
  { name := "field_elem_assign", pl := "PL-15", group := "nested",
    shape := fun c => fieldElem c [rowsDecl] "Rows_@G" [] ["r.pair[1] = @SRC;"] },
  -- PL-16 スライスの `push` の実引数（スライスのスライスへの `push`）
  { name := "push", pl := "PL-16", group := "nested",
    shape := fun c => heldBy c [] ["@SLICE[] rows = [];"] ["rows.push(@SRC);"] "@SHOW(rows[0], @LEN)" },
  -- PL-17 enumのペイロード
  { name := "enum_payload", pl := "PL-17", group := "enum", fixed := unconverted,
    shape := fun c =>
      heldBy c enumDecls [] ["int before = 11;", "En_@G held = En_@G::Hold(@SRC);", "int after = 22;"]
        "open_en_@G(held, @LEN)" [guard2 "before" "after"] false },
  { name := "option_some", pl := "PL-17", group := "enum-option", fixed := unconverted,
    shape := fun c =>
      heldBy c [optionDecl] [] ["int before = 11;", "Option<@SLICE> held = Option::Some(@SRC);", "int after = 22;"]
        "open_opt_@G(held, @LEN)" [guard2 "before" "after"] false },
  { name := "result_ok", pl := "PL-17", group := "enum-result", fixed := unconverted,
    shape := fun c =>
      heldBy c [resultDecl] []
        ["int before = 11;", "Result<@SLICE, string> held = Result::Ok(@SRC);", "int after = 22;"]
        "open_res_@G(held, @LEN)" [guard2 "before" "after"] false },
  -- PL-18 ユニオンの変種
  { name := "union_init", pl := "PL-18", group := "union", litElems := plainLit,
    shape := fun c => heldBy c unionDecls [] ["Un_@G u = @SRC;"] "open_un_@G(u, @LEN)" },
  { name := "union_assign", pl := "PL-18", group := "union", srcs := [.param], shape := unionAssign },
  { name := "union_assign", pl := "PL-18", group := "union-assign", srcs := [.lit], fixed := asTagOnly,
    shape := unionAssign },
  { name := "union_ret", pl := "PL-18", group := "union", litElems := plainLit,
    shape := fun c =>
      if c.lit then
        heldBy c (unionDecls ++ ["Un_@G wrap_@CASE() { return @SRC; }"]) [] ["Un_@G u = wrap_@CASE();"]
          "open_un_@G(u, @LEN)"
      else
        heldBy c (unionDecls ++ ["Un_@G wrap_un@N_@G(@ARRAY x) { return x; }"]) [] ["Un_@G u = wrap_un@N_@G(@SRC);"]
          "open_un_@G(u, @LEN)" },
  { name := "union_cast", pl := "PL-18", group := "union", srcs := [.var, .param, .lit], litElems := plainLit,
    wide := true,
    shape := fun c => heldBy c unionDecls [] ["Un_@G u = @SRC as Un_@G;"] "open_un_@G(u, @LEN)" },
  { name := "union_arg", pl := "PL-18", group := "union-arg", srcs := [.param], fixed := asTag,
    shape := fun c => fresh c unionDecls [] "open_un_@G(@SRC, @LEN)" false },
  { name := "union_arg", pl := "PL-18", group := "union", srcs := [.lit], litElems := plainLit,
    shape := fun c => fresh c unionDecls [] "open_un_@G(@SRC, @LEN)" },
  -- PL-19 ポインタ経由の代入
  { name := "ptr_assign", pl := "PL-19", group := "ptr",
    shape := fun c =>
      stored c [] ["@SLICE loc = [];", "loc.push(alt[2]);", "@SLICE* ps = &loc;"] "loc" [c.alt 2] ["*ps = @SRC;"] },
  { name := "ptr_field_assign", pl := "PL-19", group := "ptr",
    shape := fun c =>
      stored c [recDecl]
        [s!"Rec_@G r = \{before: 11, target: {c.e.arrLit (oldOne c)}, after: 22};", "Rec_@G* rp = &r;"] "r.target"
        (oldOne c) ["rp->target = @SRC;"] [guard2 "r.before" "r.after"] },
  { name := "ptr_elem_assign", pl := "PL-19", group := "ptr",
    shape := fun c => fieldElem c [rowsDecl] "Rows_@G" ["Rows_@G* rp = &r;"] ["rp->pair[1] = @SRC;"] },
  -- PL-20 `self` のフィールドへの代入と、`self` の配列のフィールドの要素への代入
  { name := "self_field_assign", pl := "PL-20", group := "self",
    shape := fun c =>
      if c.lit then
        stored c
          [block ["struct Sq_@CASE { int before; @SLICE target; int after; }", "impl Sq_@CASE {",
                  "    void set() { self.target = @SRC; }", "}"]]
          [s!"Sq_@CASE r = \{before: 11, target: {c.e.arrLit (oldOne c)}, after: 22};"] "r.target" (oldOne c)
          ["r.set();"] [guard2 "r.before" "r.after"]
      else
        stored c
          [block ["struct Sf@N_@G { int before; @SLICE target; int after; }", "impl Sf@N_@G {",
                  "    void set(@ARRAY x) { self.target = x; }", "}"]]
          [s!"Sf@N_@G r = \{before: 11, target: {c.e.arrLit (oldOne c)}, after: 22};"] "r.target" (oldOne c)
          ["r.set(@SRC);"] [guard2 "r.before" "r.after"] },
  { name := "self_elem_assign", pl := "PL-20", group := "self",
    shape := fun c =>
      if c.lit then
        fieldElem c
          [block ["struct Sr_@CASE { int before; @SLICE[2] pair; int after; }", "impl Sr_@CASE {",
                  "    void set() { self.pair[1] = @SRC; }", "}"]]
          "Sr_@CASE" [] ["r.set();"]
      else
        fieldElem c
          [block ["struct Sr@N_@G { int before; @SLICE[2] pair; int after; }", "impl Sr@N_@G {",
                  "    void set(@ARRAY x) { self.pair[1] = x; }", "}"]]
          "Sr@N_@G" [] ["r.set(@SRC);"] },
  -- PL-21 グローバル変数の初期化と代入
  { name := "global_init", pl := "PL-21", group := "global", srcs := [.lit], bare := true,
    shape := fun c =>
      let s := Out.sl 0 (c.view "gs_@CASE")
      { decls := [c.fill "@SLICE gs_@CASE = @SRC;"],
        acts :=
          [ .conv [], .out [s] "変換したスライス",
            .wrSl 0 (pokeAt c) (c.alt 1) [c.fill s!"gs_@CASE[{pokeAt c}] = alt[1];"],
            .push 0 (c.alt 2) [c.fill "gs_@CASE.push(alt[2]);"],
            .out [s] "スライスの要素を書き換えて、`push` した後" ] } },
  { name := "global_init_array", pl := "PL-21", group := "global", srcs := [.global], bare := true,
    shape := fun c => held c ["@SLICE gs_@CASE = @SRC;"] [] [] "gs_@CASE" },
  { name := "global_init_call", pl := "PL-21", group := "global", srcs := [.call], bare := true,
    shape := fun c => held c ["@SLICE gs_@CASE = @SRC;"] [] [] "gs_@CASE" },
  { name := "global_assign", pl := "PL-21", group := "global",
    shape := fun c =>
      stored c [s!"@SLICE gs_@CASE = {c.e.arrLit (oldLong c)};"] [] "gs_@CASE" (oldLong c) ["gs_@CASE = @SRC;"] },
  -- PL-22 `static` 変数の初期化と代入
  { name := "static_init", pl := "PL-22", group := "staticvar", srcs := [.lit], bare := true,
    shape := fun c => held c [] [] ["static @SLICE kept = @SRC;"] "kept" },
  { name := "static_init_array", pl := "PL-22", group := "staticvar", srcs := [.param], bare := true,
    shape := fun c => held c [] [] ["static @SLICE kept = @SRC;"] "kept" },
  { name := "static_assign", pl := "PL-22", group := "staticvar",
    shape := fun c =>
      stored c [] [s!"static @SLICE kept = {c.e.arrLit (oldLong c)};"] "kept" (oldLong c) ["kept = @SRC;"] },
  -- PL-23 式形式の `match` のアームの値（どのアームも固定長の配列）
  { name := "match_same", pl := "PL-23", group := "match", litElems := plainLit,
    shape := fun c =>
      paired c [otherArray c, "int k1 = 1;", "int k2 = 2;"]
        ["@SLICE m1 = match (k1) {", "    1 => @SRC,", "    _ => b2,", "};"]
        ["@SLICE m2 = match (k2) {", "    1 => @SRC,", "    _ => b2,", "};"] "m1" "m2" },
  -- PL-24 三項演算子の分岐の値（どちらの分岐も固定長の配列）
  { name := "ternary_same", pl := "PL-24", group := "ternary", litElems := plainLit,
    shape := fun c =>
      paired c [otherArray c, "bool yes = true;", "bool no = false;"] ["@SLICE t1 = yes ? @SRC : b2;"]
        ["@SLICE t2 = no ? @SRC : b2;"] "t1" "t2" },
  -- PL-25 ラムダのキャプチャ（キャプチャした配列を、ラムダの中でスライスへ変換する）
  { name := "capture", pl := "PL-25", group := "main", srcs := [.param], bare := true,
    shape := fun c =>
      held c [] ["auto f = (int k) => { @SLICE inner = @SRC; return inner; };"] ["@SLICE got = f(0);"] "got" },
  -- PL-26 `for-in` のループ変数（配列の配列を、スライスのループ変数で回す）
  { name := "for_in", pl := "PL-26", group := "main",
    shape := fun c =>
      { acts :=
          [ .code [s!"{c.e.name}[{c.n}][2] grid = [{c.e.arrLit (c.other c.n)}, {c.src}];"],
            .say [c.fill s!"for (@SLICE row in grid) \{ println(@SHOW(row, {c.n})); }"]
              [Elem.render (SliceCopy.convert (c.other c.n)), Elem.render (SliceCopy.convert c.vals)]
              "ループ変数のスライス" ] } },
  -- PL-27 デフォルト引数（デフォルト値の式は、呼び出しのたびに呼び出し側で評価されるので、配列を書き換えた後の呼び出しでは、書き換えた後の中身が変換される）
  { name := "default_lit", pl := "PL-27", group := "main", srcs := [.lit], bare := true,
    shape := fun c =>
      fresh c ["string dflt_@CASE(int n, @SLICE v = @SRC) { return @SHOW(v, n); }"] [] "dflt_@CASE(@LEN)" },
  { name := "default_global", pl := "PL-27", group := "main", srcs := [.global], bare := true,
    shape := fun c =>
      fresh c ["string dflt_@CASE(int n, @SLICE v = @SRC) { return @SHOW(v, n); }"] [] "dflt_@CASE(@LEN)" },
  { name := "default_call", pl := "PL-27", group := "main", srcs := [.call], bare := true,
    shape := fun c =>
      fresh c ["string dflt_@CASE(int n, @SLICE v = @SRC) { return @SHOW(v, n); }"] [] "dflt_@CASE(@LEN)" } ]

namespace Place

/-- 組み合わせの名前 -/
def caseName (p : Place) (src : Src) (e : Elem) : String :=
  if p.bare then s!"{p.name}_{e.tag}" else s!"{p.name}_{src.word}_{e.tag}"

/-- 要素の型（変換が入らない場所は `int` だけ、文書が変換を定めている場所は全ての型、他の場所は少数の型） -/
def elems (p : Place) : List Elem :=
  if p.fixed.isSome then [.int .int] else if p.wide then Elem.all else Elem.few

/-- 1つの要素の型の検査 -/
def cases (p : Place) (e : Elem) : List ExecCase :=
  (p.srcs.filter fun src => src != .lit || p.litElems.contains e).map fun src =>
    match p.fixed with
    | some vals => mkCase (p.caseName src e) e vals.length src p.shape 0 (some (vals.map .n))
    | none => mkCase (p.caseName src e) e 3 src p.shape

end Place

-- 表の中の場所は、設計の文書の番号を持つ
#guard places.all fun p => p.pl.startsWith "PL-" && p.pl.length == 5
-- 変換が入らない場所の中身は、長さとして読まれる3つ目の要素が、配列の長さと違う
#guard places.all fun p =>
  match p.fixed with
  | some vals => vals.length == 1 || (vals.length == 4 && vals.getD 2 0 != 4)
  | none => true

end CmVerify.Items.Cm.Conv07
