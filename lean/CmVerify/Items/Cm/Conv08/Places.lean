import CmVerify.Items.Cm.Conv08.Script

/-!
# CM-CONV-08 の使う場所

固定長の配列をポインタへ変換する場所ごとの、検査の形を置く。

- 文書が変換を定めている場所（宣言の初期化と、ポインタの仮引数への実引数）の形は、`initShape` などの関数である（全ての要素の型で使う）
- それ以外の場所は、表 `places` に並べる（設計の文書の「使う場所の一覧」の番号を持つ）
  - `fixed` を持たない場所は、少数の要素の型で確かめる
  - `fixed` を持つ場所は、今のコンパイラでは、変換が入らない場所である（配列の中身のバイトがそのままポインタの値になるか、配列の一時的な複製を指すポインタになる）
    - 配列がポインタの大きさ（8バイト）より大きいと、ポインタの領域の外まで書き込まれるので、要素の型を `int`、長さを2にする（ちょうど8バイトになる）
    - 中身は `1` と `2` にする（ポインタとして読むと奇数になり、どの `int` の配列の先頭のアドレスとも等しくならない）
  - 関数の実引数（`PL-04`）へ変数の名前でない式を書く形は、今のコンパイラでは変換が入らないが、文書が変換を定めている場所なので、`fixed` を持たせずに、少数の要素の型で確かめる
- どの形も、ポインタ越しの読み書きを、ポインタが配列の先頭の要素のアドレスと等しいときだけ行う（等しくないときは、読みの欄が `apart` になり、書き込みは行われない）ので、変換が入らなくても、出力は動かすたびに変わらない
- ひな形の中の目印（`@SRC` など）の意味は、`Script.lean` の `Ctx.fill` にある
-/

namespace CmVerify.Items.Cm.Conv08

open CmVerify.Gen
open CmVerify.Spec

/--
宣言の初期化（`PL-01`）。

1. 配列で初期化したポインタを宣言する
2. `*p`、`p[i]`、`*(p + i)` で読んだ値と、配列と、前後に置いた値を出力する
3. 配列の先頭の要素を書き換えてから、ポインタ越しに読む（新しい値が読める）
4. `*p` と `*(p + i)` へ書いてから、配列を出力する（書いた値が配列に届く）
-/
def initShape (c : Ctx) : Built :=
  { acts :=
      [ .code [c.fill "@PTR p = @SRC;"],
        .out ([c.head "p", c.sub "p", c.off "p", c.shown] ++ c.guards) "変換したポインタ越しの読みと、配列と、前後に置いた値",
        .wrArr 0 [c.fill "@ARR[0] = @V;"],
        .out [c.head "p", c.sub "p", c.shown] "配列の先頭の要素を書き換えた後の、ポインタ越しの読み",
        .wrPtr 0 [c.fill "if (p == @WANT) { *p = @V; }"],
        .out [c.shown, c.head "p"] "`*p` へ書いた後の配列",
        .wrPtr c.last [c.fill "if (p == @WANT) { *(p + @LAST) = @V; }"],
        .out ([c.shown, c.off "p"] ++ c.guards) "`*(p + i)` へ書いた後の配列と、前後に置いた値" ] }

/-- 同じ配列を2回変換する形（`PL-01`）。2つのポインタは等しく、片方で書いた値が、もう片方から読める -/
def twiceShape (c : Ctx) : Built :=
  { acts :=
      [ .code [c.fill "@PTR p = @SRC;", c.fill "@PTR q = @SRC;", "bool same = p == q;"],
        .out [.same "same" Decay.decay, c.sub "p", c.sub "q"] "同じ配列から変換した2つのポインタ",
        .wrPtr 0 [c.fill "if (p == @WANT) { *p = @V; }"],
        .out [c.head "q", c.shown] "片方のポインタで書いた値を、もう片方から読む",
        .wrPtr c.last [c.fill "poke_sub_@G(q, @WANT, @LAST, @V);"],
        .out ([c.off "p", c.sub "q", c.shown] ++ c.guards) "もう片方のポインタの添字で書いた値を、最初のポインタから読む" ] }

/-- ポインタの仮引数へ渡す形（`PL-04`）。呼び出しのたびに、同じ配列の先頭を指すポインタが渡る -/
def argShape (c : Ctx) : Built :=
  { acts :=
      [ .out ([c.sub c.src, c.off c.src, c.head c.src, c.shown] ++ c.guards)
          "実引数で変換したポインタ越しの読みと、配列と、前後に置いた値",
        .wrArr c.second [c.fill s!"@ARR[{c.second}] = @V;"],
        .out [c.sub c.src, c.shown] "配列の要素を書き換えてから、もう一度渡したときの読み" ] }

/--
呼び出し先が、受け取ったポインタ越しに書く形（`PL-04`。チュートリアルの `fill_copy`、`fill_ptr`、`process` と同じ形）。

1. 固定長の配列の仮引数へ渡して、呼び出し先が要素へ代入する（呼び出し元の配列は変わらない）
2. ポインタの仮引数へ渡して、呼び出し先が `p[i]` へ書く（呼び出し元の配列が変わる）
3. 呼び出し先が `*(p + i)` へ書く
4. 呼び出し先が、ループで全ての要素へ書く
-/
def argFillShape (c : Ctx) : Built :=
  { acts :=
      [ .wrCopy 0 [c.fill "fill_copy@N_@G(@ARR, 0, @V);"],
        .out [c.shown] "固定長の配列の仮引数へ渡して、呼び出し先が書いた後の配列（変わらない）",
        .wrPtr 0 [c.fill "poke_sub_@G(@SRC, @WANT, 0, @V);"],
        .out [c.shown] "ポインタの仮引数へ渡して、呼び出し先が添字で書いた後の配列",
        .wrPtr c.last [c.fill "poke_off_@G(@SRC, @WANT, @LAST, @V);"],
        .out ([c.shown] ++ c.guards) "呼び出し先が `*(p + i)` で書いた後の配列",
        .fillPtr [c.fill "fill_all_@G(@SRC, @WANT, @N, @V);"],
        .out ([c.shown] ++ c.guards) "呼び出し先がループで全ての要素へ書いた後の配列" ] }

