import CmVerify.Items.Cm.Conv06.Shape

/-!
# CM-CONV-06 の使う場所ごとの形

設計の「使う場所の一覧」（`PL-01` から `PL-27`）のうち、文書が暗黙の変換を定めている場所について、検査の形を書く。
どの場所を入れて、どの場所を外したかは、`docs/design/v0.18.0/lean-items/cm-conv-06.md` の表にある。

目印の意味は次のとおりである。

- `@SRC`、`@DST`: 変換元の型と変換先の型の名前
- `@VAL`: 変換する値の式（実行時の経路では仮引数 `x`、定数の経路では定数の式）
- `@PARAM`、`@ARG`: 変換を補助の関数の中で行う形で、補助の関数が値を受け取る仮引数と、その実引数（定数の経路では空）
- `@CPARAM`、`@CARG`: 上と同じで、前に他の仮引数があるとき（先頭にコンマが付く）
- `@TAG`: 検査の関数ごとに違う名前、`@PAIR`: 型の組ごとに違う名前
- `@PRE`: 変換先へ先に入れる値、`@BEF` と `@AFT`: 変換先の前後に置く値（`11` と `22`）、`@ZERO` と `@SZERO`: 変換先の型と変換元の型の `0`
- `@ALT`: 変換元の型のもう1つの値（`7`）、`@OTH`: 変換先の型のもう1つの値
- `@SHOW`: 変換先の型の値を出力するときに付ける関数（浮動小数はビット列にする）
-/

namespace CmVerify.Items.Cm.Conv06

open CmVerify.Gen

/-- 値を1つ出力する文 -/
def show1 (a : String) : String := "println(\"{@SHOW(" ++ a ++ ")}\");"

/-- 値を2つ出力する文 -/
def show2 (a b : String) : String := "println(\"{@SHOW(" ++ a ++ ")} {@SHOW(" ++ b ++ ")}\");"

/-- 値を3つ出力する文 -/
def show3 (a b c : String) : String :=
  "println(\"{@SHOW(" ++ a ++ ")} {@SHOW(" ++ b ++ ")} {@SHOW(" ++ c ++ ")}\");"

/-- 引数をそのまま返す関数 -/
def idDecl : String := "@DST id_@DST(@DST v) { return v; }"

/-- 前後に値を置いた構造体 -/
def recDecl : String := "struct Rec_@DST { @DST before; @DST target; @DST after; }"

/-- 12要素の配列のリテラル（2番目が変換先。幅の広い書き込みが配列の中に収まる大きさにする） -/
def cells12 : String :=
  "[@BEF, @PRE, @AFT, @ZERO, @ZERO, @ZERO, @ZERO, @ZERO, @ZERO, @ZERO, @ZERO, @ZERO]"

/-- 型の全ての組で確かめる形（宣言の初期化、実引数、`return`） -/
def matrixShapes : List Shape := [
  { tag := "init", place := "PL-01", title := "ローカル変数の宣言の初期化"
    body := ["@DST before = @BEF;", "@DST target = @VAL;", "@DST after = @AFT;", show3 "before" "target" "after"]
    out := [.bef, .res, .aft]
    paths := [.run, .lit, .const] },
  { tag := "arg", place := "PL-04", title := "関数の実引数"
    decls := [idDecl]
    body := ["@DST target = id_@DST(@VAL);", show1 "target"] },
  { tag := "ret", place := "PL-05", title := "`return` の値"
    decls := ["@DST ret_@TAG(@PARAM) { return @VAL; }"]
    body := ["@DST target = ret_@TAG(@ARG);", show1 "target"] } ]

/-- 複合代入の形（`CM-OP-09` が扱うので、少数の組だけで確かめる） -/
def compoundShape : Shape :=
  { tag := "compound", place := "PL-03", title := "複合代入の右辺（左辺は `0`）"
    body := ["@DST before = @BEF;", "@DST target = @ZERO;", "@DST after = @AFT;", "target += @VAL;", show3 "before" "target" "after"]
    out := [.bef, .res, .aft]
    compound := true }

