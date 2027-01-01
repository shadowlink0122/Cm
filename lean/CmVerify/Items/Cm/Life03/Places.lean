import CmVerify.Items.Cm.Life03.Script

/-!
# `CM-LIFE-03` の、複製の場所

`docs/design/v0.18.0/lean-backend-verification.md` の「使う場所の一覧」のうち、値の複製が起こる場所を並べる。
-/

namespace CmVerify.Items.Cm.Life03

open CmVerify.Gen
open CmVerify.Gen.Zero (Kind note fn)

/-- 複製で上書きする前の値（型のゼロ値でない、もう1つの値）を持つ変数の宣言 -/
def filled (k : Kind) (v : String) : String := s!"{k.type} {v} = {k.source};"

/-- 前後にフィールドのある構造体の名前と、宣言 -/
def boxName (k : Kind) : String := s!"Box_{k.tag}"
def boxDecl (k : Kind) : String := s!"struct {boxName k} \{ tiny front; {k.type} v; tiny back; }"
def boxOf (k : Kind) (v : String) : String := s!"{boxName k} \{ front: 1, v: {v}, back: 2 }"

/-- 値を返す関数 -/
def echoName (k : Kind) : String := s!"echo_{k.tag}"
def echo (k : Kind) : String := fn s!"{k.type} {echoName k}({k.type} v)" ["return v;"]

/-- 固定長配列の型かどうか -/
def isArray (k : Kind) : Bool := k.type.endsWith "]"

/-- ジェネリックな型でないかどうか（ジェネリックな型のグローバル変数は、構文エラーになる） -/
def notGeneric (k : Kind) : Bool := !k.type.endsWith ">"

/-- 元の変数へのポインタを通して、元を読み書きする -/
def viaPointer (k : Kind) : List String := [s!"{k.type} a = {k.source};", s!"{base k}* q = &a;"]