/-- ポインタの仮引数へ渡し、呼び出し先が返したポインタを持ち続ける形（`PL-04`） -/
def argKeepShape (c : Ctx) : Built :=
  { acts :=
      [ .code [c.fill "@PTR got = keep_@G(@SRC);"],
        .out [c.sub "got", c.shown] "呼び出し先が返したポインタ越しの読み",
        .wrArr c.last [c.fill "@ARR[@LAST] = @V;"],
        .out [c.off "got", c.shown] "配列の要素を書き換えた後の、返されたポインタ越しの読み",
        .wrPtr 0 [c.fill "if (got == @WANT) { *got = @V; }"],
        .out ([c.shown, c.head "got"] ++ c.guards) "返されたポインタ越しに書いた後の配列と、前後に置いた値" ] }

/-- 文書が変換を定めている場所の形（名前の頭、形） -/
def documented : List (String × (Ctx → Built)) :=
  [("init", initShape), ("twice", twiceShape), ("arg", argShape), ("arg_fill", argFillShape), ("arg_keep", argKeepShape)]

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
  /-- 変換元の種類 -/
  srcs : List Src := [.var]
  /-- 変換元の種類が形で決まっていて、名前に種類の語を付けないかどうか -/
  bare : Bool := true
  /-- 要素の型 -/
  elems : List Elem := Elem.few
  /-- 配列の長さ -/
  n : Nat := 3
  /-- 決まった配列の中身（今のコンパイラで、変換が入らない場所で使う） -/
  fixed : Option (List Int) := none

/-- 配列の中身のバイトがポインタとして読まれても、出力が決まる中身（ポインタとして読むと奇数になる） -/
def asBytes : Option (List Int) := some [1, 2]

/-- 何行かに分けて書く宣言 -/
def block (lines : List String) : String := "\n".intercalate lines

/-- ポインタの式 `ptr` が、配列の先頭の要素を指していることを確かめる段（読み、書き込み、前後に置いた値） -/
def probe (c : Ctx) (ptr : String) (extra : List Out := []) : List Act :=
  [ .out ([c.sub ptr, c.shown] ++ extra ++ c.guards) "変換したポインタ越しの読みと、配列",
    .wrPtr c.last [c.fill ("poke_off_@G(" ++ ptr ++ ", @WANT, @LAST, @V);")],
    .out ([c.shown, c.off ptr] ++ extra ++ c.guards) "変換したポインタ越しに書いた後の配列" ]

/-- 変換したポインタを、式 `ptr` で読める場所に持つ形（`pre` の文の中で変換が起こる） -/
def held (c : Ctx) (decls pre : List String) (ptr : String) (extra : List Out := []) : Built :=
  { decls := decls.map c.fill, acts := [.code (pre.map c.fill)] ++ probe c (c.fill ptr) extra }

/--
先に別の配列 `otherArr` を指すポインタが入っている場所へ、変換したポインタを入れる形。

1. 先に入っているポインタ越しに読む（先の代入が最適化で消えないようにする）
2. 変換して入れる（`store` の文）
3. 入れたポインタが、配列の先頭の要素を指していることを確かめる
-/
def stored (c : Ctx) (decls pre : List String) (ptr : String) (store : List String) (extra : List Out := [])
    (otherArr : String := "other") : Built :=
  let p := c.fill ptr
  { decls := decls.map c.fill,
    acts := [ .code (pre.map c.fill), .out ([c.subOther p (c.fill otherArr)] ++ extra) "先に入れたポインタ越しの読み",
              .code (store.map c.fill) ] ++ probe c p extra }

/-- 実引数で変換して読み、もう一度変換して書く形（`take` は読んだ行を返す式、`poke` は書く文） -/
def callShape (decls pre : List String) (take poke : String) (c : Ctx) : Built :=
  { decls := decls.map c.fill,
    acts := [ .code (pre.map c.fill),
              .out ([.sub (c.fill take), c.shown] ++ c.guards) "実引数で変換したポインタ越しの読みと、配列",
              .wrPtr c.last [c.fill poke],
              .out ([c.shown] ++ c.guards) "呼び出し先が、受け取ったポインタ越しに書いた後の配列" ] }

/-- ポインタを受け取るメソッドを持つ構造体 -/
def methodDecl : String := block [
  "struct Mb_@G { int pad; }",
  "impl Mb_@G {",
  "    string take(@PTR v, @PTR want, int n) { return sub_@G(v, want, n); }",
  "    void poke(@PTR v, @PTR want, int i, @T x) { if (v == want) { v[i] = x; } }",
  "}" ]

/-- ポインタを受け取る静的メソッドを持つ構造体 -/
def staticDecl : String := block [
  "struct St_@G { int pad; }",
  "impl St_@G {",
  "    static string first(@PTR v, @PTR want, int n) { return sub_@G(v, want, n); }",
  "    static string second(int n, @PTR v, @PTR want) { return sub_@G(v, want, n); }",
  "    static void poke_first(@PTR v, @PTR want, int i, @T x) { if (v == want) { v[i] = x; } }",
  "    static void poke_second(int i, @PTR v, @PTR want, @T x) { if (v == want) { v[i] = x; } }",
  "}" ]

/-- ポインタを受け取るコンストラクタを持つ構造体（読むコンストラクタと、書くコンストラクタ） -/
def ctorDecl : String := block [
  "struct Ct_@G { int before; string seen; int after; }",
  "impl Ct_@G {",
  "    self(@PTR v, @PTR want, int n) { self.before = 11; self.seen = sub_@G(v, want, n); self.after = 22; }",
  "    overload self(@PTR v, @PTR want, int i, @T x) { self.before = 11; self.seen = \"wrote\"; if (v == want) { v[i] = x; } self.after = 22; }",
  "}" ]