/-- 代表の型の組で確かめる形 -/
def placeShapes : List Shape := [
  { tag := "assign", place := "PL-02", title := "ローカル変数への代入"
    body := ["@DST before = @BEF;", "@DST target = @PRE;", "@DST after = @AFT;", "target = @VAL;", show3 "before" "target" "after"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "method_arg", place := "PL-06", title := "メソッドの実引数"
    decls := ["struct Mb_@DST { int pad; }", "impl Mb_@DST { @DST take(@DST v) { return v; } }"]
    body := ["Mb_@DST b = {pad: 1};", "@DST target = b.take(@VAL);", show1 "target"] },
  { tag := "method_ret", place := "PL-06", title := "メソッドの `return` の値"
    decls := ["struct Mr_@TAG { int pad; }", "impl Mr_@TAG { @DST get(@PARAM) { return @VAL; } }"]
    body := ["Mr_@TAG b = {pad: 1};", "@DST target = b.get(@ARG);", show1 "target"] },
  { tag := "static_arg1", place := "PL-07", title := "静的メソッドの第1引数"
    decls := ["struct Sa_@DST { int pad; }",
      "impl Sa_@DST { static @DST first(@DST v) { return v; } static @DST second(int k, @DST v) { return v; } }"]
    body := ["@DST target = Sa_@DST::first(@VAL);", show1 "target"] },
  { tag := "static_arg2", place := "PL-07", title := "静的メソッドの第2引数"
    decls := ["struct Sa_@DST { int pad; }",
      "impl Sa_@DST { static @DST first(@DST v) { return v; } static @DST second(int k, @DST v) { return v; } }"]
    body := ["@DST target = Sa_@DST::second(0, @VAL);", show1 "target"] },
  { tag := "ctor_arg1", place := "PL-07", title := "コンストラクタの第1引数（`T c(x);`）"
    decls := ["struct Ct_@DST { @DST before; @DST v; @DST after; }",
      "impl Ct_@DST { self(@DST a) { self.before = @BEF; self.v = a; self.after = @AFT; } overload self(int k, @DST a) { self.before = @BEF; self.v = a; self.after = @AFT; } }"]
    body := ["Ct_@DST c(@VAL);", show3 "c.before" "c.v" "c.after"]
    out := [.bef, .res, .aft] },
  { tag := "ctor_arg2", place := "PL-07", title := "コンストラクタの第2引数（`T c(5, x);`）"
    decls := ["struct Ct_@DST { @DST before; @DST v; @DST after; }",
      "impl Ct_@DST { self(@DST a) { self.before = @BEF; self.v = a; self.after = @AFT; } overload self(int k, @DST a) { self.before = @BEF; self.v = a; self.after = @AFT; } }"]
    body := ["Ct_@DST c(5, @VAL);", show3 "c.before" "c.v" "c.after"]
    out := [.bef, .res, .aft] },
  { tag := "ctor_expr", place := "PL-07", title := "コンストラクタの実引数（`T c = T(x);`）"
    decls := ["struct Ct_@DST { @DST before; @DST v; @DST after; }",
      "impl Ct_@DST { self(@DST a) { self.before = @BEF; self.v = a; self.after = @AFT; } overload self(int k, @DST a) { self.before = @BEF; self.v = a; self.after = @AFT; } }"]
    body := ["Ct_@DST c = Ct_@DST(@VAL);", show3 "c.before" "c.v" "c.after"]
    out := [.bef, .res, .aft] },
  { tag := "iface_arg", place := "PL-08", title := "インターフェースの値を経由したメソッドの実引数"
    decls := ["interface If_@DST { @DST take(@DST v); }", "struct Im_@DST { int pad; }",
      "impl Im_@DST for If_@DST { @DST take(@DST v) { return v; } }"]
    body := ["Im_@DST m = {pad: 1};", "If_@DST s = m;", "@DST target = s.take(@VAL);", show1 "target"] },
  { tag := "iface_ret", place := "PL-08", title := "インターフェースを実装したメソッドの `return` の値"
    decls := ["interface Ir_@TAG { @DST get(@PARAM); }", "struct Iq_@TAG { int pad; }",
      "impl Iq_@TAG for Ir_@TAG { @DST get(@PARAM) { return @VAL; } }"]
    body := ["Iq_@TAG m = {pad: 1};", "Ir_@TAG s = m;", "@DST target = s.get(@ARG);", show1 "target"] },
  { tag := "fnptr_local_arg", place := "PL-09", title := "ローカルの関数ポインタを経由した呼び出しの実引数"
    decls := [idDecl]
    body := ["@DST*(@DST) f = id_@DST;", "@DST target = f(@VAL);", show1 "target"] },
  { tag := "fnptr_param_arg", place := "PL-09", title := "関数ポインタの仮引数を経由した呼び出しの実引数"
    decls := [idDecl, "@DST via_@TAG(@DST*(@DST) f@CPARAM) { return f(@VAL); }"]
    body := ["@DST target = via_@TAG(id_@DST@CARG);", show1 "target"] },
  { tag := "fnptr_ret", place := "PL-09", title := "関数ポインタを経由した呼び出しの戻り値で初期化する"
    decls := ["@SRC same_@SRC(@SRC v) { return v; }"]
    body := ["@SRC*(@SRC) f = same_@SRC;", "@DST target = f(@VAL);", show1 "target"]
    paths := [.run] },
  { tag := "lambda_arg", place := "PL-10", title := "ラムダの呼び出しの実引数"
    body := ["auto f = (@DST v) => v;", "@DST target = f(@VAL);", show1 "target"] },
  { tag := "lambda_body", place := "PL-10", title := "ラムダの本体の中の宣言の初期化"
    body := ["auto f = (@SRC v) => { @DST r = v; return r; };", "@DST target = f(@VAL);", show1 "target"]
    paths := [.run] },
  { tag := "capture", place := "PL-25", title := "ラムダがキャプチャした値で、本体の中の宣言を初期化する"
    body := ["@SRC held = @VAL;", "auto f = (int k) => { @DST r = held; return r; };", "@DST target = f(0);", show1 "target"]
    paths := [.run] },
  { tag := "generic_bound", place := "PL-11", title := "ジェネリック関数の、束縛の決まった型パラメータの位置の実引数"
    decls := ["<T> T second_of(T a, T b) { return b; }"]
    body := ["@DST first = @ZERO;", "@DST target = second_of(first, @VAL);", show1 "target"] },
  { tag := "generic_fixed", place := "PL-11", title := "ジェネリック関数の、型パラメータを含まない仮引数の実引数"
    decls := ["<T> @DST fixed_@DST(T a, @DST n) { return n; }"]
    body := ["@DST target = fixed_@DST(1, @VAL);", show1 "target"] },
  { tag := "generic_explicit", place := "PL-11", title := "型引数を明示したジェネリック関数の実引数"
    decls := ["<T> T ident_of(T a) { return a; }"]
    body := ["@DST target = ident_of<@DST>(@VAL);", show1 "target"] },
  { tag := "generic_method", place := "PL-11", title := "ジェネリック構造体のメソッドの実引数"
    decls := ["struct Gb<T> { T before; T v; T after; }", "impl<T> Gb<T> { T put(T x) { self.v = x; return self.v; } }"]
    body := ["Gb<@DST> g = {before: @BEF, v: @ZERO, after: @AFT};", "@DST target = g.put(@VAL);", show3 "g.before" "target" "g.after"]
    out := [.bef, .res, .aft] },
  { tag := "generic_field", place := "PL-11", title := "ジェネリック構造体のリテラルのフィールド"
    decls := ["struct Gb<T> { T before; T v; T after; }", "impl<T> Gb<T> { T put(T x) { self.v = x; return self.v; } }"]
    body := ["Gb<@DST> g = {before: @BEF, v: @VAL, after: @AFT};", show3 "g.before" "g.v" "g.after"]
    out := [.bef, .res, .aft] },
  { tag := "field_init", place := "PL-12", title := "構造体リテラルのフィールド"
    decls := [recDecl]
    body := ["Rec_@DST s = {before: @BEF, target: @VAL, after: @AFT};", show3 "s.before" "s.target" "s.after"]
    out := [.bef, .res, .aft] },
  { tag := "field_init_named", place := "PL-12", title := "型の名前を付けた構造体リテラルのフィールド"
    decls := [recDecl]
    body := ["Rec_@DST s = Rec_@DST{before: @BEF, target: @VAL, after: @AFT};", show3 "s.before" "s.target" "s.after"]
    out := [.bef, .res, .aft] },
  { tag := "field_assign", place := "PL-13", title := "フィールドへの代入"
    decls := [recDecl]
    body := ["Rec_@DST s = {before: @BEF, target: @PRE, after: @AFT};", "s.target = @VAL;", show3 "s.before" "s.target" "s.after"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "array_lit", place := "PL-14", title := "型を書いた固定長配列のリテラルの要素"
    body := ["@DST[3] a = [@BEF, @VAL, @AFT];", show3 "a[0]" "a[1]" "a[2]"]
    out := [.bef, .res, .aft] },
  { tag := "slice_lit", place := "PL-14", title := "型を書いたスライスのリテラルの要素"
    body := ["@DST[] a = [@BEF, @VAL, @AFT];", show3 "a[0]" "a[1]" "a[2]"]
    out := [.bef, .res, .aft] },
  { tag := "array_lit_arg", place := "PL-14", title := "スライスの仮引数へ渡す配列リテラルの要素"
    decls := ["@DST mid_@DST(@DST[] xs) { return xs[1]; }"]
    body := ["@DST target = mid_@DST([@BEF, @VAL, @AFT]);", show1 "target"] },
  { tag := "elem_assign", place := "PL-15", title := "固定長配列の要素への代入"
    body := ["@DST[3] a = [@BEF, @PRE, @AFT];", "a[1] = @VAL;", show3 "a[0]" "a[1]" "a[2]"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "slice_elem_assign", place := "PL-15", title := "スライスの要素への代入"
    body := ["@DST[] a = [@BEF, @PRE, @AFT];", "a[1] = @VAL;", show3 "a[0]" "a[1]" "a[2]"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "push", place := "PL-16", title := "`push` の実引数"
    body := ["@DST[] a = [@BEF];", "a.push(@VAL);", "a.push(@AFT);", show3 "a[0]" "a[1]" "a[2]"]
    out := [.bef, .res, .aft] },
  { tag := "enum_payload", place := "PL-17", title := "enumのバリアントの構築の実引数（ペイロード）"
    decls := ["enum En_@DST { Hold(@DST), Empty }",
      "@DST en_get_@DST(En_@DST c) { return match (c) { En_@DST::Hold(v) => v, En_@DST::Empty => @ZERO, }; }"]
    body := ["En_@DST c = En_@DST::Hold(@VAL);", "@DST target = en_get_@DST(c);", show1 "target"] },
  { tag := "option_some", place := "PL-17", title := "`Option::Some` の実引数（ペイロード）"
    body := ["Option<@DST> o = Option::Some(@VAL);", "@DST target = match (o) { Option::Some(v) => v, Option::None => @ZERO, };", show1 "target"] },
  { tag := "ptr_assign", place := "PL-19", title := "ポインタを経由した代入（`*p = x`）"
    body := ["@DST before = @BEF;", "@DST target = @PRE;", "@DST after = @AFT;", "@DST* p = &target;", "*p = @VAL;", show3 "before" "target" "after"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "ptr_field_assign", place := "PL-19", title := "ポインタを経由したフィールドへの代入（`p->f = x`）"
    decls := [recDecl]
    body := ["Rec_@DST s = {before: @BEF, target: @PRE, after: @AFT};", "Rec_@DST* p = &s;", "p->target = @VAL;", show3 "s.before" "s.target" "s.after"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "ptr_index_assign", place := "PL-19", title := "ポインタの添字を経由した代入（`p[1] = x`。値もポインタの添字で読む）"
    body := ["@DST[3] a = [@BEF, @PRE, @AFT];", "@DST* p = &a[0];", "p[1] = @VAL;", show3 "p[0]" "p[1]" "p[2]"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "self_field_assign", place := "PL-20", title := "`self` のフィールドへの代入"
    decls := ["struct Sf_@TAG { @DST before; @DST target; @DST after; }", "impl Sf_@TAG { void set(@PARAM) { self.target = @VAL; } }"]
    body := ["Sf_@TAG s = {before: @BEF, target: @PRE, after: @AFT};", "s.set(@ARG);", show3 "s.before" "s.target" "s.after"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "self_elem_assign", place := "PL-20", title := "`self` の固定長配列のフィールドの要素への代入"
    decls := ["struct Se_@TAG { @DST[12] cells; }", "impl Se_@TAG { void set(@PARAM) { self.cells[1] = @VAL; } }"]
    body := ["Se_@TAG s = {cells: " ++ cells12 ++ "};", "s.set(@ARG);", show3 "s.cells[0]" "s.cells[1]" "s.cells[2]"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "self_slice_elem_assign", place := "PL-20", title := "`self` のスライスのフィールドの要素への代入"
    decls := ["struct Ss_@TAG { @DST[] cells; }", "impl Ss_@TAG { void set(@PARAM) { self.cells[1] = @VAL; } }"]
    body := ["Ss_@TAG s = {cells: [@BEF, @PRE, @AFT]};", "s.set(@ARG);", show3 "s.cells[0]" "s.cells[1]" "s.cells[2]"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "ptr_elem_assign", place := "PL-20", title := "ポインタを経由した、固定長配列のフィールドの要素への代入"
    decls := ["struct Pe_@DST { @DST[12] cells; }"]
    body := ["Pe_@DST s = {cells: " ++ cells12 ++ "};", "Pe_@DST* p = &s;", "p->cells[1] = @VAL;", show3 "s.cells[0]" "s.cells[1]" "s.cells[2]"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "global_init", place := "PL-21", title := "グローバル変数の、定数だけの初期化子"
    decls := ["@DST gib_@TAG = @BEF;", "@DST gi_@TAG = @VAL;", "@DST gia_@TAG = @AFT;"]
    body := [show3 "gib_@TAG" "gi_@TAG" "gia_@TAG"]
    out := [.bef, .res, .aft]
    paths := [.lit] },
  { tag := "global_init_call", place := "PL-21", title := "グローバル変数の、実行時に評価する初期化子"
    decls := ["@SRC gcs_@TAG() { return @VAL; }", "@DST gcb_@TAG = @BEF;", "@DST gc_@TAG = gcs_@TAG();", "@DST gca_@TAG = @AFT;"]
    body := [show3 "gcb_@TAG" "gc_@TAG" "gca_@TAG"]
    out := [.bef, .res, .aft]
    paths := [.lit] },
  { tag := "global_assign", place := "PL-21", title := "グローバル変数への代入"
    decls := ["@DST ga_@TAG = @ZERO;"]
    body := ["ga_@TAG = @PRE;", show1 "ga_@TAG", "ga_@TAG = @VAL;", show1 "ga_@TAG"]
    pre := true
    preLine := true },
  { tag := "global_field_assign", place := "PL-21", title := "グローバル変数の構造体のフィールドへの代入"
    decls := ["struct Gr_@DST { @DST before; @DST target; @DST after; long guard1; long guard2; }",
      "Gr_@DST gr_@TAG = {before: @BEF, target: @ZERO, after: @AFT, guard1: (33 as long), guard2: (44 as long)};"]
    body := ["gr_@TAG.before = @BEF;", "gr_@TAG.after = @AFT;", "gr_@TAG.guard1 = (33 as long);", "gr_@TAG.guard2 = (44 as long);",
      "gr_@TAG.target = @PRE;", "gr_@TAG.target = @VAL;",
      "println(\"{@SHOW(gr_@TAG.before)} {@SHOW(gr_@TAG.target)} {@SHOW(gr_@TAG.after)} {gr_@TAG.guard1} {gr_@TAG.guard2}\");"]
    pre := true
    out := [.bef, .res, .aft, .lit "33", .lit "44"] },
  { tag := "global_elem_assign", place := "PL-21", title := "グローバル変数の配列の要素への代入"
    decls := ["@DST[3] ge_@TAG = [@BEF, @ZERO, @AFT];"]
    body := ["ge_@TAG[0] = @BEF;", "ge_@TAG[2] = @AFT;", "ge_@TAG[1] = @PRE;", "ge_@TAG[1] = @VAL;", show3 "ge_@TAG[0]" "ge_@TAG[1]" "ge_@TAG[2]"]
    pre := true
    out := [.bef, .res, .aft] },
  { tag := "static_init", place := "PL-22", title := "`static` 変数の、定数だけの初期化子"
    decls := ["@DST si_@TAG() { static @DST s = @VAL; return s; }"]
    body := ["@DST target = si_@TAG();", show1 "target"]
    paths := [.lit] },
  { tag := "static_assign", place := "PL-22", title := "`static` 変数への代入"
    body := ["static @DST s = @ZERO;", "s = @PRE;", show1 "s", "s = @VAL;", show1 "s"]
    pre := true
    preLine := true },
  { tag := "match_same", place := "PL-23", title := "式形式の `match` の、型が同じアームの値（式の全体が変換先の型の位置にある）"
    body := ["int k0 = 0;", "int k1 = 1;", "@DST target = match (k0) { 0 => @VAL, _ => @ALT, };",
      "@DST other = match (k1) { 0 => @VAL, _ => @ALT, };", show2 "target" "other"]
    out := [.res, .alt] },
  { tag := "match_mixed", place := "PL-23", title := "式形式の `match` の、型の違うアームの値（先のアームが変換元の型）"
    body := ["int k0 = 0;", "int k1 = 1;", "@DST target = match (k0) { 0 => @VAL, _ => @OTH, };",
      "@DST other = match (k1) { 0 => @VAL, _ => @OTH, };", show2 "target" "other"]
    out := [.res, .oth]
    mixed := true },
  { tag := "match_mixed_rev", place := "PL-23", title := "式形式の `match` の、型の違うアームの値（先のアームが変換先の型）"
    body := ["int k0 = 0;", "int k1 = 1;", "@DST target = match (k1) { 0 => @OTH, _ => @VAL, };",
      "@DST other = match (k0) { 0 => @OTH, _ => @VAL, };", show2 "target" "other"]
    out := [.res, .oth]
    mixed := true },
  { tag := "ternary_same", place := "PL-24", title := "三項演算子の、型が同じ枝の値（式の全体が変換先の型の位置にある）"
    body := ["bool c1 = true;", "bool c0 = false;", "@DST target = c1 ? (@VAL) : (@ALT);",
      "@DST other = c0 ? (@VAL) : (@ALT);", show2 "target" "other"]
    out := [.res, .alt] },
  { tag := "ternary_mixed", place := "PL-24", title := "三項演算子の、型の違う枝の値（真の枝が変換元の型）"
    body := ["bool c1 = true;", "bool c0 = false;", "@DST target = c1 ? (@VAL) : (@OTH);",
      "@DST other = c0 ? (@VAL) : (@OTH);", show2 "target" "other"]
    out := [.res, .oth]
    mixed := true },
  { tag := "ternary_mixed_rev", place := "PL-24", title := "三項演算子の、型の違う枝の値（真の枝が変換先の型）"
    body := ["bool c1 = true;", "bool c0 = false;", "@DST target = c0 ? (@OTH) : (@VAL);",
      "@DST other = c1 ? (@OTH) : (@VAL);", show2 "target" "other"]
    out := [.res, .oth]
    mixed := true },
  { tag := "default_lit", place := "PL-27", title := "デフォルト引数の、定数の式"
    decls := ["@DST dl_@TAG(int k, @DST v = @VAL) { return v; }"]
    body := ["@DST target = dl_@TAG(0);", show1 "target"]
    paths := [.lit] },
  { tag := "default_global", place := "PL-27", title := "デフォルト引数の、グローバル変数の参照"
    decls := ["@SRC dgv_@PAIR = @SZERO;", "@DST dg_@PAIR(int k, @DST v = dgv_@PAIR) { return v; }"]
    body := ["dgv_@PAIR = @VAL;", "@DST target = dg_@PAIR(0);", show1 "target"]
    paths := [.run] },
  { tag := "default_call", place := "PL-27", title := "デフォルト引数の、関数の呼び出し"
    decls := ["@SRC dcs_@TAG() { return @VAL; }", "@DST dc_@TAG(int k, @DST v = dcs_@TAG()) { return v; }"]
    body := ["@DST target = dc_@TAG(0);", show1 "target"]
    paths := [.lit] } ]

/--
変換の後の値を、続けて別の型へ変換する形。
符号だけが違う整数の型の間の変換の後の値が、変換先の型の値として正規化されていることを確かめる。
-/
def chainShape : Shape :=
  { tag := "chain", place := "PL-01", title := "変換の後の値を、続けて `long` と `double` へ変換する（宣言の初期化）"
    decls := (NumTy.flt .double).showDecls
    body := ["@DST target = @VAL;", "long wide = target;", "double real = target;",
      "println(\"{@SHOW(target)} {wide} {bits_of_double(real)}\");"]
    out := [.res, .thenTo (.int .long), .thenTo (.flt .double)] }

/-- 全ての形 -/
def allShapes : List Shape := matrixShapes ++ [compoundShape, chainShape] ++ placeShapes

-- 組み合わせの名前の頭は、形ごとに違う
#guard (allShapes.map (·.tag)).length == (dedup (allShapes.map (·.tag))).length

-- 値を受け取る宣言は、検査の関数ごとに違う名前にする（実行時の経路と定数の経路で、同じ名前の別の宣言にならないようにする）
#guard allShapes.all fun sh => sh.decls.all fun d =>
  !(["@VAL", "@PARAM", "@ARG", "@CPARAM", "@CARG"].any (Str.hasSub d ·)) || Str.hasSub d "@TAG"

-- 変換元の型を含む宣言は、変換先の型だけで決まる名前にしない
#guard allShapes.all fun sh => sh.decls.all fun d =>
  !Str.hasSub d "@SRC" || Str.hasSub d "@TAG" || Str.hasSub d "@PAIR" || !Str.hasSub d "@DST"

-- 先に入れる値を使う形だけが、`@PRE` を書く
#guard allShapes.all fun sh => sh.pre == sh.body.any (Str.hasSub · "@PRE")

end CmVerify.Items.Cm.Conv06