/-- 変数、フィールド、要素への、代入と初期化 -/
def stores : List Place := [
  { name := "init", what := "変数の初期化で複製した値", copy := fun k i => ([s!"{k.type} b{i} = a;"], [s!"b{i}"]) },
  { name := "assign", what := "変数への代入で複製した値", copy := fun k i => ([filled k s!"b{i}", s!"b{i} = a;"], [s!"b{i}"]) },
  { name := "auto", what := "型を推論する宣言で複製した値", copy := fun _ i => ([s!"auto b{i} = a;"], [s!"b{i}"]) },
  { name := "chain", what := "複製の複製", copy := fun k i => ([s!"{k.type} c{i} = a;", s!"{k.type} b{i} = c{i};"], [s!"b{i}", s!"c{i}"]) },
  { name := "field_literal", what := "構造体リテラルのフィールドへ複製した値", decls := fun k => [boxDecl k]
    copy := fun k i => ([s!"{boxName k} b{i} = {boxOf k "a"};"], [s!"b{i}.v"]) },
  { name := "field_assign", what := "フィールドへの代入で複製した値", decls := fun k => [boxDecl k]
    copy := fun k i => ([s!"{boxName k} b{i} = {boxOf k k.source};", s!"b{i}.v = a;"], [s!"b{i}.v"]) },
  { name := "field_read", what := "フィールドから複製した値", decls := fun k => [boxDecl k], setup := fun k => [s!"{boxName k} o = {boxOf k k.source};"], src := fun _ => "o.v"
    copy := fun k i => ([s!"{k.type} b{i} = o.v;"], [s!"b{i}"]) },
  { name := "array_literal", what := "固定長配列のリテラルの要素へ複製した値", copy := fun k i => ([s!"{base k}[2] b{i} = [a, a];"], [s!"b{i}[1]", s!"b{i}[0]"]) },
  { name := "array_assign", what := "固定長配列の要素への代入で複製した値"
    copy := fun k i => ([filled k s!"w{i}", s!"{base k}[3] b{i} = [w{i}, w{i}, w{i}];", s!"b{i}[1] = a;"], [s!"b{i}[1]"]) },
  { name := "array_read", what := "固定長配列の要素から複製した値", setup := fun k => [filled k "w", s!"{base k}[3] o = [w, w, w];"], src := fun _ => "o[1]"
    copy := fun k i => ([s!"{k.type} b{i} = o[1];"], [s!"b{i}"]) },
  { name := "slice_literal", what := "スライスのリテラルの要素へ複製した値", copy := fun k i => ([s!"{base k}[] b{i} = [a, a];"], [s!"b{i}[1]", s!"b{i}[0]"]) },
  { name := "slice_push", what := "`push` で複製した値", setup := fun k => [s!"{k.type} a = {k.source};", s!"{base k}[] xs = [];"], copy := fun _ i => (["xs.push(a);"], [s!"xs[{i}]"]) },
  { name := "slice_pop", what := "`push` してから `pop` で取り出した値（同じ場所へ、別の値を `push` した後でも変わらない）", setup := fun k => [s!"{k.type} a = {k.source};", filled k "w", s!"{base k}[] xs = [];"]
    copy := fun k i => (["xs.push(a);", s!"{k.type} b{i} = xs.pop();", "xs.push(w);", "xs.pop();"], [s!"b{i}"]) },
  { name := "slice_assign", what := "スライスの要素への代入で複製した値"
    setup := fun k => [s!"{k.type} a = {k.source};", filled k "w", s!"{base k}[] xs = [w, w, w, w, w, w, w];"], copy := fun _ i => ([s!"xs[{i}] = a;"], [s!"xs[{i}]"]) },
  { name := "slice_read", what := "スライスの要素から複製した値", setup := fun k => [filled k "w", s!"{base k}[] o = [w, w, w];"], src := fun _ => "o[1]", copy := fun k i => ([s!"{k.type} b{i} = o[1];"], [s!"b{i}"]) },
  { name := "pointer_write", what := "ポインタの指す先への代入で複製した値", copy := fun k i => ([filled k s!"b{i}", s!"{base k}* p{i} = &b{i};", s!"*p{i} = a;"], [s!"(*p{i})"]) },
  { name := "pointer_read", what := "ポインタの指す先から複製した値", setup := viaPointer, src := fun _ => "(*q)", copy := fun k i => ([s!"{k.type} b{i} = *q;"], [s!"b{i}"]) },
  { name := "ternary", what := "三項演算子の値として複製した値", setup := fun k => [s!"{k.type} a = {k.source};", filled k "w", "int zero = 0;"]
    copy := fun k i => ([s!"{k.type} b{i} = zero == 0 ? a : w;"], [s!"b{i}"]) },
  { name := "match", what := "`match` のアームの値として複製した値", setup := fun k => [s!"{k.type} a = {k.source};", filled k "w", "int zero = 0;"]
    copy := fun k i => ([s!"{k.type} b{i} = match (zero) \{ 0 => a, _ => w };"], [s!"b{i}"]) },
  { name := "global_assign", what := "グローバル変数への代入で複製した値", allow := notGeneric, decls := fun k => (List.range 6).map fun i => s!"{k.type} g_{k.tag}{i} = {k.source};"
    copy := fun k i => ([s!"g_{k.tag}{i} = a;"], [s!"g_{k.tag}{i}"]) },
  { name := "static_assign", what := "`static` 変数への代入で複製した値", copy := fun k i => ([s!"static {k.type} b{i} = {k.source};", s!"b{i} = a;"], [s!"b{i}"]) },
  { name := "global_read", what := "グローバル変数から複製した値", allow := notGeneric, decls := fun k => [s!"{k.type} g_{k.tag} = {k.source};"]
    setup := fun k => [s!"g_{k.tag} = {k.source};"], src := fun k => s!"g_{k.tag}", copy := fun k i => ([s!"{k.type} b{i} = g_{k.tag};"], [s!"b{i}"]) },
  { name := "static_read", what := "`static` 変数から複製した値", setup := fun k => [s!"static {k.type} a = {k.source};", s!"a = {k.source};"], copy := fun k i => ([s!"{k.type} b{i} = a;"], [s!"b{i}"]) },
  { name := "blank_read", what := "初期化子なしで宣言した変数へ代入してから、複製した値", setup := fun k => [s!"{k.type} a;", s!"a = {k.source};"], copy := fun k i => ([s!"{k.type} b{i} = a;"], [s!"b{i}"]) } ]