/-- コンストラクタの実引数で変換する形（`read` と `write` は、コンストラクタを呼び出す文） -/
def ctorShape (read write : String) (c : Ctx) : Built :=
  { decls := [c.fill ctorDecl],
    acts := [ .code [c.fill read],
              .out ([.sub "made.seen", c.shown, guard2 "made.before" "made.after"] ++ c.guards)
                "コンストラクタの実引数で変換したポインタ越しの読みと、配列",
              .wrPtr c.last [c.fill write],
              .out ([c.shown, .fixed "wrote.seen" "wrote"] ++ c.guards) "コンストラクタが、受け取ったポインタ越しに書いた後の配列" ] }

/-- ポインタを受け取るメソッドを持つインターフェースと、その実装 -/
def ifaceDecl : String := block [
  "interface Taker_@G {",
  "    string take(@PTR v, @PTR want, int n);",
  "    void poke(@PTR v, @PTR want, int i, @T x);",
  "}",
  "struct Ib_@G { int pad; }",
  "impl Ib_@G for Taker_@G {",
  "    string take(@PTR v, @PTR want, int n) { return sub_@G(v, want, n); }",
  "    void poke(@PTR v, @PTR want, int i, @T x) { if (v == want) { v[i] = x; } }",
  "}" ]

/-- インターフェースの仮引数を経由して、値渡しされた配列を渡す関数（変換は、この関数の中の呼び出しで起こる） -/
def ifaceViaDecl : String :=
  "string via_iface@N_@G(Taker_@G t, @ARRAY c) { return t.take(c, &c[0], @N); }"

/-- ポインタを受け取る関数の、関数ポインタの型と、書いたかどうかを返す関数 -/
def fnptrDecl : String := block [
  "typedef SubFn_@G = string*(@PTR, @PTR, int);",
  "typedef PokeFn_@G = int*(@PTR, @PTR, int, @T);",
  "int try_poke_@G(@PTR p, @PTR want, int i, @T v) { if (p == want) { p[i] = v; return 1; } return 0; }" ]

/-- 関数ポインタの仮引数を経由して、値渡しされた配列を渡す関数（変換は、この関数の中の呼び出しで起こる） -/
def fnptrViaDecl : String :=
  "string via_fn@N_@G(SubFn_@G f, @ARRAY c) { return f(c, &c[0], @N); }"

/-- ポインタのフィールドを持つ構造体 -/
def recDecl : String := "struct Rec_@G { int before; @PTR target; int after; }"

/-- もう1つの配列（先に入れておくポインタの指す先） -/
def otherLine : String := "@ARRAY other = @OTHER;"

/-- ポインタの配列のフィールドを持つ構造体 -/
def slotsDecl : String := "struct Slots_@G { int before; @PTR[2] slots; int after; }"

/-- ポインタの配列のフィールドを持つ構造体の値を用意する文（2つの要素は、もう1つの配列を指す） -/
def slotsLine : String := "Slots_@G m = {before: 11, slots: [&other[0], &other[0]], after: 22};"

/-- ポインタのペイロードを持つenumと、ペイロードのポインタを取り出す関数（ペイロードが無いときは `miss` を返す） -/
def enumDecl : String := block [
  "enum En_@G { Hold(@PTR), Empty }",
  "@PTR ptr_of_en_@G(En_@G v, @PTR miss) {",
  "    match (v) {",
  "        En_@G::Hold(p) => { return p; }",
  "        En_@G::Empty => { return miss; }",
  "    }",
  "    return miss;",
  "}" ]

/-- `Option` のペイロードのポインタを取り出す関数（`None` のときは `miss` を返す） -/
def optionDecl : String := block [
  "@PTR ptr_of_opt_@G(Option<@PTR> v, @PTR miss) {",
  "    match (v) {",
  "        Option::Some(p) => { return p; }",
  "        Option::None => { return miss; }",
  "    }",
  "    return miss;",
  "}" ]

/-- もう1つの配列を指すポインタと、分岐を選ぶ値を用意する文 -/
def branchLines : List String :=
  [otherLine, "@PTR po = &other[0];", "bool yes = true;", "bool no = false;", "int one = 1;", "int two = 2;"]

/-- ラムダがキャプチャした配列で、ラムダの中のポインタを初期化して読む形（`PL-25`。キャプチャは複製なので、読みだけを確かめる） -/
def captureShape (c : Ctx) : Built :=
  { acts :=
      [ .code [ c.fill "auto f = (int k) => { @PTR inner = @SRC; return inner[k]; };",
                c.fill "auto g = (int m) => { @PTR deep = @SRC; return *(deep + m); };",
                "string line = \"sub\";",
                c.fill "for (int i = 0; i < @N; i++) { " ++ c.e.append "f(i)" ++ " }",
                "string wide = \"off\";",
                c.fill "for (int j = 0; j < @N; j++) { " ++ c.e.append "g(j)" "wide" "2" ++ " }" ],
        .out [.sub "line", .off "wide", c.shown] "キャプチャした配列から変換したポインタ越しの読み" ] }

/-- `const` のポインタの宣言の初期化（`PL-01`）。読みだけを確かめる -/
def constPtrShape (c : Ctx) : Built :=
  { acts :=
      [ .code [ c.fill "const @PTR cp = @SRC;", c.fill "bool same = cp == @WANT;",
                "string line = \"sub\";",
                c.fill "for (int i = 0; i < @N; i++) { " ++ c.e.append "cp[i]" ++ " }" ],
        .out ([.same "same" (Decay.elemAddr 0), .sub "line", c.shown] ++ c.guards) "`const` のポインタ越しの読み",
        .wrArr c.second [c.fill s!"@ARR[{c.second}] = @V;"],
        .code [ "string wide = \"off\";",
                c.fill "for (int j = 0; j < @N; j++) { " ++ c.e.append "*(cp + j)" "wide" "2" ++ " }" ],
        .out [.off "wide", c.shown] "配列の要素を書き換えた後の、`const` のポインタ越しの読み" ] }

/-- `for` 文の初期化の宣言（`PL-01`）。ループの本体を1回だけ実行して確かめる -/
def forInitShape (c : Ctx) : Built :=
  { acts := [.code ["int turn = 0;", c.fill "for (@PTR it = @SRC; turn < 1; turn++) {"]] ++ probe c "it" ++ [.code ["}"]] }

