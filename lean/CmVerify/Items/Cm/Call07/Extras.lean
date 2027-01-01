import CmVerify.Items.Cm.Call07.Places

/-!
# CM-CALL-07 の、表に入らない検査

- `count_` — 演算子の本体が、演算1回につき1回だけ呼ばれることと、導かれる比較に渡る値の順序
- `derive_` — `<` が全順序でないときと、`==` と矛盾するときの、導かれる比較の値
- `body_` — 演算子の本体に書ける文（`static` 変数、定数、関数の呼び出し、他の演算子、グローバル変数など）
- `method_` — メソッドの中で、`self` を演算子の被演算子にする形と、演算の結果をローカル変数や仮引数へ入れ直す形
- `generic_` — ジェネリック構造体の比較演算子と、境界のあるジェネリック関数（`generic_special_` は、特殊化に実装した算術とビットの演算子）
- `result_` — 戻り値の型が、左の値の型と違う演算子
- `example_` — チュートリアルの例
- `reject_` — コンパイルエラーになる形
-/

namespace CmVerify.Items.Cm.Call07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Operator

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (.exact ·)
/-- 真偽の並びの行 -/
def bools (bs : List Bool) : String := " ".intercalate (bs.map toString)

/-! ## 本体が呼ばれる回数 -/

/-- 呼ばれるたびに、数字を1桁ずつ記録する演算子を持つ構造体（記録は、本体から呼ぶ普通の関数で行う） -/
def countDecls : List String :=
  [ "struct Cn { int x; }", "int cn_log = 0;", "void cn_note(int n) { cn_log = cn_log * 10 + n; }",
    "void cn_show(string t) { println(\"{t} {cn_log}\"); cn_log = 0; }",
    "impl Cn {\n    operator Cn +(Cn o) { cn_note(1); return Cn{x: self.x * 2 + o.x}; }\n    operator Cn *(Cn o) { cn_note(2); return Cn{x: self.x * o.x + 1}; }\n    operator bool ==(Cn o) { cn_note(self.x); cn_note(o.x); return self.x == o.x; }\n    operator bool <(Cn o) { cn_note(self.x); cn_note(o.x); return self.x < o.x; }\n}" ]

/-- `Cn` の演算子 -/
def countDefs : Defs Int :=
  { arith := fun | .add => some fun a b => a * 2 + b | .mul => some fun a b => a * b + 1 | _ => none
    eq := some (· == ·), lt := some (· < ·) }

/-- 比較の1回の呼び出しで記録される2桁（元の演算子に渡る、左と右の値） -/
def pairLog (op : CmpOp) (a b : Nat) : Nat := if (derivation op).swap then b * 10 + a else a * 10 + b

/-- 式の本体が記録する数字の並び（`+` は `1`、`*` は `2`。内側の演算を先に呼ぶ） -/
def callLog : Expr Int → String
  | .leaf .. => ""
  | .bin op l r => callLog l ++ callLog r ++ (if op == .add then "1" else "2")

/-- 条件の本体が記録する数字の並び（比較の1回が2桁。`&&` と `||` の右は、左の値で決まれば記録しない） -/
def condLog : Cond Int → String
  | .cmp op (.leaf _ a) (.leaf _ b) => toString (pairLog op a.toNat b.toNat)
  | .cmp .. => ""
  | .and l r => if l.eval countDefs == some true then condLog l ++ condLog r else condLog l
  | .or l r => if l.eval countDefs == some true then condLog l else condLog l ++ condLog r
  | .not c => condLog c

/-- 回数の検査の変数 -/
def ca : Expr Int := .leaf "a" 3
def cb : Expr Int := .leaf "b" 5

/-- 回数を確かめる式 -/
def countExprs : List (Expr Int) := [.bin .add ca cb, .bin .add (.bin .add ca cb) ca, .bin .add ca (.bin .mul cb ca)]
/-- 回数を確かめる条件（右を評価しない `&&` と、評価する `||` と `&&`） -/
def countConds : List (Cond Int) := [.and (.cmp .eq ca cb) (.cmp .lt ca cb), .or (.cmp .ne ca cb) (.cmp .lt ca cb), .or (.cmp .eq ca cb) (.cmp .lt ca cb), .and (.cmp .lt ca cb) (.cmp .gt cb ca)]

-- 記録の長さは、意味論の定義が数える、本体が呼ばれる回数と同じである
#guard countExprs.all fun e => (callLog e).length == e.calls
#guard countConds.all fun c => some (condLog c).length == (c.calls countDefs).map (· * 2)

/-- 式の値と、本体の呼び出しの記録の行 -/
def exprLine (e : Expr Int) : String := s!"{(e.eval countDefs).get!} {callLog e}"

/-- 回数の検査 -/
def countCases : List ExecCase :=
  let vars := ["Cn a = Cn{x: 3};", "Cn b = Cn{x: 5};"]
  let sum := (countDefs.arith .add).get!
  (cmps.map fun op =>
    { name := s!"count_{op.name}", decls := countDecls
      body := vars ++ [s!"bool r = a {op.symbol} b;", "cn_show(\"{r}\");"]
      expect := exacts [s!"{(Operator.compare countDefs op 3 5).get!} {pairLog op 3 5}"] : ExecCase }) ++
  [ { name := "count_add", decls := countDecls, body := vars ++ [s!"Cn r = {countExprs[0]!.source};", "cn_show(\"{r.x}\");"], expect := exacts [exprLine countExprs[0]!] },
    { name := "count_add_assign", decls := countDecls, body := vars ++ ["a += b;", "cn_show(\"{a.x}\");"], expect := exacts [exprLine countExprs[0]!] },
    { name := "count_chain", decls := countDecls, body := vars ++ [s!"Cn r = {countExprs[1]!.source};", "cn_show(\"{r.x}\");", s!"r = {countExprs[2]!.source};", "cn_show(\"{r.x}\");"]
      expect := exacts [exprLine countExprs[1]!, exprLine countExprs[2]!] },
    { name := "count_unused", decls := countDecls, body := vars ++ ["a + b;", "cn_show(\"unused\");", "Cn r = a * b;", "cn_show(\"kept\");"], expect := exacts ["unused 1", "kept 2"] },
    { name := "count_short_circuit", decls := countDecls
      body := vars ++ ["bool t = false;"] ++ countConds.flatMap fun c => [s!"t = {c.source};", "cn_show(\"{t}\");"]
      expect := exacts (countConds.map fun c => s!"{(c.eval countDefs).get!} {condLog c}") },
    { name := "count_loop", decls := countDecls
      body := vars ++ ["for (int i = 0; i < 4; i++) { a += b; }", "cn_show(\"{a.x}\");", "int n = 0;", "Cn c = Cn{x: 1};", "while (c < b) { c = Cn{x: c.x + 2}; n++; }", "cn_show(\"{n}\");"]
      expect := exacts [s!"{(List.range 4).foldl (fun acc _ => sum acc 5) 3} 1111", "2 153555"] } ]

