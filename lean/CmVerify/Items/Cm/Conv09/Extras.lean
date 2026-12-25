import CmVerify.Items.Cm.Conv09.Places

/-!
# CM-CONV-09 の、場所によらない検査

- コピーと、同じ値からの2回の変換（10.18節の3つの規則を、構造体ごとに確かめる）
  - コピーは、変数の初期化、代入、戻り値、構造体のフィールド、固定長配列の要素で確かめる
- 変換元の式の形を変えた検査（フィールド、配列の要素、ポインタのデリファレンス、`self` のフィールド、グローバル変数、`static` 変数、仮引数、関数の戻り値、構造体リテラル）
- 1つのインターフェースを実装した複数の構造体（メソッドの表の取り違えを見つける）
- 複数のインターフェースを実装した1つの構造体（どのインターフェースへ変換したかで、呼ばれるメソッドが決まる）
- 同じインターフェースへの `as`（受理されることと、変換の直後に読める値だけを確かめる）
- 仕様書とチュートリアルのコードの例を、そのまま動かす検査
- 枝ごとに `as` で変換を書いた、三項演算子と式形式の `match`（2つの枝の構造体が違う）
- コンパイルエラーになるはずの変換
- ジェネリックな `impl` で実装した構造体からの変換
-/

namespace CmVerify.Items.Cm.Conv09

open CmVerify.Gen
open CmVerify.Spec

/-- インターフェース値のコピー（コピーを通した変更が、コピー元からも見える） -/
def copyCase (k : Kind) (f : Form) : ExecCase :=
  let n := k.size
  let line : List Out := [.face 0 (f.see "k" n), .face 1 (f.see "k2" n), .cell 0 "s"]
  mkCase s!"copy_{f.word}_{k.word}" []
    [ .var k [s!"{k.name} s = @I;"],
      f.up 0 [s!"{f.ty} k = {f.src "s"};"],
      .copy 0 [s!"{f.ty} k2 = k;"],
      .poke 1 [f.poke "k2" n],
      .out line "コピーを通して書き換えた後の、コピー元とコピーと変換元",
      .poke 0 [f.poke "k" n],
      .out line "コピー元を通して書き換えた後の、コピー元とコピーと変換元",
      .write 0 "s",
      .out line "変換元を書き換えた後の、コピー元とコピーと変換元" ]

/-- 同じ値から2回変換した、2つのインターフェース値（値の形は互いに独立、ポインタの形は同じ記憶域を指す） -/
def twiceCase (k : Kind) (f : Form) : ExecCase :=
  let n := k.size
  let line : List Out := [.face 0 (f.see "k1" n), .face 1 (f.see "k2" n), .cell 0 "s"]
  mkCase s!"twice_{f.word}_{k.word}" []
    [ .var k [s!"{k.name} s = @I;"],
      f.up 0 [s!"{f.ty} k1 = {f.src "s"};"],
      f.up 0 [s!"{f.ty} k2 = {f.src "s"};"],
      .poke 0 [f.poke "k1" n],
      .out line "1つ目を通して書き換えた後の、2つのインターフェース値と変換元",
      .poke 1 [f.poke "k2" n],
      .out line "2つ目を通して書き換えた後の、2つのインターフェース値と変換元",
      .write 0 "s",
      .out line "変換元を書き換えた後の、2つのインターフェース値と変換元" ]

/-- インターフェース値の代入（代入先が、代入元と同じ値を共有する） -/
def shareAssignCase (k : Kind) : ExecCase :=
  let n := k.size
  let line : List Out := [.face 0 s!"cv_face(k, {n})", .face 1 s!"cv_face(k2, {n})", .cell 0 "first", .cell 1 "s"]
  mkCase s!"share_assign_{k.word}" []
    [ .var k [s!"{k.name} first = @I;"], .var k [s!"{k.name} s = @I;"],
      .up 0 ["Probe k = first;"], .up 1 ["Probe k2 = s;"],
      .out line "代入の前の、2つのインターフェース値と変換元",
      .setCopy 0 1 ["k = k2;"],
      .poke 0 [s!"cv_poke(k, {n}, @B);"],
      .out line "代入先を通して書き換えた後の、2つのインターフェース値と変換元",
      .setUp 0 0 ["k = first;"],
      .poke 1 [s!"cv_poke(k2, {n}, @B);"],
      .out line "もう1回変換して代入し、代入元を通して書き換えた後の、2つのインターフェース値と変換元" ]