/-- デフォルト引数（`PL-27`）。実引数を省いた呼び出しで、デフォルト値の配列が変換される -/
def defaultShape (c : Ctx) : Built :=
  { decls := [ c.fill "string dflt_@CASE(int n, @PTR v = @SRC) { return sub_@G(v, @WANT, n); }",
               c.fill "void dpoke_@CASE(int i, @T x, @PTR v = @SRC) { if (v == @WANT) { v[i] = x; } }" ],
    acts :=
      [ .out ([.sub (c.fill "dflt_@CASE(@N)"), c.shown] ++ c.guards) "デフォルト引数で変換したポインタ越しの読みと、配列",
        .wrArr 0 [c.fill "@ARR[0] = @V;"],
        .out [.sub (c.fill "dflt_@CASE(@N)"), c.shown] "配列の要素を書き換えてから、もう一度呼び出したときの読み",
        .wrPtr c.last [c.fill "dpoke_@CASE(@LAST, @V);"],
        .out ([c.shown] ++ c.guards) "呼び出し先が、デフォルト引数のポインタ越しに書いた後の配列" ] }

/-- 配列を自分で用意する形で、配列の中身を、先頭の要素のアドレス `want` 越しに読む欄 -/
def viaWant (c : Ctx) : Out := .sub (c.fill "sub_@G(want, want, @N)")

/-- 配列を自分で用意する形で、ポインタ `got` が、アドレス `want` の指す配列の先頭を指していることを確かめる段 -/
def probeWant (c : Ctx) : List Act :=
  [ .out [.sub (c.fill "sub_@G(got, want, @N)"), viaWant c] "変換したポインタ越しの読みと、配列",
    .wrPtr c.last [c.fill "poke_off_@G(got, want, @LAST, @V);"],
    .out [viaWant c, .off (c.fill "off_@G(got, want, @N)")] "変換したポインタ越しに書いた後の配列" ]

/-- `static` 変数の配列を返す関数（`PL-05`。`mode` が `0` のときは、先頭の要素のアドレスを返す） -/
def retStaticShape (c : Ctx) : Built :=
  { decls := [c.fill (block [
      "@PTR stat_@CASE(int mode) {",
      "    static @ARRAY sa = @LIT;",
      "    if (mode == 0) { return &sa[0]; }",
      "    return sa;",
      "}" ])],
    acts := [.code [c.fill "@PTR want = stat_@CASE(0);", c.fill "@PTR got = stat_@CASE(1);"]] ++ probeWant c }

/-- メソッドが、`self` のフィールドの配列を返す形（`PL-06`） -/
def methodRetShape (c : Ctx) : Built :=
  let c2 : Ctx := { c with arr := "m.cells", want := "&m.cells[0]", guards := [guard2 "m.before" "m.after"] }
  { decls := [c.fill (block [
      "struct Mr_@G { int before; @ARRAY cells; int after; }",
      "impl Mr_@G {",
      "    @PTR give() { return self.cells; }",
      "}" ])],
    acts := [.code [c.fill "Mr_@G m = {before: 11, cells: @LIT, after: 22};", c.fill "@PTR got = m.give();"]] ++
      probe c2 "got" }

/-- インターフェースの値を経由して呼び出したメソッドが、`self` のフィールドの配列を返す形（`PL-08`） -/
def ifaceRetShape (c : Ctx) : Built :=
  { decls := [c.fill (block [
      "interface Giver_@G {",
      "    @PTR own();",
      "    @PTR give();",
      "}",
      "struct Ig_@G { int before; @ARRAY cells; int after; }",
      "impl Ig_@G for Giver_@G {",
      "    @PTR own() { return &self.cells[0]; }",
      "    @PTR give() { return self.cells; }",
      "}" ])],
    acts := [.code [ c.fill "Ig_@G m = {before: 11, cells: @LIT, after: 22};", c.fill "Giver_@G t = m;",
                     c.fill "@PTR want = t.own();", c.fill "@PTR got = t.give();" ]] ++ probeWant c }

/-- メソッドの実引数（`PL-06`） -/
def methodArgShape : Ctx → Built :=
  callShape [methodDecl] ["Mb_@G m = {pad: 5};"] "m.take(@SRC, @WANT, @N)" "m.poke(@SRC, @WANT, @LAST, @V);"

/-- ポインタを経由して呼び出したメソッドの実引数（`PL-06`） -/
def methodArgPtrShape : Ctx → Built :=
  callShape [methodDecl] ["Mb_@G m = {pad: 5};", "Mb_@G* mp = &m;"]
    "mp->take(@SRC, @WANT, @N)" "mp->poke(@SRC, @WANT, @LAST, @V);"

/-- 静的メソッドの第2引数（`PL-07`） -/
def staticArg2Shape : Ctx → Built :=
  callShape [staticDecl] [] "St_@G::second(@N, @SRC, @WANT)" "St_@G::poke_second(@LAST, @SRC, @WANT, @V);"

/-- ローカルの関数ポインタを経由した呼び出しの実引数（`PL-09`） -/
def fnptrLocalShape (c : Ctx) : Built :=
  { decls := [c.fill fnptrDecl],
    acts := [ .code [c.fill "SubFn_@G f = sub_@G;", c.fill "PokeFn_@G g = try_poke_@G;"],
              .out ([.sub (c.fill "f(@SRC, @WANT, @N)"), c.shown] ++ c.guards)
                "関数ポインタを経由した呼び出しの実引数で変換したポインタ越しの読みと、配列",
              .wrPtr c.last [c.fill "int done = g(@SRC, @WANT, @LAST, @V);"],
              .out ([c.shown, .fixed "\"{done}\"" "1"] ++ c.guards) "呼び出し先が、受け取ったポインタ越しに書いた後の配列" ] }

/-- ラムダの実引数（`PL-10`。ラムダの本体では、関数を呼ばない） -/
def lambdaArgShape (c : Ctx) : Built := held c [] ["auto f = (@PTR v) => v;", "@PTR got = f(@SRC);"] "got"

/-- ジェネリック関数の、型パラメータを含まない仮引数への実引数（`PL-11`） -/
def genericFixedShape (c : Ctx) : Built :=
  held c ["<V> @PTR gfix_@G(V pad, @PTR v) { return v; }"] ["@PTR got = gfix_@G(7, @SRC);"] "got"