/-! ## 導出の式 -/

/-- 導出の式の検査（`<` の本体と、値の組を与える） -/
def deriveCases : List ExecCase :=
  let decls (n lt : String) := [s!"struct {n} \{ int x; int y; }", s!"impl {n} \{\n    operator bool <({n} o) \{ return {lt}; }\n    operator bool ==({n} o) \{ return self.y == o.y; }\n}",
    s!"void all_{n}({n} l, {n} r) \{ println(\"" ++ " ".intercalate (cmps.map fun op => "{l " ++ op.symbol ++ " r}") ++ "\"); }"]
  let mk (n lt : String) (f : Int × Int → Int × Int → Bool) (name : String) : ExecCase :=
    let d : Defs (Int × Int) := { lt := some f, eq := some fun a b => a.2 == b.2 }
    let vs : List (Int × Int) := [(1, 5), (2, 3), (2, 5), (3, 6)]
    { name := s!"derive_{name}", decls := decls n lt
      body := [s!"{n}[4] xs = [{", ".intercalate (vs.map fun v => s!"{n}\{x: {v.1}, y: {v.2}}")}];",
        "for (int i = 0; i < 4; i++) { for (int j = 0; j < 4; j++) { " ++ s!"all_{n}(xs[i], xs[j]);" ++ " } }"]
      expect := vs.flatMap fun a => vs.map fun b => .exact (bools (cmps.map fun op => (Operator.compare d op a b).get!)) }
  [ mk "PartOrder" "self.x < o.x && self.y < o.y" (fun a b => a.1 < b.1 && a.2 < b.2) "partial_order",
    mk "OtherKey" "self.x < o.x" (fun a b => a.1 < b.1) "equality_on_other_field",
    mk "Reflexive" "self.x <= o.x" (fun a b => a.1 ≤ b.1) "reflexive_less" ]

/-! ## 演算子の本体 -/

/-- 本体の検査の宣言（`global` は構造体より前の宣言、`body` は `operator +` の本体） -/
def bodyDecls (n : String) (global : List String) (body : String) (more : String := "") : List String :=
  global ++ [s!"struct {n} \{ int x; int y; }", s!"impl {n} \{\n    operator {n} +({n} o) \{ {body} }\n{more}}"]

/-- 本体の検査（`a` は `{4, -7}`、`b` は `{30, 200}`） -/
def bodyCase (name n : String) (global : List String) (body : String) (stmts : List String) (expect : List String)
    (more : String := "") : ExecCase :=
  { name := s!"body_{name}", decls := bodyDecls n global body more
    body := [s!"{n} a = {n}\{x: 4, y: -7};", s!"{n} b = {n}\{x: 30, y: 200};"] ++ stmts, expect := exacts expect }

/-- 演算の結果を出力する文 -/
def putSum (n : String) : List String := [s!"{n} r = a + b;", "println(\"{r.x} {r.y}\");"]

/-- 正しく動く本体の検査 -/
def bodyCases : List ExecCase :=
  [ bodyCase "static" "Bs" [] "static int n = 100; n = n + self.x; return Bs{x: n, y: o.y};" (putSum "Bs" ++ ["r = b + a;", "println(\"{r.x} {r.y}\");"]) ["104 200", "134 -7"],
    bodyCase "constant" "Bk" ["const int BK_FEE = 1000;"] "return Bk{x: self.x + BK_FEE, y: o.y - BK_FEE};" (putSum "Bk") ["1004 -800"],
    bodyCase "function" "Bf" ["int bf_rate = 6;", "int bf_twice(int v) { bf_rate = bf_rate + 1; return v * bf_rate; }"] "int r = bf_twice(self.x); return Bf{x: r, y: o.y};"
      (putSum "Bf" ++ ["println(\"{bf_rate}\");"]) ["28 200", "7"],
    bodyCase "statements" "Bl" [] "Bl r = Bl{x: 0, y: 1}; for (int i = 0; i < self.x; i++) { if (i % 2 == 0) { r.x += o.x; } else { r.y -= i; } } match (r.x) { 60 => { return r; } _ => { r.x = -1; } } return r;"
      (putSum "Bl") ["60 -3"],
    bodyCase "copy_of_self" "Bc" [] "Bc r = self; r.x = r.x * 10 + o.x; return r;" (putSum "Bc" ++ ["println(\"{a.x} {a.y}\");"]) ["70 -7", "4 -7"],
    bodyCase "other_parameter_changed" "Bo" [] "o.x = o.x + 1; o.y = self.y; return o;" (putSum "Bo" ++ ["println(\"{b.x} {b.y}\");"]) ["31 -7", "30 200"],
    bodyCase "other_operator" "Bq" [] "return Bq{x: self.x * 3 + o.x, y: self.y - o.y};" ["Bq r = a - b;", "println(\"{r.x} {r.y} {a < b} {a == b} {a == a}\");"]
      [s!"{(4 * 3 + 30) * 3 + 4} {-7 - 200 - (-7 : Int)} true false true"]
      "    operator Bq -(Bq o) { Bq t = self + o; return t + self; }\n    operator bool <(Bq o) { return self.x < o.x; }\n    operator bool ==(Bq o) { return !(self < o) && !(o < self); }\n",
    bodyCase "recursion" "Br" [] "if (self.x == 0) { return Br{x: 0, y: o.y}; } Br t = Br{x: self.x - 1, y: 0} + o; return Br{x: t.x + o.x, y: t.y + 1};" (putSum "Br") ["120 204"],
    bodyCase "private_method" "Bm" [] "return Bm{x: self.scaled(3), y: o.scaled(-2)};" (putSum "Bm") ["12 -60"] "    private int scaled(int k) { return self.x * k; }\n",
    { name := "body_slice_field"
      decls := ["struct Bv { int[] v; int n; }", "impl Bv {\n    operator Bv +(Bv o) { int[] r = []; r.push(self.v[0] * 10 + o.v[0]); r.push(self.v.len() as int); return Bv{v: r, n: self.n - o.n}; }\n}"]
      body := ["Bv a = Bv{v: [70001, 2, 3], n: 9};", "Bv b = Bv{v: [5], n: -4};", "Bv r = a + b;", "println(\"{r.v[0]} {r.v[1]} {r.v.len()} {r.n}\");",
        "a += b;", "a += b;", "println(\"{a.v[0]} {a.v[1]} {a.v.len()} {a.n} {b.v[0]} {b.v.len()}\");"]
      expect := exacts ["700015 3 2 13", "7000155 2 2 17 5 1"] } ]