/-- 受け取ったインターフェース値を、そのまま返す関数 -/
def sameDecl : String := "Probe cv_same(Probe k) { return k; }"

/--
インターフェース値のコピーの、変数のほかの場所（戻り値、構造体リテラルのフィールド、固定長配列の要素、フィールドへの代入、要素への代入）。

どのコピーも、コピー元と同じ値を共有する。
インターフェース値の番号は、`k` が0、`other` が1、`back` が2、`h.p` が3、`arr[0]` が4、`arr[1]` が5である。
-/
def sharePlacesCase (k : Kind) : ExecCase :=
  let n := k.size
  let see := fun (e : String) => s!"cv_face({e}, {n})"
  let line : List Out :=
    [.face 0 (see "k"), .face 2 (see "back"), .face 3 (see "h.p"), .face 4 (see "arr[0]"), .face 5 (see "arr[1]")]
  mkCase s!"share_places_{k.word}" [sameDecl, holderDecl .val]
    [ .var k [s!"{k.name} first = @I;"], .var k [s!"{k.name} s = @I;"],
      .up 1 ["Probe k = s;"], .up 0 ["Probe other = first;"],
      .copy 0 ["Probe back = cv_same(k);"],
      .copy 0 ["Holder h = {before: 1, p: k, after: 2};"],
      .copy 0 [],
      .copy 1 ["Probe[2] arr = [k, other];"],
      .poke 2 [s!"cv_poke(back, {n}, @B);"],
      .out (line ++ [.cell 1 "s"]) "戻り値のコピーを通して書き換えた後の、5つのインターフェース値と変換元",
      .poke 3 [s!"cv_poke(h.p, {n}, @B);"],
      .out (line ++ [.cell 1 "s"]) "フィールドのコピーを通して書き換えた後の、5つのインターフェース値と変換元",
      .poke 4 [s!"cv_poke(arr[0], {n}, @B);"],
      .out (line ++ [.cell 1 "s"]) "配列の要素のコピーを通して書き換えた後の、5つのインターフェース値と変換元",
      .setCopy 3 1 ["h.p = other;"],
      .setCopy 5 0 ["arr[1] = k;"],
      .poke 0 [s!"cv_poke(k, {n}, @B);"],
      .out (line ++ [.face 1 (see "other")]) "フィールドと要素へ代入し、変数を通して書き換えた後の、6つのインターフェース値",
      .poke 3 [s!"cv_poke(h.p, {n}, @B);"],
      .out (line ++ [.face 1 (see "other"), .cell 0 "first", neighbors "h"])
        "代入したフィールドを通して書き換えた後の、6つのインターフェース値と、先の変換元と、前後のフィールド" ]

/-- フィールドに構造体を持つ構造体 -/
def wrapDecl (k : Kind) : String := s!"struct Wrap_{k.word} \{ int pad; {k.name} inner; int tail; }"