/-- 関数、メソッド、コンストラクタを通した複製 -/
def calls : List Place := [
  { name := "return_param", what := "値渡しの仮引数を返した戻り値", decls := fun k => [echo k], copy := fun k i => ([s!"{k.type} b{i} = {echoName k}(a);"], [s!"b{i}"]) },
  { name := "return_target", what := "ポインタの指す先を返した戻り値", decls := fun k => [fn s!"{k.type} fetch_{k.tag}({base k}* p)" ["return *p;"]], setup := viaPointer, src := fun _ => "(*q)"
    copy := fun k i => ([s!"{k.type} b{i} = fetch_{k.tag}(q);"], [s!"b{i}"]) },
  { name := "return_field", what := "メソッドが返した `self` のフィールド", decls := fun k => [boxDecl k, s!"impl {boxName k} \{ {k.type} get() \{ return self.v; } }"]
    setup := fun k => [s!"{boxName k} o = {boxOf k k.source};"], src := fun _ => "o.v", copy := fun k i => ([s!"{k.type} b{i} = o.get();"], [s!"b{i}"]) },
  { name := "return_global", what := "グローバル変数を返した戻り値", allow := notGeneric, decls := fun k => [s!"{k.type} g_{k.tag} = {k.source};", fn s!"{k.type} give_{k.tag}()" [s!"return g_{k.tag};"]]
    setup := fun k => [s!"g_{k.tag} = {k.source};"], src := fun k => s!"g_{k.tag}", copy := fun k i => ([s!"{k.type} b{i} = give_{k.tag}();"], [s!"b{i}"]) },
  { name := "default_value", what := "デフォルト引数の値に書いたグローバル変数から複製した値", allow := notGeneric
    decls := fun k => [s!"{k.type} g_{k.tag} = {k.source};", fn s!"{k.type} kept_{k.tag}({k.type} v = g_{k.tag})" ["return v;"]]
    setup := fun k => [s!"g_{k.tag} = {k.source};"], src := fun k => s!"g_{k.tag}", copy := fun k i => ([s!"{k.type} b{i} = kept_{k.tag}();"], [s!"b{i}"]) },
  { name := "method_store", what := "メソッドの実引数から、`self` のフィールドへ複製した値", decls := fun k => [boxDecl k, s!"impl {boxName k} \{ void put({k.type} v) \{ self.v = v; } }"]
    copy := fun k i => ([s!"{boxName k} b{i} = {boxOf k k.source};", s!"b{i}.put(a);"], [s!"b{i}.v"]) },
  { name := "method_store_array", what := "メソッドの実引数から、`self` の固定長配列の要素へ複製した値"
    decls := fun k => [s!"struct Rack_{k.tag} \{ tiny front; {k.type}[3] vs; tiny back; }", s!"impl Rack_{k.tag} \{ void put(int i, {k.type} v) \{ self.vs[i] = v; } }"]
    setup := fun k => [s!"{k.type} a = {k.source};", filled k "w"]
    copy := fun k i => ([s!"Rack_{k.tag} b{i} = Rack_{k.tag} \{ front: 1, vs: [w, w, w], back: 2 };", s!"b{i}.put(1, a);"], [s!"b{i}.vs[1]"]) },
  { name := "constructor", what := "コンストラクタの実引数から複製した値"
    decls := fun k => [s!"struct Made_{k.tag} \{ tiny front; {k.type} v; tiny back; }", s!"impl Made_{k.tag} \{ self({k.type} v) \{ self.front = 1; self.v = v; self.back = 2; } }"]
    copy := fun k i => ([s!"Made_{k.tag} b{i}(a);"], [s!"b{i}.v"]) },
  { name := "generic_echo", what := "ジェネリック関数の仮引数と戻り値で複製した値", allow := fun k => !isArray k, decls := fun _ => ["<T> T same(T v) { return v; }"], copy := fun k i => ([s!"{k.type} b{i} = same(a);"], [s!"b{i}"]) },
  { name := "generic_cell", what := "ジェネリック構造体のフィールドへ複製した値", decls := fun _ => ["struct Holder<T> { tiny front; T v; tiny back; }"]
    copy := fun k i => ([s!"Holder<{k.type}> b{i};", s!"b{i}.v = a;"], [s!"b{i}.v"]) },
  { name := "function_pointer", what := "関数ポインタを通した呼び出しで複製した値", decls := fun k => [echo k], setup := fun k => [s!"{k.type} a = {k.source};", s!"const {plainName k}*({plainName k}) f = {echoName k};"]
    copy := fun k i => ([s!"{k.type} b{i} = f(a);"], [s!"b{i}"]) },
  { name := "lambda_echo", what := "ラムダの仮引数と戻り値で複製した値", setup := fun k => [s!"{k.type} a = {k.source};", s!"auto f = ({plainName k} v) => \{ return v; };"]
    copy := fun k i => ([s!"{k.type} b{i} = f(a);"], [s!"b{i}"]) },
  { name := "capture", what := "ラムダが、キャプチャした値を返した戻り値", copy := fun k i => ([s!"auto f{i} = () => \{ return a; };", s!"{k.type} b{i} = f{i}();"], [s!"b{i}"]) },
  { name := "interface_echo", what := "インターフェース経由の呼び出しで複製した値", allow := fun k => k.family == .scalar || k.family == .string
    decls := fun k => [s!"interface Echo_{k.tag} \{ {k.type} pass({k.type} v); }", s!"struct Plain_{k.tag} \{ int n; }", s!"impl Plain_{k.tag} for Echo_{k.tag} \{ {k.type} pass({k.type} v) \{ return v; } }"]
    setup := fun k => [s!"{k.type} a = {k.source};", s!"Plain_{k.tag} plain = Plain_{k.tag} \{ n: 1 };", s!"Echo_{k.tag} e = plain;"]
    copy := fun k i => ([s!"{k.type} b{i} = e.pass(a);"], [s!"b{i}"]) } ]