/-- 型引数を明示したジェネリック関数の、`V*` の仮引数への実引数（`PL-11`） -/
def genericExplicitShape (c : Ctx) : Built :=
  held c ["<V> V* gkeep(V* v) { return v; }"] ["@PTR got = gkeep<@T>(@SRC);"] "got"

/-- 他の実引数で型パラメータがポインタの型に決まった後の、型パラメータそのものの仮引数への実引数（`PL-11`） -/
def genericSecondShape (c : Ctx) : Built :=
  held c ["<V> V second_of(V first, V second) { return second; }"]
    [otherLine, "@PTR lead = &other[0];", "@PTR got = second_of(lead, @SRC);"] "got" [c.subOther "lead"]

/-- `V*` のフィールドと、`V*` の仮引数のメソッドを持つ、ジェネリック構造体 -/
def rackDecl : String := block [
  "struct Rack<V> { int before; V* held; int after; }",
  "impl<V> Rack<V> {",
  "    void set(V* x) { self.held = x; }",
  "}" ]

/-- ジェネリック構造体のメソッドの、`V*` の仮引数への実引数（`PL-11`） -/
def genericMethodShape (c : Ctx) : Built :=
  stored c [rackDecl] [otherLine, "Rack<@T> g = {before: 11, held: &other[0], after: 22};"] "g.held" ["g.set(@SRC);"]
    [guard2 "g.before" "g.after"]

/-- 型パラメータを含まないポインタの仮引数のメソッドを持つ、ジェネリック構造体 -/
def shelfDecl : String := block [
  "struct Shelf_@G<V> { int before; V pad; int after; }",
  "impl<V> Shelf_@G<V> {",
  "    string take(@PTR v, @PTR want, int n) { return sub_@G(v, want, n); }",
  "    void poke(@PTR v, @PTR want, int i, @T x) { if (v == want) { v[i] = x; } }",
  "}" ]

/-- ジェネリック構造体のメソッドの、型パラメータを含まないポインタの仮引数への実引数（`PL-11`） -/
def genericMethodFixedShape (c : Ctx) : Built :=
  let b := callShape [shelfDecl] ["Shelf_@G<long> g = {before: 11, pad: 5, after: 22};"]
    "g.take(@SRC, @WANT, @N)" "g.poke(@SRC, @WANT, @LAST, @V);" c
  { b with acts := b.acts ++ [.out [guard2 "g.before" "g.after"] "ジェネリック構造体のフィールドの前後の値"] }

/-- 変数の名前でない式を変換元にする種類 -/
def exprSrcs : List Src := [.field, .ptrField, .elem, .self, .deref]

/-- `int` だけ -/
def onlyInt : List Elem := [.int .int]

/--
使う場所の表。