/-- 変換元の式の形を変えた検査（値からの変換） -/
def valueSourceCases (k : Kind) : List ExecCase :=
  let n := k.size
  let w := k.word
  let wrap := s!"Wrap_{w} o = \{pad: 1, inner: @T, tail: 2};"
  let direct := fun (name : String) (decls pre : List String) (e lv : String) =>
    mkCase s!"src_{name}_val_{w}" decls
      ([.var k pre, .up 0 [s!"Probe k = {e};"]] ++ checkAfter k .val 0 0 "k" lv)
  [ direct "field" [wrapDecl k] [wrap] "o.inner" "o.inner",
    direct "ptrfield" [wrapDecl k] [wrap, s!"Wrap_{w}* op = &o;"] "op->inner" "op->inner",
    mkCase s!"src_elem_val_{w}" []
      ([.var k [s!"{k.name} filler = @I;"], .var k [s!"{k.name}[2] ks = [filler, @T];"], .up 1 ["Probe k = ks[1];"]] ++
       checkAfter k .val 0 1 "k" "ks[1]"),
    direct "deref" [] [s!"{k.name} s = @I;", s!"{k.name}* sp = &s;"] "*sp" "s",
    direct "global" [s!"{k.name} gsrc_{w} = {k.lit 0};"] [] s!"gsrc_{w}" s!"gsrc_{w}",
    direct "static" [] [s!"static {k.name} st = @I;"] "st" "st",
    mkCase s!"src_self_val_{w}"
      [ wrapDecl k,
        "\n".intercalate
          [ s!"impl Wrap_{w} \{",
            "    string via_self(int n, long base) { Probe k = self.inner; return cv_touch(k, n, base); }",
            "}" ] ]
      [ .var k [wrap], .up 0 [],
        .touch 0 [s!"string r = o.via_self({n}, @B);"],
        .out [.held 0 "r", .cell 0 "o.inner"] "メソッドの中で読み書きした値と、呼び出しの後の変換元" ],
    mkCase s!"src_param_val_{w}"
      [ "\n".intercalate
          [ s!"void cv_from_param_{w}({k.name} v, int n, long base) \{",
            "    Probe k = v;",
            "    string r = cv_touch(k, n, base);",
            s!"    println(r + \" | \" + {k.showCall "v"});",
            "}" ] ]
      [ .var k [s!"{k.name} s = @I;"], .up 0 [],
        .touch 0 [s!"cv_from_param_{w}(s, {n}, @B);"],
        .said 0 "呼び出し先で読み書きした値と、その後の仮引数（変換元）" [.cell 0 ""],
        .out [.cell 0 "s"] "呼び出しの後の、呼び出し元の変数" ],
    mkCase s!"src_call_val_{w}" [s!"{k.name} cv_make_{w}() \{ {k.name} r = {k.lit 0}; return r; }"]
      ([.var k [], .up 0 [s!"Probe k = cv_make_{w}();"]] ++ checkValue k .val 0 "k"),
    mkCase s!"src_literal_val_{w}" []
      ([.var k [], .up 0 [s!"Probe k = {k.tlit 0};"]] ++ checkValue k .val 0 "k") ]

/-- 変換元の式の形を変えた検査（ポインタからの変換） -/
def pointerSourceCases (k : Kind) : List ExecCase :=
  let w := k.word
  let wrap := s!"Wrap_{w} o = \{pad: 1, inner: @T, tail: 2};"
  let direct := fun (name : String) (decls pre : List String) (e lv : String) =>
    mkCase s!"src_{name}_ptr_{w}" decls
      ([.var k pre, .upPtr 0 [s!"Probe* p = {e};"]] ++ checkAfter k .ptr 0 0 "p" lv)
  [ direct "field" [wrapDecl k] [wrap] "&o.inner" "o.inner",
    mkCase s!"src_elem_ptr_{w}" []
      ([.var k [s!"{k.name} filler = @I;"], .var k [s!"{k.name}[2] ks = [filler, @T];"], .upPtr 1 ["Probe* p = &ks[1];"]] ++
       checkAfter k .ptr 0 1 "p" "ks[1]"),
    direct "ptrvar" [] [s!"{k.name} s = @I;", s!"{k.name}* sp = &s;"] "sp" "s",
    direct "global" [s!"{k.name} gsrcp_{w} = {k.lit 0};"] [] s!"&gsrcp_{w}" s!"gsrcp_{w}",
    direct "static" [] [s!"static {k.name} st = @I;"] "&st" "st" ]

/-- 変数の名前でない式を、実引数に書いた検査 -/
def argSourceCases (k : Kind) : List ExecCase :=
  let n := k.size
  let w := k.word
  let wrap := s!"Wrap_{w} o = \{pad: 1, inner: @T, tail: 2};"
  let callee := fun (name : String) (decls pre : List String) (e : String) (after : List Act) =>
    mkCase s!"arg_{name}_val_{w}" decls
      ([.var k pre, .up 0 [], .touch 0 [s!"string r = cv_touch({e}, {n}, @B);"]] ++ after)
  [ callee "field" [wrapDecl k] [wrap] "o.inner"
      [.out [.held 0 "r", .cell 0 "o.inner"] "呼び出し先で読み書きした値と、呼び出しの後の変換元"],
    mkCase s!"arg_elem_val_{w}" []
      [ .var k [s!"{k.name} filler = @I;"], .var k [s!"{k.name}[2] ks = [filler, @T];"], .up 1 [],
        .touch 0 [s!"string r = cv_touch(ks[1], {n}, @B);"],
        .out [.held 0 "r", .cell 1 "ks[1]"] "呼び出し先で読み書きした値と、呼び出しの後の変換元" ],
    callee "call" [s!"{k.name} cv_make_{w}() \{ {k.name} r = {k.lit 0}; return r; }"] [] s!"cv_make_{w}()"
      [.out [.held 0 "r"] "呼び出し先で読み書きした値"],
    callee "literal" [] [] (k.tlit 0) [.out [.held 0 "r"] "呼び出し先で読み書きした値"] ]