/-- enumのペイロードと、ユニオンの変種を通した複製 -/
def wrapped : List Place := [
  { name := "payload", what := "enumのペイロードから取り出した値と、ペイロードの値"
    decls := fun k => [s!"enum Pack_{k.tag} \{ Nothing, Full({plainName k}) }",
      fn s!"{k.type} open_{k.tag}(Pack_{k.tag} p, {k.type} other)" ["match (p) {", s!"    Pack_{k.tag}::Full(x) => \{ return x; }", s!"    Pack_{k.tag}::Nothing => \{ return other; }", "}"]]
    setup := fun k => [s!"{k.type} a = {k.source};", filled k "w"]
    copy := fun k i => ([s!"Pack_{k.tag} e{i} = Pack_{k.tag}::Full(a);", s!"{k.type} b{i} = open_{k.tag}(e{i}, w);"], [s!"b{i}", s!"open_{k.tag}(e{i}, w)"]) },
  { name := "variant", what := "ユニオンの変種から取り出した値と、変種の値", allow := fun k => !["shape", "crate"].contains k.tag, decls := fun k => ["struct Mark { int m; }", s!"typedef Either_{k.tag} = Mark | {k.type};"]
    copy := fun k i => ([s!"Either_{k.tag} e{i} = a as Either_{k.tag};", s!"{k.type} b{i} = e{i} as {k.type};"], [s!"b{i}", s!"(e{i} as {k.type})"]) },
  { name := "option", what := "`Option` から取り出した値と、もう一度取り出した値"
    copy := fun k i => ([s!"Option<{k.type}> e{i} = Option::Some(a);", s!"{k.type} b{i} = e{i}.unwrap();"], [s!"b{i}", s!"e{i}.unwrap()"]) } ]