- 上から、呼び出しの実引数、宣言の形を変えた場所、今のコンパイラで変換が入らない場所の順に並べる
- 今のコンパイラで変換が入らない場所は、場所ごとに別のまとまりにする
-/
def places : List Place := [
  -- メソッドの実引数（`PL-06`）
  { name := "method_arg", pl := "PL-06", group := "calls", shape := methodArgShape },
  { name := "method_arg_ptr", pl := "PL-06", group := "calls", shape := methodArgPtrShape },
  -- 静的メソッドの実引数（`PL-07`）
  { name := "static_arg2", pl := "PL-07", group := "calls", shape := staticArg2Shape },
  { name := "static_arg1", pl := "PL-07", group := "static1",
    shape := callShape [staticDecl] [] "St_@G::first(@SRC, @WANT, @N)" "St_@G::poke_first(@SRC, @WANT, @LAST, @V);" },
  -- コンストラクタの実引数（`PL-07`）
  { name := "ctor_arg", pl := "PL-07", group := "ctor",
    shape := ctorShape "Ct_@G made(@SRC, @WANT, @N);" "Ct_@G wrote(@SRC, @WANT, @LAST, @V);" },
  { name := "ctor_expr", pl := "PL-07", group := "ctor",
    shape := ctorShape "Ct_@G made = Ct_@G(@SRC, @WANT, @N);" "Ct_@G wrote = Ct_@G(@SRC, @WANT, @LAST, @V);" },
  -- インターフェースの値を経由した呼び出しの実引数（`PL-08`）
  { name := "iface_arg", pl := "PL-08", group := "iface",
    shape := callShape [ifaceDecl] ["Ib_@G m = {pad: 5};", "Taker_@G t = m;"]
      "t.take(@SRC, @WANT, @N)" "t.poke(@SRC, @WANT, @LAST, @V);" },
  { name := "iface_param", pl := "PL-08", group := "iface",
    shape := fun c =>
      { decls := [c.fill ifaceDecl, c.fill ifaceViaDecl],
        acts := [ .code [c.fill "Ib_@G m = {pad: 5};", c.fill "Taker_@G t = m;"],
                  .out [.sub (c.fill "via_iface@N_@G(t, @ARR)"), c.shown]
                    "インターフェースの仮引数を経由した呼び出しの実引数で変換したポインタ越しの読み" ] } },
  -- 関数ポインタを経由した呼び出しの実引数（`PL-09`）
  { name := "fnptr_local", pl := "PL-09", group := "fnptr", shape := fnptrLocalShape },
  { name := "fnptr_param", pl := "PL-09", group := "fnptr",
    shape := fun c =>
      { decls := [c.fill fnptrDecl, c.fill fnptrViaDecl],
        acts := [ .out [.sub (c.fill "via_fn@N_@G(sub_@G, @ARR)"), c.shown]
                    "関数ポインタの仮引数を経由した呼び出しの実引数で変換したポインタ越しの読み" ] } },
  -- ラムダの実引数（`PL-10`。ラムダの本体では、関数を呼ばない）
  { name := "lambda_arg", pl := "PL-10", group := "calls", shape := lambdaArgShape },
  -- ジェネリック関数の実引数（`PL-11`）
  { name := "generic_fixed", pl := "PL-11", group := "calls", shape := genericFixedShape },
  { name := "generic_explicit", pl := "PL-11", group := "calls", shape := genericExplicitShape },
  { name := "generic_second", pl := "PL-11", group := "calls", shape := genericSecondShape },
  -- ジェネリック構造体のメソッドの実引数（`PL-11`）
  { name := "generic_method", pl := "PL-11", group := "calls", shape := genericMethodShape },
  { name := "generic_method_fixed", pl := "PL-11", group := "calls", shape := genericMethodFixedShape },
  -- 宣言の形を変えた初期化（`PL-01`）
  { name := "for_init", pl := "PL-01", group := "more", shape := forInitShape },
  { name := "const_ptr", pl := "PL-01", group := "more", shape := constPtrShape },
  -- ラムダのキャプチャ（`PL-25`）
  { name := "capture", pl := "PL-25", group := "more", shape := captureShape },
  -- デフォルト引数（`PL-27`）
  { name := "default_arg", pl := "PL-27", group := "more", shape := defaultShape, srcs := [.global] },
  -- 変数の名前でない式を初期化子にした宣言（`PL-01`）
  { name := "init", pl := "PL-01", group := "initexpr", shape := initShape, srcs := exprSrcs, bare := false,
    elems := onlyInt, n := 2, fixed := asBytes },
  -- 変数の名前でない式を実引数にした呼び出し（`PL-04`）
  { name := "arg", pl := "PL-04", group := "argexpr", shape := argShape, srcs := exprSrcs, bare := false },
  { name := "arg_fill", pl := "PL-04", group := "argexpr", shape := argFillShape, srcs := exprSrcs, bare := false },
  -- 変数の名前でない式を実引数にした、関数の他の形の呼び出し（`PL-06`、`PL-07`、`PL-09`、`PL-10`、`PL-11`、`PL-27`）
  { name := "method_arg_field", pl := "PL-06", group := "callexpr", shape := methodArgShape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "method_arg_ptr_field", pl := "PL-06", group := "callexpr", shape := methodArgPtrShape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "static_arg2_field", pl := "PL-07", group := "callexpr", shape := staticArg2Shape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "fnptr_local_field", pl := "PL-09", group := "callexpr", shape := fnptrLocalShape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "lambda_arg_field", pl := "PL-10", group := "callexpr", shape := lambdaArgShape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "generic_fixed_field", pl := "PL-11", group := "callexpr", shape := genericFixedShape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "generic_explicit_field", pl := "PL-11", group := "callexpr", shape := genericExplicitShape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "generic_second_field", pl := "PL-11", group := "callexpr", shape := genericSecondShape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "generic_method_field", pl := "PL-11", group := "callexpr", shape := genericMethodShape, srcs := [.field],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "generic_method_fixed_field", pl := "PL-11", group := "callexpr", shape := genericMethodFixedShape,
    srcs := [.field], elems := onlyInt, n := 2, fixed := asBytes },
  { name := "default_arg_gfield", pl := "PL-27", group := "callexpr", shape := defaultShape, srcs := [.globalField],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- 宣言済みのポインタの変数への代入（`PL-02`）
  { name := "assign", pl := "PL-02", group := "assign",
    shape := fun c => stored c [] [otherLine, "@PTR p = &other[0];"] "p" ["p = @SRC;"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- 関数の戻り値（`PL-05`。寿命の切れない配列だけを返す）
  { name := "ret_global", pl := "PL-05", group := "ret", srcs := [.global],
    shape := fun c => held c ["@PTR give_@CASE() { return @SRC; }"] ["@PTR got = give_@CASE();"] "got",
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "ret_static", pl := "PL-05", group := "ret", srcs := [.own], shape := retStaticShape,
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "ret_ptr_field", pl := "PL-05", group := "ret", srcs := [.field],
    shape := fun c => held c ["@PTR cells_of@N_@G(Hold@N_@G* hp) { return hp->cells; }"]
      ["@PTR got = cells_of@N_@G(&h);"] "got",
    elems := onlyInt, n := 2, fixed := asBytes },
  -- ジェネリック関数の戻り値（`PL-11`）
  { name := "generic_ret", pl := "PL-11", group := "ret", srcs := [.global],
    shape := fun c => held c ["<V> @PTR ggive_@CASE(V pad) { return @SRC; }"] ["@PTR got = ggive_@CASE(7);"] "got",
    elems := onlyInt, n := 2, fixed := asBytes },
  -- メソッドの戻り値（`PL-06`）
  { name := "method_ret", pl := "PL-06", group := "methodret", srcs := [.own], shape := methodRetShape,
    elems := onlyInt, n := 2, fixed := asBytes },
  -- インターフェースの値を経由した呼び出しの戻り値（`PL-08`）
  { name := "iface_ret", pl := "PL-08", group := "ifaceret", srcs := [.own], shape := ifaceRetShape,
    elems := onlyInt, n := 2, fixed := asBytes },
  -- 構造体リテラルのフィールド（`PL-12`）
  { name := "field_init", pl := "PL-12", group := "fieldinit",
    shape := fun c => held c [recDecl] ["Rec_@G r = {before: 11, target: @SRC, after: 22};"] "r.target"
      [guard2 "r.before" "r.after"],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "field_init_named", pl := "PL-12", group := "fieldinit",
    shape := fun c => held c [recDecl] ["Rec_@G r = Rec_@G{before: 11, target: @SRC, after: 22};"] "r.target"
      [guard2 "r.before" "r.after"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- フィールドへの代入（`PL-13`）
  { name := "field_assign", pl := "PL-13", group := "fieldassign",
    shape := fun c => stored c [recDecl] [otherLine, "Rec_@G r = {before: 11, target: &other[0], after: 22};"]
      "r.target" ["r.target = @SRC;"] [guard2 "r.before" "r.after"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- 配列とスライスの要素への代入（`PL-15`）
  { name := "elem_assign", pl := "PL-15", group := "elemassign",
    shape := fun c => stored c [] [otherLine, "@PTR[2] ps = [&other[0], &other[0]];"] "ps[1]" ["ps[1] = @SRC;"]
      [c.subOther "ps[0]"],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "slice_elem_assign", pl := "PL-15", group := "elemassign",
    shape := fun c => stored c [] [otherLine, "@PTR[] ps = [&other[0], &other[0]];"] "ps[1]" ["ps[1] = @SRC;"]
      [c.subOther "ps[0]"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- ポインタ経由の代入（`PL-19`）
  { name := "ptr_assign", pl := "PL-19", group := "ptrassign",
    shape := fun c => stored c [] [otherLine, "@PTR loc = &other[0];", "@PTR* pp = &loc;"] "loc" ["*pp = @SRC;"],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "ptr_field_assign", pl := "PL-19", group := "ptrassign",
    shape := fun c => stored c [recDecl]
      [otherLine, "Rec_@G r = {before: 11, target: &other[0], after: 22};", "Rec_@G* rp = &r;"]
      "r.target" ["rp->target = @SRC;"] [guard2 "r.before" "r.after"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- `self` のフィールドへの代入（`PL-20`。メソッドの中で、グローバル変数の配列を代入する）
  { name := "self_assign", pl := "PL-20", group := "selfassign", srcs := [.global],
    shape := fun c => stored c
      [block ["struct Sf_@CASE { int before; @PTR target; int after; }", "impl Sf_@CASE {",
              "    void aim() { self.target = @SRC; }", "}"]]
      [otherLine, "Sf_@CASE m = {before: 11, target: &other[0], after: 22};"]
      "m.target" ["m.aim();"] [guard2 "m.before" "m.after"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- グローバル変数への代入（`PL-21`）
  { name := "global_assign", pl := "PL-21", group := "globalassign", srcs := [.var, .global], bare := false,
    shape := fun c => stored c ["@ARRAY go_@CASE = @OTHER;\n@PTR gp_@CASE = &go_@CASE[0];"] []
      "gp_@CASE" ["gp_@CASE = @SRC;"] [] "go_@CASE",
    elems := onlyInt, n := 2, fixed := asBytes },
  -- `static` 変数への代入（`PL-22`）
  { name := "static_assign", pl := "PL-22", group := "staticassign", srcs := [.var, .global], bare := false,
    shape := fun c => stored c ["@ARRAY so_@CASE = @OTHER;"] ["static @PTR kept = &so_@CASE[0];"]
      "kept" ["kept = @SRC;"] [] "so_@CASE",
    elems := onlyInt, n := 2, fixed := asBytes },
  -- グローバル変数の宣言の初期化（`PL-21`）
  { name := "global_init", pl := "PL-21", group := "globalinit", srcs := [.global],
    shape := fun c => held c ["@PTR gq_@CASE = @SRC;"] [] "gq_@CASE",
    elems := onlyInt, n := 2, fixed := asBytes },
  -- `static` 変数の宣言の初期化（`PL-22`）
  { name := "static_init", pl := "PL-22", group := "staticinit", srcs := [.global, .static], bare := false,
    shape := fun c => held c [] ["static @PTR kept = @SRC;"] "kept",
    elems := onlyInt, n := 2, fixed := asBytes },
  -- フィールドに置いたポインタの配列の要素への代入（`PL-15`、`PL-19`、`PL-20`）
  { name := "field_elem_assign", pl := "PL-15", group := "elemassign",
    shape := fun c => stored c [slotsDecl] [otherLine, slotsLine] "m.slots[1]" ["m.slots[1] = @SRC;"]
      [c.subOther "m.slots[0]", guard2 "m.before" "m.after"],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "ptr_elem_assign", pl := "PL-19", group := "ptrassign",
    shape := fun c => stored c [slotsDecl] [otherLine, slotsLine, "Slots_@G* mp = &m;"] "m.slots[1]"
      ["mp->slots[1] = @SRC;"] [c.subOther "m.slots[0]", guard2 "m.before" "m.after"],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "self_elem_assign", pl := "PL-20", group := "selfassign", srcs := [.global],
    shape := fun c => stored c
      [block ["struct Se_@CASE { int before; @PTR[2] slots; int after; }", "impl Se_@CASE {",
              "    void aim() { self.slots[1] = @SRC; }", "}"]]
      [otherLine, "Se_@CASE m = {before: 11, slots: [&other[0], &other[0]], after: 22};"]
      "m.slots[1]" ["m.aim();"] [c.subOther "m.slots[0]", guard2 "m.before" "m.after"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- 配列リテラルの要素（`PL-14`。ポインタの配列と、ポインタのスライス）
  { name := "array_lit", pl := "PL-14", group := "arraylit",
    shape := fun c => held c [] [otherLine, "@PTR[2] ps = [@SRC, &other[0]];"] "ps[0]" [c.subOther "ps[1]"],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "slice_lit", pl := "PL-14", group := "slicelit",
    shape := fun c => held c [] [otherLine, "@PTR[] ps = [@SRC, &other[0]];"] "ps[0]" [c.subOther "ps[1]"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- スライスの `push` の実引数（`PL-16`）
  { name := "push", pl := "PL-16", group := "push",
    shape := fun c => held c [] [otherLine, "@PTR[] ps = [&other[0]];", "ps.push(@SRC);"] "ps[1]" [c.subOther "ps[0]"],
    elems := onlyInt, n := 2, fixed := asBytes },
  -- enumのペイロード（`PL-17`）
  { name := "enum_payload", pl := "PL-17", group := "enum",
    shape := fun c => held c [enumDecl]
      [otherLine, "En_@G v = En_@G::Hold(@SRC);", "@PTR got = ptr_of_en_@G(v, &other[0]);"] "got",
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "option_some", pl := "PL-17", group := "enum",
    shape := fun c => held c [optionDecl]
      [otherLine, "Option<@PTR> v = Option::Some(@SRC);", "@PTR got = ptr_of_opt_@G(v, &other[0]);"] "got",
    elems := onlyInt, n := 2, fixed := asBytes },
  -- 式形式の `match` と三項演算子の、ポインタの枝の後に書いた配列の枝（`PL-23`、`PL-24`）
  { name := "match_mixed", pl := "PL-23", group := "match",
    shape := fun c => held c []
      (branchLines ++ [ "@PTR first = match (one) {\n    1 => po,\n    _ => @SRC,\n};",
                        "@PTR got = match (two) {\n    1 => po,\n    _ => @SRC,\n};" ])
      "got" [c.subOther "first"],
    elems := onlyInt, n := 2, fixed := asBytes },
  { name := "ternary_mixed", pl := "PL-24", group := "ternary",
    shape := fun c => held c [] (branchLines ++ ["@PTR first = yes ? po : @SRC;", "@PTR got = no ? po : @SRC;"])
      "got" [c.subOther "first"],
    elems := onlyInt, n := 2, fixed := asBytes } ]

namespace Place

/-- 組み合わせの名前 -/
def caseName (p : Place) (src : Src) (e : Elem) : String :=
  if p.bare then s!"{p.name}_{e.tag}" else s!"{p.name}_{src.word}_{e.tag}"

/-- 要素の型 `e` の検査 -/
def cases (p : Place) (e : Elem) : List ExecCase :=
  p.srcs.map fun src => mkCase (p.caseName src e) e p.n src p.shape (p.fixed.map fun xs => xs.map Atom.n)

end Place

/-- チュートリアルの例を、そのまま動かす検査 -/
def tutorialCases : List ExecCase :=
  let five : List Int := [1, 2, 3, 4, 5]
  let tens : List Int := [10, 20, 30, 40, 50]
  let one (x : Option Int) : String := match x with
    | some v => toString v
    | none => "検査の作り方の誤り"
  let row (xs : List Int) : String := " ".intercalate (xs.map toString)
  let doubled := Decay.run five ((List.range five.length).map fun i => Decay.Step.writePointer i (2 * five.getD i 0))
  let three : List Int := [1, 2, 3]
  [ { name := "tut_first",
      body := ["int[5] arr = [1, 2, 3, 4, 5];", "int* p = arr;", "int first = *p;", "println(\"{first}\");"],
      expect := [Line.exact (one (Decay.deref five Decay.decay)) "「ポインタへの変換」の例の `*p`"] },
    { name := "tut_arith",
      body := [ "int[5] arr = [1, 2, 3, 4, 5];", "int* p = arr;", "int first = *p;", "int second = *(p + 1);",
                "int third = *(p + 2);", "println(\"{first} {second} {third}\");" ],
      expect := [Line.exact (" ".intercalate ([0, 1, 2].map fun i => one (Decay.deref five (Decay.advance Decay.decay i))))
        "「ポインタ演算」の例の `*p`、`*(p + 1)`、`*(p + 2)`"] },
    { name := "tut_process",
      decls := ["void process(int* data, int size) {\n    for (int i = 0; i < size; i++) {\n        data[i] *= 2;\n    }\n}"],
      body := [ "int[5] arr = [1, 2, 3, 4, 5];", "process(arr, 5);",
                "println(\"{arr[0]} {arr[1]} {arr[2]} {arr[3]} {arr[4]}\");" ],
      expect := [Line.exact (row doubled) "「Array Decay」の例の `process(arr, 5)` の後の配列"] },
    { name := "tut_equiv",
      body := [ "int[5] arr = [10, 20, 30, 40, 50];", "int* p = arr;", "int v1 = arr[2];", "int v2 = p[2];",
                "int v3 = *(p + 2);", "println(\"{v1} {v2} {v3}\");" ],
      expect := [Line.exact (" ".intercalate [one tens[2]?, one (Decay.index tens Decay.decay 2),
        one (Decay.deref tens (Decay.advance Decay.decay 2))]) "「ポインタと配列の等価性」の例の `arr[2]`、`p[2]`、`*(p + 2)`"] },
    { name := "tut_fill",
      decls := ["void fill_copy(int[3] xs) {\n    xs[0] = 777;\n}", "void fill_ptr(int* xs) {\n    xs[0] = 777;\n}"],
      body := [ "int[3] a = [1, 2, 3];", "fill_copy(a);", "println(\"{a[0]}\");", "fill_ptr(a);", "println(\"{a[0]}\");" ],
      expect := [ Line.exact (one (Decay.run three [.writeCopy 0 777])[0]?) "「固定長配列の引数」の例の `fill_copy(a)` の後の `a[0]`",
                  Line.exact (one (Decay.run three [.writeCopy 0 777, .writePointer 0 777])[0]?)
                    "「固定長配列の引数」の例の `fill_ptr(a)` の後の `a[0]`" ] } ]

/-- 「ポインタと配列の等価性」の例の4つ目の書き方（配列に整数を足す形。今のコンパイラは、型検査で拒否する） -/
def tutorialPlusCases : List ExecCase :=
  let tens : List Int := [10, 20, 30, 40, 50]
  let one (x : Option Int) : String := match x with
    | some v => toString v
    | none => "検査の作り方の誤り"
  [ { name := "tut_equiv_plus",
      body := ["int[5] arr = [10, 20, 30, 40, 50];", "int v4 = *(arr + 2);", "println(\"{v4}\");"],
      expect := [Line.exact (one (Decay.deref tens (Decay.advance Decay.decay 2))) "「ポインタと配列の等価性」の例の `*(arr + 2)`"] } ]

-- 表の場所の名前は重ならない
#guard (dedup (places.map (·.name))).length == places.length
-- 配列の中身を決めた場所は、要素の型が `int` だけで、中身の長さが配列の長さと同じである
#guard places.all fun p =>
  match p.fixed with
  | some xs => p.elems == onlyInt && xs.length == p.n && xs.length * 4 == 8
  | none => true
-- 決めた中身は、ポインタとして読むと奇数になる（先頭の要素が奇数）
#guard places.all fun p =>
  match p.fixed with
  | some (x :: _) => x % 2 == 1
  | some [] => false
  | none => true
-- チュートリアルの例の期待する行
#guard tutorialCases.map (fun c => c.expect.map (·.text)) == [["1"], ["1 2 3"], ["2 4 6 8 10"], ["30 30 30"], ["1", "777"]]
#guard tutorialPlusCases.map (fun c => c.expect.map (·.text)) == [["30"]]

end CmVerify.Items.Cm.Conv08