/-- 4つの構造体を、同じインターフェースの変数へ変換する（呼ばれる実装が、変換元の型で決まる） -/
def dispatchCases : List ExecCase :=
  let ks := [kOne, kDuo, kTri, kMix]
  let vars : List Act := ks.zipIdx.map fun (k, i) => .var k [s!"{k.name} s{i} = @I;"]
  let faces := fun (e : Nat → String) => ks.zipIdx.map fun (k, i) => Out.face i s!"cv_face({e i}, {k.size})"
  [ mkCase "dispatch_vars" []
      (vars ++ (ks.zipIdx.map fun (_, i) => Act.up i [s!"Probe k{i} = s{i};"]) ++
       [ .out (faces fun i => s!"k{i}") "4つの型から変換した値",
         .setUp 0 2 ["k0 = s2;"], .setUp 3 1 ["k3 = s1;"], .setCopy 1 3 ["k1 = k3;"],
         .out [.face 0 s!"cv_face(k0, {kTri.size})", .face 1 s!"cv_face(k1, {kDuo.size})", .face 2 s!"cv_face(k2, {kTri.size})",
               .face 3 s!"cv_face(k3, {kDuo.size})"] "別の型の値を代入した後",
         .poke 0 [s!"cv_poke(k0, {kTri.size}, @B);"], .poke 1 [s!"cv_poke(k1, {kDuo.size}, @B);"],
         .out [.face 0 s!"cv_face(k0, {kTri.size})", .face 1 s!"cv_face(k1, {kDuo.size})", .face 2 s!"cv_face(k2, {kTri.size})",
               .face 3 s!"cv_face(k3, {kDuo.size})", .cell 1 "s1", .cell 2 "s2"] "書き換えた後の、4つのインターフェース値と変換元" ]),
    mkCase "dispatch_array" []
      (vars ++ [Act.up 0 ["Probe[4] arr = [s0, s1, s2, s3];"], .up 1 [], .up 2 [], .up 3 []] ++
       [ .out (faces fun i => s!"arr[{i}]") "4つの型から変換した要素",
         .poke 2 [s!"cv_poke(arr[2], {kTri.size}, @B);"],
         .out (faces fun i => s!"arr[{i}]") "3つ目の要素を通して書き換えた後" ]),
    mkCase "dispatch_pointers" [refDecl]
      (vars ++ [Act.upPtr 0 ["ProbeRef[4] refs = [&s0, &s1, &s2, &s3];"], .upPtr 1 [], .upPtr 2 [], .upPtr 3 []] ++
       [ .out (ks.zipIdx.map fun (k, i) => Out.face i s!"cv_pface(refs[{i}], {k.size})") "4つの型のポインタから変換した要素",
         .poke 3 [s!"cv_ppoke(refs[3], {kMix.size}, @B);"],
         .out [.face 3 s!"cv_pface(refs[3], {kMix.size})", .cell 3 "s3", .cell 0 "s0"] "4つ目の要素を通して書き換えた後の、要素と変換元" ]) ]

/-- 2つのインターフェースを実装した構造体を、それぞれのインターフェースへ変換する -/
def multiCase (k : Kind) (f : Form) : ExecCase :=
  let n := k.size
  let pf : Form := if f.isAs then .ptrAs else .ptr
  let line : List Out := [.face 0 s!"cv_face(kp, {n})", .alt 1 "cv_aface(ka)", .cell 0 "s"]
  let pline : List Out := [.face 2 s!"cv_pface(pp, {n})", .alt 3 "cv_paface(pa)", .cell 0 "s"]
  mkCase s!"multi_{f.word}_{k.word}" ([altDecl] ++ k.altDecls ++ altHelperDecls)
    [ .var k [s!"{k.name} s = @I;"],
      .up 0 [s!"Probe kp = {f.src "s"};"],
      .up 0 [s!"Alt ka = {f.src "s" "Alt"};"] "Alt",
      .out line "2つのインターフェースへ変換した直後",
      .poke 0 [s!"cv_poke(kp, {n}, @B);"],
      .out line "Probe の値を通して書き換えた後",
      .shift 1 7 ["cv_nudge(ka, 7);"],
      .out line "Alt の値を通して書き換えた後",
      .upPtr 0 [s!"Probe* pp = {pf.src "s"};"],
      .upPtr 0 [s!"Alt* pa = {pf.src "s" "Alt"};"] "Alt",
      .poke 2 [s!"cv_ppoke(pp, {n}, @B);"],
      .out pline "Probe へのポインタを通して書き換えた後",
      .shift 3 5 ["cv_pnudge(pa, 5);"],
      .out pline "Alt へのポインタを通して書き換えた後",
      .out line "ポインタを通した変更の後の、値から変換した2つのインターフェース値" ]