/-- 本体でグローバル変数を直接使う検査 -/
def globalBodyCases : List ExecCase :=
  [ bodyCase "global_read" "Ga" ["int ga_fee = 70001;"] "return Ga{x: self.x + o.x + ga_fee, y: 1};" (putSum "Ga") ["70035 1"],
    bodyCase "global_write" "Gb" ["int gb_calls = 5;"] "gb_calls = 42; return Gb{x: o.x, y: 2};" (putSum "Gb" ++ ["println(\"{gb_calls}\");"]) ["30 2", "42"],
    bodyCase "global_compound" "Gc" ["int gc_calls = 5;"] "gc_calls += 3; return Gc{x: o.x, y: 3};" (putSum "Gc" ++ ["println(\"{gc_calls}\");"]) ["30 3", "8"],
    bodyCase "global_increment" "Gd" ["int gd_calls = 5;"] "gd_calls++; return Gd{x: o.x, y: 4};" (putSum "Gd" ++ ["println(\"{gd_calls}\");"]) ["30 4", "6"],
    bodyCase "global_field_read" "Ge" ["struct GeBase { int k; long m; }", "GeBase ge_base = GeBase{k: 9, m: 6000000001};"] "return Ge{x: ge_base.k, y: o.x};" (putSum "Ge") ["9 30"],
    bodyCase "global_element_write" "Gf" ["int[3] gf_table = [10, 20, 30];"] "gf_table[1] = 77; return Gf{x: o.x, y: 5};" (putSum "Gf" ++ ["println(\"{gf_table[0]} {gf_table[1]} {gf_table[2]}\");"]) ["30 5", "10 77 30"],
    bodyCase "global_string" "Gg" ["string gg_log = \"s\";"] "gg_log = gg_log + \"t\"; return Gg{x: o.x, y: 6};" (putSum "Gg" ++ ["println(\"{gg_log}\");"]) ["30 6", "st"] ]

/-! ## メソッドの中の `self` -/

/-- メソッドの中で `self` を被演算子にする検査の宣言（`first` なら、演算子の `impl` を、メソッドの `impl` より前に置く） -/
def methodCase (name n fields opBody : String) (methods : List String) (stmts expect : List String) (first : Bool) : ExecCase :=
  let ops := s!"impl {n} \{\n    operator {n} +({n} o) \{ {opBody} }\n    operator {n} *(int k) \{ return {n}\{x: self.x * k, y: self.y - k}; }\n    operator bool <({n} o) \{ return self.x < o.x; }\n    operator bool ==({n} o) \{ return self.x == o.x; }\n}"
  let ms := s!"impl {n} \{\n{"\n".intercalate (methods.map ("    " ++ ·))}\n}"
  { name := s!"method_{name}", decls := [s!"struct {n} \{ {fields} }"] ++ (if first then [ops, ms] else [ms, ops])
    body := [s!"{n} a = {n}\{x: 7, y: 20};", s!"{n} b = {n}\{x: 2, y: 50};"] ++ stmts, expect := exacts expect }

/-- `{x * 3 + o.x, y - o.y}` を返す本体 -/
def triple (n : String) : String := s!"return {n}\{x: self.x * 3 + o.x, y: self.y - o.y};"

/-- 演算子の `impl` を先に書いた、メソッドの中の `self` の検査と、`self` を右に書いた検査 -/
def methodCases : List ExecCase :=
  let ints := "int x; int y;"
  let out := ["println(\"{r.x} {r.y}\");"]
  let cmpBody := ["bool lt(OP o) { return self < o; }", "bool gt(OP o) { return self > o; }", "bool le(OP o) { return self <= o; }", "bool ge(OP o) { return self >= o; }", "bool eq(OP o) { return self == o; }", "bool ne(OP o) { return self != o; }"]
  let cmpOut := ["println(\"{a.lt(b)} {a.gt(b)} {a.le(b)} {a.ge(b)} {a.eq(b)} {a.ne(b)}\");", "println(\"{a.lt(a)} {a.gt(a)} {a.le(a)} {a.ge(a)} {a.eq(a)} {a.ne(a)}\");"]
  [ methodCase "left_after_operator" "Ma" ints (triple "Ma") ["Ma add(Ma o) { Ma r = self + o; return r; }"] (["Ma r = a.add(b);"] ++ out) ["23 -30"] true,
    methodCase "left_return_after_operator" "Mb" "long x; int y;" (triple "Mb") ["Mb add(Mb o) { return self + o; }"] (["Mb r = a.add(b);"] ++ out) ["23 -30"] true,
    methodCase "scale_after_operator" "Mc" ints (triple "Mc") ["Mc scale(int k) { return self * k; }"] (["Mc r = a.scale(-4);"] ++ out) ["-28 24"] true,
    methodCase "both_after_operator" "Md" ints (triple "Md") ["Md twice() { return self + self; }"] (["Md r = a.twice();"] ++ out) ["28 0"] true,
    methodCase "right" "Me" ints (triple "Me") ["Me add(Me o) { Me r = o + self; return r; }", "bool less(Me o) { return o < self; }", "bool same(Me o) { return o == self; }"]
      (["Me r = a.add(b);"] ++ out ++ ["println(\"{a.less(b)} {b.less(a)} {a.same(a)} {a.same(b)}\");"]) ["13 30", "true false true false"] false,
    methodCase "compare_after_operator" "Mf" ints (triple "Mf") (cmpBody.map (·.replace "OP" "Mf")) cmpOut ["false true false true false true", "false false true true true false"] true ]