/-- 同じ関数の中で読み書きする場所 -/
def places : List Place := stores ++ calls ++ wrapped

/-- 仮引数の並び -/
def params (k : Kind) : String := s!"{k.type} v, {base k}* p"

/-- 関数の名前の、最後の番号 -/
def lastDigit (f : String) : String := (f.toList.getLast?.map (·.toString)).getD "0"

/-- ラムダの仮引数として、本体で書き換えられる型かどうか（本体がグローバル変数や関数を使う型と、仮引数の先頭に書けない型を除く） -/
def inLambda (k : Kind) : Bool := !["pointer", "void_pointer", "struct_pointer", "hook", "isize", "usize", "ufloat", "udouble"].contains k.tag

/-- 値 `w` を1つだけ持つ配列かスライスを `for-in` で読む関数（要素を書き換えた結果は、最後に `*q` へ戻す） -/
def loopOver (k : Kind) (f many : String) (body : List String) : String :=
  fn s!"string {f}({k.type} w, {base k}* q)" ([s!"{many} xs = [w];", s!"{base k}* p = &xs[0];", "string all = \"\";", s!"for ({k.type} v in xs) \{"]
    ++ (body.dropLast ++ ["all = all + r;"]).map ("    " ++ ·) ++ ["}", "*q = xs[0];", "return all;"])

/-- 呼び出された側で読み書きする場所 -/
def callees : List Callee := [
  { name := "param", what := "関数の仮引数の値", decls := fun k f body => [fn s!"string {f}({params k})" body], call := fun _ f args => s!"{f}({args})" },
  { name := "param_method", what := "メソッドの仮引数の値", decls := fun k f body => ["struct Host { int n; }", s!"impl Host \{\n{fn s!"string {f}({params k})" body}\n}"]
    setup := fun _ _ => ["Host host = Host { n: 1 };"], call := fun _ f args => s!"host.{f}({args})" },
  { name := "param_static", what := "静的メソッドの仮引数の値", decls := fun k f body => ["struct Host { int n; }", s!"impl Host \{\n{fn s!"static string {f}({params k})" body}\n}"]
    call := fun _ f args => s!"Host::{f}({args})" },
  { name := "param_pointer", what := "関数ポインタを通して呼び出した関数の、仮引数の値", decls := fun k f body => [fn s!"string {f}({params k})" body]
    setup := fun k fs => ((List.range fs.length).zip fs).map fun (i, f) => s!"const string*({plainName k}, {plainName k}*) f{i} = {f};"
    call := fun _ f args => s!"f{lastDigit f}({args})" },
  { name := "param_lambda", what := "ラムダの仮引数の値", allow := inLambda, value := true, decls := fun _ _ _ => []
    inline := fun k f body => [s!"auto f{lastDigit f} = ({plainName k} v, {plainName k}* p) => \{ {" ".intercalate body} };"], call := fun _ f args => s!"f{lastDigit f}({args})" },
  { name := "param_interface", what := "インターフェース経由で呼び出したメソッドの、仮引数の値", allow := fun k => k.family == .scalar || k.family == .string, value := true
    decls := fun k f body => ["struct Plain { int n; }", s!"interface Edit_{f} \{ {k.type} {f}({params k}); }", s!"impl Plain for Edit_{f} \{\n{fn s!"{k.type} {f}({params k})" body}\n}"]
    setup := fun _ fs => ["Plain plain = Plain { n: 1 };"] ++ ((List.range fs.length).zip fs).map fun (i, f) => s!"Edit_{f} e{i} = plain;"
    call := fun _ f args => s!"e{lastDigit f}.{f}({args})" },
  { name := "for_in_array", what := "固定長配列を読む `for-in` のループ変数の値", decls := fun k f body => [loopOver k f s!"{base k}[1]" body], call := fun _ f args => s!"{f}({args})" },
  { name := "for_in_slice", what := "スライスを読む `for-in` のループ変数の値", decls := fun k f body => [loopOver k f s!"{base k}[]" body], call := fun _ f args => s!"{f}({args})" } ]

end CmVerify.Items.Cm.Life03