/--
枝ごとに `as` で変換を書いた、三項演算子と式形式の `match`（2つの枝の構造体が違う）。

どの枝の値もインターフェース値（かインターフェースへのポインタ）なので、式の値は、選ばれた枝で変換した値である。
1つ目の式は `Duo` の枝を選び、2つ目の式は `Tri` の枝を選ぶ（選ばれた枝の型の実装が呼ばれる）。
-/
def branchEachCases : List ExecCase :=
  let mk := fun (name : String) (f : Form) (pre : List String) (pick : String → String → String → List String)
      (sel : String × String) =>
    let chosen := fun (dst which : String) =>
      match pick which (f.src "s") (f.src "t") with
      | [] => []
      | first :: rest => [s!"{f.ty} {dst} = {first}"] ++ rest
    mkCase s!"{name}_{f.word}" []
      ([ .var kDuo ["Duo s = @I;"], .var kTri ["Tri t = @I;"], .code pre,
         f.up 0 (chosen "k" sel.1), f.up 1 (chosen "k2" sel.2) ] ++
       checkAfter kDuo f 0 0 "k" "s" ++ checkAfter kTri f 1 1 "k2" "t")
  [Form.as, Form.ptrAs].flatMap fun f =>
    [ mk "ternary_each" f ["bool yes = true;", "bool no = false;"] (fun which a b => [s!"{which} ? ({a}) : ({b});"])
        ("yes", "no"),
      mk "match_each" f ["int one = 1;", "int two = 2;"]
        (fun which a b => [s!"match ({which}) \{", s!"    1 => {a},", s!"    _ => {b},", "};"]) ("one", "two") ]

/-- 同じインターフェースへの `as`（受理されることと、変換の直後に読める値を確かめる） -/
def sameCases (k : Kind) : List ExecCase :=
  let n := k.size
  [ mkCase s!"same_as_val_{k.word}" []
      [ .var k [s!"{k.name} s = @I;"], .up 0 ["Probe k = s;"], .copy 0 ["Probe same = k as Probe;"],
        .out [.face 1 s!"cv_face(same, {n})"] "同じインターフェースへ as で変換した値" ],
    mkCase s!"same_as_ptr_{k.word}" []
      [ .var k [s!"{k.name} s = @I;"], .upPtr 0 ["Probe* p = &s;"], .copy 0 ["Probe* same = p as Probe*;"],
        .out [.face 1 s!"cv_pface(same, {n})"] "同じインターフェースへのポインタへ as で変換した値" ] ]

/-- 整数の値の表記（値が無いときは、検査の作り方の誤りの目印） -/
def shown (v : Option Int) : String := (v.map toString).getD unsoundMark

/-- `docs/design/CANONICAL_SPEC.md` の10.18節のコードの例 -/
def specExampleCase : ExecCase :=
  let t : Upcast.Table := { type := "C", iface := "Counter" }
  let s1 := Upcast.exec ({ cells := [0] } : Upcast.State Int) [.upcastValue 0 t, .copy 0, .call 1 (· + 1)]
  let s2 := Upcast.exec s1 [.upcastPointer 0 t, .call 2 (· + 1)]
  { name := "spec_example"
    whole := some ("\n".intercalate
      [ "import std::io::println;", "",
        "interface Counter {", "    void inc();", "    int get();", "}", "",
        "struct C { int n; }", "",
        "impl C for Counter {", "    void inc() { self.n = self.n + 1; }", "    int get() { return self.n; }", "}", "",
        "int main() {",
        "    C c = {n: 0};",
        "    Counter k = c;",
        "    Counter k2 = k;",
        "    k2.inc();",
        "    println(\"{k.get()} {k2.get()} {c.n}\");",
        "    Counter* p = &c;",
        "    p->inc();",
        "    println(\"{c.n}\");",
        "    return 0;",
        "}", "" ])
    expect :=
      [ Line.exact s!"{shown (Upcast.view s1 0)} {shown (Upcast.view s1 1)} {shown s1.cells[0]?}" "k.get()、k2.get()、c.n",
        Line.exact (shown s2.cells[0]?) "p->inc() の後の c.n" ] }