/-- 演算子の `impl` より前（と同じ `impl`）に書いたメソッドで、`self` を左に書いた比較の検査 -/
def selfCompareCases : List ExecCase :=
  let ints := "int x; int y;"
  [ methodCase "equal_before_operator" "Na" ints (triple "Na") ["bool same(Na o) { return self == o; }"] ["println(\"{a.same(a)} {a.same(b)}\");"] ["true false"] false,
    methodCase "less_before_operator" "Nb" ints (triple "Nb") ["bool less(Nb o) { return self < o; }"] ["println(\"{a.less(b)} {b.less(a)}\");"] ["false true"] false ]

/-- メソッドの中で、`self` を左に書いた算術とビットの演算の検査（算術は、演算子の `impl` より前か、同じ `impl` に書いたメソッド） -/
def selfArithCases : List ExecCase :=
  let ints := "int x; int y;"
  let out := ["println(\"{r.x} {r.y}\");"]
  [ methodCase "left_before_operator" "Pa" ints (triple "Pa") ["Pa add(Pa o) { Pa r = self + o; return r; }"] (["Pa r = a.add(b);"] ++ out) ["23 -30"] false,
    { name := "method_left_same_impl"
      decls := ["struct Pb { int x; int y; }", s!"impl Pb \{\n    operator Pb +(Pb o) \{ {triple "Pb"} }\n    Pb add(Pb o) \{ Pb r = self + o; return r; }\n}"]
      body := ["Pb a = Pb{x: 7, y: 20};", "Pb b = Pb{x: 2, y: 50};", "Pb r = a.add(b);"] ++ out, expect := exacts ["23 -30"] },
    methodCase "scale_before_operator" "Pc" ints (triple "Pc") ["Pc scale(int k) { Pc r = self * k; return r; }"] (["Pc r = a.scale(-4);"] ++ out) ["-28 24"] false,
    { name := "method_bitor_after_operator"
      decls := ["struct Pd { int x; int y; }", s!"impl Pd \{\n    operator Pd |(Pd o) \{ {triple "Pd"} }\n}", "impl Pd {\n    Pd join(Pd o) { Pd r = self | o; return r; }\n}"]
      body := ["Pd a = Pd{x: 7, y: 20};", "Pd b = Pd{x: 2, y: 50};", "Pd r = a.join(b);"] ++ out, expect := exacts ["23 -30"] } ]

/-- メソッドの中で、演算の結果を `self` へ入れたときに、呼び出し元のレシーバが変わることの検査（`self` は右に書き、演算の値が正しく求まる形にする） -/
def selfAssignCases : List ExecCase :=
  [ methodCase "assign_to_self" "Qa" "int x; int y;" (triple "Qa") ["void grow(Qa o) { self = o + self; }"] ["a.grow(b);", "println(\"{a.x} {a.y}\");"] ["13 30"] true ]

/-- `self` を左に書いた演算の結果を `self` へ入れたときの、演算の値の検査（同じメソッドの中で読む。呼び出し元のレシーバは確かめない） -/
def selfValueCases : List ExecCase :=
  let mk (name n stmt : String) := methodCase name n "int x; int y;" (triple n) [s!"void grow({n} o) \{ {stmt} println(\"\{self.x} \{self.y}\"); }"] ["a.grow(b);"] ["23 -30"] true
  [mk "self_assign_value" "Qb" "self = self + o;", mk "self_compound_value" "Qc" "self += o;"]

/-! ## メソッドの中のローカル変数と仮引数 -/

/-- `triple` の値 -/
def tripleVal (a b : Int × Int) : Int × Int := (a.1 * 3 + b.1, a.2 - b.2)

/-- 値の組の行 -/
def pairLine (v : Int × Int) : String := s!"{v.1} {v.2}"

/-- 配列のフィールドを持つ構造体の3つの要素 -/
def boxVals : List (Int × Int) := [(90, 1), (50, 2), (80, 3)]