/-- `docs/tutorials/ja/types/interfaces.md` の「インターフェース値」のコードの例 -/
def tutorialValuesCase : ExecCase :=
  let t : Upcast.Table := { type := "Tally", iface := "Counter" }
  let s1 := Upcast.exec ({ cells := [0] } : Upcast.State Int) [.upcastValue 0 t, .copy 0, .call 0 (· + 1), .call 1 (· + 1)]
  let s2 := Upcast.exec s1 [.upcastPointer 0 t, .call 2 (· + 1)]
  let s3 := Upcast.exec s2 [.upcastValue 0 t]
  { name := "tut_interface_values"
    whole := some ("\n".intercalate
      [ "import std::io::println;", "",
        "interface Counter {", "    void inc();", "    int get();", "}", "",
        "struct Tally {", "    int n;", "}", "",
        "impl Tally for Counter {", "    void inc() { self.n = self.n + 1; }", "    int get() { return self.n; }", "}", "",
        "int main() {",
        "    Tally t = Tally{n: 0};",
        "",
        "    Counter a = t;",
        "    Counter b = a;",
        "    a.inc();",
        "    b.inc();",
        "    println(\"{a.get()} {b.get()} {t.n}\");",
        "",
        "    Counter* p = &t;",
        "    (*p).inc();",
        "    println(\"{t.n}\");",
        "",
        "    Counter c = t as Counter;",
        "    println(\"{c.get()}\");",
        "    return 0;",
        "}", "" ])
    expect :=
      [ Line.exact s!"{shown (Upcast.view s1 0)} {shown (Upcast.view s1 1)} {shown s1.cells[0]?}" "a.get()、b.get()、t.n",
        Line.exact (shown s2.cells[0]?) "(*p).inc() の後の t.n",
        Line.exact (shown (Upcast.view s3 3)) "t as Counter で変換した値の get()" ] }

/-- `docs/tutorials/ja/types/ownership.md` の「型変換を伴うmove初期化」のコードの例 -/
def tutorialMoveCase : ExecCase :=
  let t : Upcast.Table := { type := "Tally", iface := "Counter" }
  let s := Upcast.exec ({ cells := [1] } : Upcast.State Int) [.upcastValue 0 t, .call 0 (· + 100)]
  { name := "tut_move_init"
    whole := some ("\n".intercalate
      [ "import std::io::println;", "",
        "interface Counter {", "    void bump();", "    int get();", "}", "",
        "struct Tally { int n; }", "",
        "impl Tally for Counter {", "    void bump() { self.n += 100; }", "    int get() { return self.n; }", "}", "",
        "int main() {",
        "    Tally t = {n: 1};",
        "    Counter c = move t;",
        "    c.bump();",
        "    println(\"{c.get()}\");",
        "    return 0;",
        "}", "" ])
    expect := [Line.exact (shown (Upcast.view s 0)) "move で初期化した値の get()"] }

/-- 仕様書とチュートリアルのコードの例 -/
def documentCases : List ExecCase := [specExampleCase, tutorialValuesCase, tutorialMoveCase]

/-- 10.18節が文面を書いている、ダウンキャストと別の型への変換の診断の後半 -/
def downcastText : String :=
  "' with 'as': downcasting an interface value (or a pointer to one) to a concrete type, or converting it to another type, is not supported (call the interface's methods instead)"