/-- 別の構造体のメソッドの中で、演算の左の変数を、同じメソッドの中で書き換える検査（`first` なら、演算子の `impl` を、メソッドの `impl` より前に置く） -/
def localCase (name n method : String) (stmts expect : List String) (first : Bool := true) : ExecCase :=
  let at' (s : String) := s.replace "OP" n
  let ops := s!"impl {n} \{\n{"\n".intercalate (["+", "|", "<<"].map fun o => s!"    operator {n} {o}({n} o) \{ {triple n} }")}\n    operator bool <({n} o) \{ return self.x < o.x; }\n    operator bool ==({n} o) \{ return self.x == o.x; }\n}"
  let ms := at' ("impl OPBox { " ++ method ++ " }")
  { name := s!"method_local_{name}", decls := [s!"struct {n} \{ long x; int y; }", s!"struct {n}Box \{ {n}[3] items; }"] ++ (if first then [ops, ms] else [ms, ops])
    body := [s!"{n} a = {n}\{x: 7, y: 20};", s!"{n} b = {n}\{x: 2, y: 50};",
      s!"{n}Box box = {n}Box\{items: [{", ".intercalate (boxVals.map fun v => s!"{n}\{x: {v.1}, y: {v.2}}")}]};"] ++ stmts.map at', expect := exacts expect }

/-- 算術と比較の演算子で、左の変数を書き換える検査 -/
def localCases : List ExecCase :=
  let out := "println(\"{r.x} {r.y}\");"
  let ab := tripleVal (7, 20) (2, 50)
  let total := boxVals.foldl tripleVal (7, 20)
  [ localCase "assign" "La" "OP step(OP v, OP o) { v = v + o; return v; }" ["OP r = box.step(a, b);", out] [pairLine ab],
    localCase "compound" "Lb" "OP step(OP o) { OP v = self.items[1]; v += o; return v; }" ["OP r = box.step(b);", out] [pairLine (tripleVal boxVals[1]! (2, 50))],
    localCase "loop" "Lc" "OP total(OP start) { OP sum = start; for (int i = 0; i < 3; i++) { sum += self.items[i]; } return sum; }" ["OP r = box.total(a);", out] [pairLine total],
    localCase "overwritten" "Ld" "OP once(OP v, OP o) { OP t = v + o; v = o; return OP{x: t.x, y: t.y + v.y}; }" ["OP r = box.once(a, b);", out] [pairLine (ab.1, ab.2 + 50)],
    localCase "equal_overwritten" "Le" "bool once(OP v, OP o) { bool t = v == o; v = o; return t; }" ["println(\"{box.once(a, b)} {box.once(b, b)}\");"] ["false true"],
    localCase "largest" "Lf" "OP largest() { OP best = self.items[0]; for (int i = 1; i < 3; i++) { if (best < self.items[i]) { best = self.items[i]; } } return best; }"
      ["OP r = box.largest();", out] [pairLine (boxVals.foldl (fun best v => if best.1 < v.1 then v else best) boxVals[0]!)] ]

/-- `impl` の中の本体で、演算の左の変数を書き換える検査（`decls` と `stmts` の `OP` は、構造体の名前になる） -/
def localBodyCase (name n : String) (decls stmts : List String) (before : List String := []) : ExecCase :=
  let at' (s : String) := s.replace "OP" n
  { name := s!"method_local_{name}"
    decls := [s!"struct {n} \{ long x; int y; }", s!"impl {n} \{\n    operator {n} +({n} o) \{ {triple n} }\n}"] ++ decls.map at'
    body := [s!"{n} a = {n}\{x: 7, y: 20};", s!"{n} b = {n}\{x: 2, y: 50};"] ++ stmts.map at'
    expect := exacts (before ++ [pairLine (tripleVal (7, 20) (2, 50))]) }

/-- メソッドのほかの、`impl` の中の本体（コンストラクタ、デストラクタ、演算子、インターフェースの実装、静的メソッド）で、左の変数を書き換える検査 -/
def localBodyCases : List ExecCase :=
  let out := "println(\"{r.x} {r.y}\");"
  [ localBodyCase "constructor" "Li" ["struct OPSum { long x; int y; }", "impl OPSum { self(OP v, OP o) { v = v + o; self.x = v.x; self.y = v.y; } }"] ["OPSum r(a, b);", out],
    localBodyCase "destructor" "Lj" ["struct OPEnd { OP v; OP o; }", "impl OPEnd { ~self() { OP v = self.v; v = v + self.o; println(\"{v.x} {v.y}\"); } }"]
      ["if (a.x == 7) { OPEnd e = OPEnd{v: a, o: b}; println(\"inside {e.v.x}\"); }"] ["inside 7"],
    localBodyCase "operator_body" "Lk" ["impl OP { operator OP -(OP o) { OP v = self; v = v + o; return v; } }"] ["OP r = a - b;", out],
    localBodyCase "interface_impl" "Ll" ["interface OPJoin { OP joined(OP v, OP o); }", "struct OPTool { int id; }", "impl OPTool for OPJoin { OP joined(OP v, OP o) { v = v + o; return v; } }"]
      ["OPTool t = OPTool{id: 1};", "OP r = t.joined(a, b);", out],
    localBodyCase "static_method" "Lm" ["struct OPTool { int id; }", "impl OPTool { static OP joined(OP v, OP o) { v = v + o; return v; } }"] ["OP r = OPTool::joined(a, b);", out] ]

/-- 今の `cm` でも正しい形（ビットの演算子、演算子の `impl` より前に書いたメソッド、ジェネリック構造体のメソッド、メソッドの中のラムダ） -/
def localOkCases : List ExecCase :=
  let out := "println(\"{r.x} {r.y}\");"
  let total := boxVals.foldl tripleVal (7, 20)
  [ localCase "bits" "Lg" "OP total(OP start) { OP sum = start; for (int i = 0; i < 3; i++) { sum |= self.items[i]; } sum = sum << start; return sum; }"
      ["OP r = box.total(a);", out] [pairLine (tripleVal total (7, 20))],
    localCase "before_operator" "Lh" "OP total(OP start) { OP sum = start; for (int i = 0; i < 3; i++) { sum += self.items[i]; } sum = sum + start; return sum; }"
      ["OP r = box.total(a);", out] [pairLine (tripleVal total (7, 20))] false,
    localBodyCase "generic_struct" "Ln" ["struct OPCell<T> { T v; }", "impl<T> OPCell<T> { OP joined(OP v, OP o) { v = v + o; return v; } }"] ["OPCell<int> c = {v: 3};", "OP r = c.joined(a, b);", out],
    localBodyCase "lambda" "Lp" ["typedef OPFn = OP*(OP, OP);", "struct OPTool { int id; }", "impl OPTool { OP joined(OP v, OP o) { OPFn f = (OP p, OP q) => { p = p + q; return p; }; return f(v, o); } }"]
      ["OPTool t = OPTool{id: 1};", "OP r = t.joined(a, b);", out] ]

/-! ## ジェネリクス -/

/-- チュートリアルの `Vec2<T>`（比較演算子のジェネリックな実装） -/
def pairDecls : List String :=
  [ "struct Gv<T> { T x; T y; }",
    "impl Gv<T> for Ord {\n    operator bool <(Gv<T> other) {\n        if (self.x < other.x) { return true; }\n        if (self.x > other.x) { return false; }\n        return self.y < other.y;\n    }\n}",
    "impl Gv<T> for Eq {\n    operator bool ==(Gv<T> other) { return self.x == other.x && self.y == other.y; }\n}" ]

/-- `Vec2<T>` の演算子 -/
def pairDefs : Defs (Val × Val) :=
  { lt := some fun a b => Kind.valLt a.1 b.1 || (!Kind.valLt b.1 a.1 && Kind.valLt a.2 b.2), eq := some fun a b => a == b }

/-- 型引数ごとの検査（型の名前と、3つの値） -/
def genericStructCases : List ExecCase :=
  let table : List (String × List (Val × Val)) :=
    [ ("int", [(i 1, i 2), (i 1, i (-2000000003)), (i (-5), i 9)]), ("long", [(i 5000000001, i 2), (i 5000000001, i 3), (i 705032705, i 9)]),
      ("double", [(e 3, e 5), (e 3, e 4), (e (-9), e 100)]), ("string", [(s "ab", s "x"), (s "ab", s "w"), (s "b", s "")]) ]
  table.map fun (t, vs) =>
    { name := s!"generic_struct_{t}"
      decls := pairDecls ++ [s!"void ranks_{t}(Gv<{t}> l, Gv<{t}> r) \{ println(\"" ++ " ".intercalate (cmps.map fun op => "{l " ++ op.symbol ++ " r}") ++ "\"); }"]
      body := vs.zipIdx.map (fun (v, n) => s!"Gv<{t}> v{n} = Gv<{t}>\{x: {v.1.lit}, y: {v.2.lit}};") ++
        (List.range 3).flatMap fun a => (List.range 3).map fun b => s!"ranks_{t}(v{a}, v{b});"
      expect := vs.flatMap fun a => vs.map fun b => .exact (bools (cmps.map fun op => (Operator.compare pairDefs op a b).get!)) }

/-- ジェネリック構造体の特殊化（`Gs<int>`）に実装した、算術とビットの演算子の検査 -/
def genericSpecialCases : List ExecCase :=
  let mk (name iface op : String) (x y : Int) : ExecCase :=
    { name := s!"generic_special_{name}"
      decls := ["struct Gs<T> { T x; T y; }", s!"impl Gs<int> for {iface} \{ operator Gs<int> {op}(Gs<int> o) \{ return Gs<int>\{x: self.x * 10 + o.x, y: self.y - o.y}; } }"]
      body := ["Gs<int> a = Gs<int>{x: 1, y: 2};", "Gs<int> b = Gs<int>{x: 3, y: 40};", s!"Gs<int> c = a {op} b;", "println(\"{c.x} {c.y}\");"], expect := exacts [s!"{x} {y}"] }
  [mk "add" "Add" "+" 13 (-38), mk "and" "BitAnd" "&" 13 (-38)]

/-- 境界のあるジェネリック関数へ、演算子を定義した構造体を渡す検査 -/
def genericFunctionCases : List ExecCase :=
  let k := small.named "Gen"
  let decls := k.allDecls true
  let vars := [k.var "a" 0, k.var "b" 1]
  let mk (name : String) (more body : List String) (expect : List Line) : ExecCase := { name := s!"generic_{name}", decls := decls ++ more, body := vars ++ body, expect }
  let pick (a b : Nat) : Obj := if k.cmpVal .lt a b then k.val b else k.val a
  [ mk "max" ["<T: Ord> T gen_max(T a, T b) { return a < b ? b : a; }"] [k.put "ab" "gen_max(a, b)", k.put "ba" "gen_max(b, a)"] [line "ab" (pick 0 1), line "ba" (pick 1 0)],
    mk "clamp" ["<T: Eq + Ord> T gen_clamp(T value, T min_val, T max_val) {\n    if (value < min_val) { return min_val; }\n    if (value > max_val) { return max_val; }\n    return value;\n}"]
      [k.put "low" "gen_clamp(a, b, b)", k.put "keep" "gen_clamp(a, a, b)", k.put "keep" "gen_clamp(b, a, b)"] [line "low" (k.val 1), line "keep" (k.val 0), line "keep" (k.val 1)],
    mk "sum" ["<T: Add> T gen_sum(T a, T b) { return a + b; }"] [k.put "ab" "gen_sum(a, b)", k.put "ba" "gen_sum(b, a)"]
      [line "ab" (k.ap .add (k.val 0) (k.val 1)), line "ba" (k.ap .add (k.val 1) (k.val 0))],
    mk "shift_assign" ["<T: Shl> T gen_shift(T a, T b) { T r = a; r <<= b; return r; }"] [k.put "ab" "gen_shift(a, b)"] [line "ab" (k.ap .shl (k.val 0) (k.val 1))],
    { name := "generic_declared_interface"
      decls := ["interface Comparable<T> { operator bool <(T other); }", "struct Lap { int ms; string who; }", "impl Lap for Comparable { operator bool <(Lap other) { return self.ms % 100 < other.ms % 100; } }",
        "<T: Comparable> T lap_min(T a, T b) { return a < b ? a : b; }"]
      body := ["Lap a = Lap{ms: 105, who: \"a\"};", "Lap b = Lap{ms: 70, who: \"b\"};", "println(\"{a < b} {a >= b} {lap_min(a, b).who} {lap_min(b, a).who}\");"], expect := exacts ["true false a a"] } ]

/-- 導かれる比較の演算子を要求するインターフェースを、元の演算子の実装で満たす検査（4.2節） -/
def requireCases : List ExecCase :=
  let mk (n : String) (op : CmpOp) : ExecCase :=
    let base := if (derivation op).usesEq then "==" else "<"
    -- `<` は鍵の大小を逆にして比べ、`==` は鍵だけを比べる
    let d : Defs (Int × Int) := { eq := some fun a b => a.1 == b.1, lt := some fun a b => a.1 > b.1 }
    let vs : List (Int × Int) := [(1, 5), (2, 6), (1, 7)]
    { name := s!"generic_requires_{op.name}"
      decls := [s!"interface Has{n}<T> \{ operator bool {op.symbol}(T other); }", s!"struct {n} \{ int k; int z; }",
        s!"impl {n} for Has{n} \{ operator bool {base}({n} o) \{ return self.k {if base == "<" then ">" else base} o.k; } }",
        s!"<T: Has{n}> T pick_{n}(T a, T b) \{ return a {op.symbol} b ? a : b; }"]
      body := [s!"{n}[3] xs = [{", ".intercalate (vs.map fun v => s!"{n}\{k: {v.1}, z: {v.2}}")}];",
        "for (int i = 0; i < 3; i++) { for (int j = 0; j < 3; j++) { println(\"{xs[i] " ++ op.symbol ++ " xs[j]} {pick_" ++ n ++ "(xs[i], xs[j]).z}\"); } }"]
      expect := vs.flatMap fun a => vs.map fun b => let t := (Operator.compare d op a b).get!; .exact s!"{t} {if t then a.2 else b.2}" }
  [mk "Rqgt" .gt, mk "Rqle" .le, mk "Rqge" .ge, mk "Rqne" .ne]

/-! ## 戻り値の型が違う演算子 -/

/-- 戻り値の型が、左の値の型と違う演算子の検査 -/
def resultCases : List ExecCase :=
  let mk (name n pre ret op expr use : String) (expect : List String) : ExecCase :=
    { name := s!"result_{name}", decls := (if pre.isEmpty then [] else [pre]) ++ [s!"struct {n} \{ int x; int y; }", s!"impl {n} \{ operator {ret} {op}({n} o) \{ return {expr}; } }"]
      body := [s!"{n} a = {n}\{x: 7, y: 20};", s!"{n} b = {n}\{x: 2, y: 50};", s!"{ret} r = a {op} b;", use], expect := exacts expect }
  [ mk "int" "Ra" "" "int" "-" "self.x * 10 - o.x" "println(\"{r}\");" ["68"],
    mk "struct" "Rb" "struct RbOut { long sum; }" "RbOut" "+" "RbOut{sum: (self.x + o.y) as long}" "println(\"{r.sum}\");" ["57"],
    mk "string" "Rc" "" "string" "/" "\"{self.x}/{o.x}\"" "println(\"{r}\");" ["7/2"] ]

/-! ## チュートリアルの例 -/

/-- `docs/tutorials/ja/advanced/operators.md` の例（期待する行は、例の注釈の値） -/
def exampleCases : List ExecCase :=
  let vec := "struct Vec2 {\n    int x;\n    int y;\n}"
  let vop (o : String) := s!"    operator Vec2 {o}(Vec2 other) \{\n        return Vec2\{x: self.x {o} other.x, y: self.y {o} other.y};\n    }"
  let bop (o : String) := s!"    operator Bits {o}(Bits other) \{\n        return Bits\{value: self.value {o} other.value};\n    }"
  let base := [vec, s!"impl Vec2 \{\n{vop "+"}\n{vop "-"}\n{vop "*"}\n}"]
  let run := ["Vec2 a = Vec2{x: 10, y: 20};", "Vec2 b = Vec2{x: 3, y: 7};", "Vec2 sum = a + b;", "Vec2 diff = a - b;", "println(\"{sum.x} {sum.y} {diff.x} {diff.y}\");"]
  [ { name := "example_basic", decls := base, body := run ++ ["Vec2 prod = a * b;", "println(\"{prod.x} {prod.y}\");"], expect := exacts ["13 27 7 13", "30 140"] },
    { name := "example_compound", decls := base
      body := ["Vec2 v = Vec2{x: 10, y: 20};", "v += Vec2{x: 5, y: 3};", "println(\"{v.x} {v.y}\");", "v -= Vec2{x: 2, y: 1};", "println(\"{v.x} {v.y}\");", "v *= Vec2{x: 3, y: 2};", "println(\"{v.x} {v.y}\");"]
      expect := exacts ["15 23", "13 22", "39 44"] },
    { name := "example_compare"
      decls := ["struct Point {\n    int x;\n    int y;\n}", "impl Point for Eq {\n    operator bool ==(Point other) {\n        return self.x == other.x && self.y == other.y;\n    }\n}",
        "impl Point for Ord {\n    operator bool <(Point other) {\n        if (self.x != other.x) {\n            return self.x < other.x;\n        }\n        return self.y < other.y;\n    }\n}"]
      body := ["Point p1 = Point{x: 1, y: 2};", "Point p2 = Point{x: 3, y: 4};", "if (p1 == p2) { println(\"equal\"); }", "if (p1 < p2) { println(\"p1 < p2\"); }"], expect := exacts ["p1 < p2"] },
    { name := "example_bits", decls := ["struct Bits {\n    int value;\n}", s!"impl Bits \{\n{"\n".intercalate (["&", "|", "^", "<<", ">>"].map bop)}\n}"]
      body := ["Bits a = Bits{value: 12};", "Bits b = Bits{value: 10};", "Bits two = Bits{value: 2};", "println(\"{(a & b).value} {(a | b).value} {(a ^ b).value} {(a << two).value} {(a >> two).value}\");"], expect := exacts ["8 14 6 48 3"] } ]

/-- インターフェースを指定する形の例（`Vec2` の名前が他の例と重なるので、別のプログラムにする） -/
def exampleInterfaceCase : ExecCase :=
  { name := "example_interface"
    decls := ["struct Vec2 {\n    int x;\n    int y;\n}", "impl Vec2 for Add {\n    operator Vec2 +(Vec2 other) {\n        return Vec2{x: self.x + other.x, y: self.y + other.y};\n    }\n}",
      "impl Vec2 for Sub {\n    operator Vec2 -(Vec2 other) {\n        return Vec2{x: self.x - other.x, y: self.y - other.y};\n    }\n}"]
    body := ["Vec2 a = Vec2{x: 10, y: 20};", "Vec2 b = Vec2{x: 3, y: 7};", "Vec2 sum = a + b;", "Vec2 diff = a - b;", "println(\"{sum.x} {sum.y} {diff.x} {diff.y}\");", "a += b;", "println(\"{a.x} {a.y}\");"]
    expect := exacts ["13 27 7 13", "13 27"] }

/-- ジェネリック構造体の例 -/
def exampleGenericCase : ExecCase :=
  { name := "example_generic", decls := pairDecls.map (·.replace "Gv<" "Vec2<")
    body := ["Vec2<int> a = Vec2<int>{x: 1, y: 2};", "Vec2<int> b = Vec2<int>{x: 1, y: 3};", "println(\"{a < b} {a == b}\");"], expect := exacts ["true false"] }

/-! ## コンパイルエラー -/

/-- 文面を定めた文書が無いコンパイルエラーで照合する文字列（エラーの先頭と、型検査の診断が出す位置の行の印） -/
def anyDiag : List String := ["error: ", " --> "]

/-- コンパイルエラーの検査（`impls` は `struct Rj { int x; int y; }` の後の宣言、`stmts` は本体） -/
def reject (name : String) (impls stmts : List String) (diag : List String) : ExecCase :=
  { name := s!"reject_{name}", decls := ["struct Rj { int x; int y; }"] ++ impls
    body := ["Rj a = Rj{x: 7, y: 20};", "Rj b = Rj{x: 2, y: 50};"] ++ stmts, expect := [], ending := .reject diag }

/-- 正しくコンパイルエラーになる検査 -/
def rejectCases : List ExecCase :=
  let use := ["println(\"{a.x} {b.x}\");"]
  let eqDiag := ["Cannot compare values of struct type 'Rj' with '==' / '!=': implement Eq (with Eq) for 'Rj'"]
  let plus := "impl Rj { operator Rj +(Rj o) { return Rj{x: self.x + o.x, y: 0}; } }"
  [ reject "undefined_add" [] ["Rj c = a + b;", "println(\"{c.x}\");"] anyDiag,
    reject "undefined_shift" [plus] ["Rj c = a << b;", "println(\"{c.x}\");"] anyDiag,
    reject "undefined_sub_assign" [plus] (["a -= b;"] ++ use) anyDiag,
    reject "undefined_equal" [] ["println(\"{a == b}\");"] eqDiag,
    reject "undefined_not_equal" ["impl Rj { operator bool <(Rj o) { return self.x < o.x; } }"] ["println(\"{a != b}\");"] eqDiag,
    reject "neg_implemented" ["impl Rj for Neg { operator Rj -(Rj o) { return o; } }"] use anyDiag,
    reject "bitnot_implemented" ["impl Rj for BitNot { operator Rj ^(Rj o) { return o; } }"] use anyDiag,
    reject "neg_not_satisfied" ["<T: Neg> T rj_negate(T x) { return -x; }"] ["Rj c = rj_negate(a);", "println(\"{c.x}\");"] ["Type 'Rj' does not satisfy constraint 'Neg' for type parameter 'T' in function 'rj_negate'"],
    reject "neg_without_bound" ["<T> T rj_minus(T x) { return -x; }"] ["println(\"{rj_minus(5)}\");"] ["type parameter 'T' uses operator '-' but no declared bound provides it (declare <T: Neg>)"],
    reject "bitnot_without_bound" ["<T: Ord> T rj_invert(T x) { return ~x; }"] ["println(\"{rj_invert(5)}\");"] ["type parameter 'T' uses operator '~' but no declared bound provides it"],
    reject "unknown_interface" ["impl Rj for Nope { operator Rj +(Rj o) { return o; } }"] use anyDiag,
    reject "empty_interface_impl" ["impl Rj for Add {}"] use ["Type 'Rj' does not implement operator '+' required by interface 'Add'"],
    reject "other_operator_in_impl" ["impl Rj for Ord { operator bool ==(Rj o) { return self.x == o.x; } }"] use ["Type 'Rj' does not implement operator '<' required by interface 'Ord'"],
    reject "primitive_add_bound" ["<T: Add> T rj_sum(T a, T b) { return a + b; }"] ["println(\"{rj_sum(1, 2)}\");"] ["Type 'int' does not satisfy constraint 'Add' for type parameter 'T' in function 'rj_sum'"],
    reject "declared_signature" ["interface RjJoin { operator Rj +(Rj other); }", "impl Rj for RjJoin { operator Rj +(int n) { return Rj{x: n, y: 0}; } }"] use
      ["does not match the signature declared in interface 'RjJoin'"],
    reject "requirement_not_derived" ["interface RjAfter<T> { operator bool >(T other); }", "impl Rj for RjAfter { operator bool ==(Rj o) { return self.x == o.x; } }"] use
      ["Type 'Rj' does not implement operator '>' required by interface 'RjAfter'"] ]

/-- 今の `cm` が受理してしまう形の検査 -/
def acceptedCases : List ExecCase :=
  [ reject "undefined_less" [] ["println(\"{a < b}\");"] anyDiag,
    reject "undefined_greater_equal" ["impl Rj { operator bool ==(Rj o) { return self.x == o.x; } }"] ["println(\"{a >= b}\");"] anyDiag,
    reject "right_type" ["impl Rj { operator Rj +(int n) { return Rj{x: self.x + n, y: self.y}; } }"] ["Rj c = a + b;", "println(\"{c.y}\");"] anyDiag,
    reject "result_type" ["impl Rj { operator int -(Rj o) { return self.x - o.x; } }"] ["Rj c = a - b;", "println(\"{c.x}\");"] anyDiag ]

end CmVerify.Items.Cm.Call07