/-- コンパイルエラーになるはずの変換（宣言と、本体の文と、診断に含まれるはずの文字列） -/
def rejectCases : List ExecCase :=
  let plain := "struct Plain { int a; }"
  let mk := fun (name : String) (decls body : List String) (diags : List String) =>
    ({ name := s!"reject_{name}"
       decls := [probeDecl] ++ kDuo.decls ++ helperDecls ++ decls
       body := ["Duo d = " ++ kDuo.lit 0 ++ ";", "Probe k = d;", "Probe* p = &d;"] ++ body
       expect := []
       ending := .reject (["error: "] ++ diags) } : ExecCase)
  [ -- 実装していない型からの `as`（10.18節「それ以外の型からインターフェースへの`as`はコンパイルエラーになる」）
    mk "as_unimplemented" [plain] ["Plain q = {a: 1};", "Probe z = q as Probe;", "println(cv_face(z, 1));"]
      ["Cannot cast 'Plain' to interface type 'Probe' with 'as': "],
    mk "as_unimplemented_pointer" [plain] ["Plain q = {a: 1};", "Probe* z = &q as Probe*;", "println(cv_pface(z, 1));"]
      ["Cannot cast '", "to interface type '", "' with 'as': "],
    mk "as_scalar" [] ["int n = 5;", "Probe z = n as Probe;", "println(cv_face(z, 1));"]
      ["Cannot cast 'int' to interface type 'Probe' with 'as': "],
    -- 実装していない型からの暗黙の変換（10.18節「受理するのは暗黙変換と同じく、そのインターフェースを実装した構造体の値かそのポインタ」）
    mk "implicit_unimplemented" [plain] ["Plain q = {a: 1};", "Probe z = q;", "println(cv_face(z, 1));"]
      ["Type mismatch in variable declaration 'z'"],
    -- ダウンキャストと、別の型への変換（10.18節の文面）
    mk "downcast_value" [] ["Duo back = k as Duo;", "println(cv_show_duo(back));"] ["Cannot cast 'Probe' to 'Duo" ++ downcastText],
    mk "downcast_pointer" [] ["Duo* back = p as Duo*;", "println(cv_show_duo(*back));"] ["Cannot cast '", downcastText],
    mk "as_other_interface" ([altDecl] ++ kDuo.altDecls ++ altHelperDecls) ["Alt z = k as Alt;", "println(cv_aface(z));"]
      ["Cannot cast 'Probe' to 'Alt" ++ downcastText],
    mk "as_scalar_target" [] ["long z = k as long;", "println(\"{z}\");"] ["Cannot cast 'Probe' to 'long" ++ downcastText],
    -- インターフェースへのポインタと `void*` の暗黙の変換（10.18節「どちら向きも受理しない」。文面は定められていない）
    mk "void_from_pointer" [] ["void* v = p;", "println(\"{v == v}\");"] ["Type mismatch in variable declaration 'v'"],
    mk "pointer_from_void" [] ["void* v = &d;", "Probe* z = v;", "println(cv_pface(z, 2));"]
      ["Type mismatch in variable declaration 'z'"],
    -- 型の名前を書かない構造体リテラル（インターフェースの型からは、リテラルの構造体の型が決まらない。`docs/tutorials/ja/types/structs.md` の「構造体リテラル（名前付き初期化）」が、型を決められない無名リテラルの診断の文面を書いている）
    mk "untyped_literal_init" [] ["Probe z = {a: 1, b: 2};", "println(cv_face(z, 2));"] ["anonymous struct literal"],
    mk "untyped_literal_arg" [] ["println(cv_face({a: 1, b: 2}, 2));"] ["anonymous struct literal"] ]

/-- ジェネリックな `impl` で実装した構造体の宣言 -/
def boxDecls : List String :=
  [ "\n".intercalate ["interface Peek {", "    long peek();", "}"],
    "struct Box<T> { T v; }",
    "\n".intercalate ["impl<T> Box<T> for Peek {", "    long peek() { return 7; }", "}"] ]

/-- ジェネリックな `impl` で実装した構造体からの変換（`peek()` は、型引数によらず `7` を返す） -/
def genericImplCases : List ExecCase :=
  let mk := fun (name : String) (body : List String) =>
    ({ name := s!"generic_impl_{name}", decls := boxDecls, body := body ++ ["println(\"{s.peek()}\");"]
       expect := [Line.exact "7" "ジェネリックな impl の実装を、インターフェース値を通して呼んだ結果"] } : ExecCase)
  [ mk "init" ["Box<int> b = {v: 5};", "Peek s = b;"],
    mk "as" ["Box<int> b = {v: 5};", "Peek s = b as Peek;"],
    mk "literal" ["Peek s = Box<int>{v: 5};"] ]

end CmVerify.Items.Cm.Conv09
