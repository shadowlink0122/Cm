import CmVerify.Items.Cm.Mem05.Script

/-!
# CM-MEM-05 の、今の `cm` で誤る形の検査

検査ごとに別のプログラムにして、他の検査を巻き込まないようにする。

- 関数ポインタと `cstring` のスライス（要素の値を使うと異常終了する）
  - `-O0` では、取り出した値の上位の32ビットが、取り出す関数のスタックに前から残っていた値になる
  - `-O3` では、`each_` の上位の32ビットが、レジスタに前から残っていた値になる（ほかは0になる）
  - 残っていた値で結果が変わらないように、取り出す直前に、スタックとレジスタを決まった値（`filler`）で埋める
- 構造体、インターフェース値、ペイロード付きenum、ユニオン、整数のリテラル型のスライスの `first()` と `last()`（コンパイルできない）
- 別名の要素の `first()` と `last()`（`long` の別名は誤った値になり、ポインタの別名は異常終了する）
- インターフェース値の固定長配列と配列リテラルから、スライスへの変換（先頭の要素だけが写される）
-/

namespace CmVerify.Items.Cm.Mem05

open CmVerify.Gen
open CmVerify.Spec

/-- スタックを `v` で埋める関数（8バイトより小さい一時変数ができると、その場所だけ別の値が残るので、`long` の値の写しだけで書く） -/
def scrub : String :=
  "long scrub(long v) {\n" ++ String.join ((List.range 40).map fun i => s!"    long a{i} = v;\n") ++
    "    return " ++ " | ".intercalate ((List.range 40).map fun i => s!"a{i}") ++ ";\n}"

/-- スタックとレジスタを埋める値（アドレスの上位の32ビットに入ると、指す先が必ず無くなる値にする） -/
def filler : Nat := 0x1111111111111111

/-- スタックを埋める文 -/
def scrubCall : String := s!"long z = scrub({filler});"

/-- 呼び出しをまたいで使う変数の数（呼び出し先が元に戻す約束のレジスタは、arm64で10個、x86-64で6個なので、それより多くする） -/
def heldCount : Nat := 16

/-- レジスタを埋める文（`rand` は負の値を返さないので値は変わらないが、最適化はそれを知らないので、変数を定数に置き換えない） -/
def hold : List String :=
  (List.range heldCount).flatMap fun i => [s!"long h{i} = {filler};", s!"if (rand() < 0) \{ h{i} = {i}; }"]

/-- レジスタを埋めた変数を、呼び出しの後で使う文（同じ値が偶数個なので、`^` の結果は0になる） -/
def heldUse : List String :=
  [s!"long h = {" ^ ".intercalate ((List.range heldCount).map fun i => s!"h{i}")};", "if (h != 0) { println(\"held\"); }"]

/-- 取り出した値を使う前後の文（`use` は、取り出して文字列にする関数の呼び出し） -/
def careful (use : String) : List String :=
  hold ++ [scrubCall, s!"string r = {use};"] ++ heldUse ++ ["println(r);", "if (z == 0) { println(\"zero\"); }"]

/-- `careful` の文が使う宣言 -/
def carefulDecls : List String := ["use libc { int rand(); }", scrub]

/-- 番号 `k` の関数の、引数 `5` での値 -/
def applied (k : Nat) : Int := match k % 3 with
  | 0 => 6
  | 1 => 10
  | _ => -5

/-- 関数ポインタの要素（番号 `0` から、`inc`、`dbl`、`neg`） -/
def fnptr : Kind :=
  { (default : Kind) with
    tag := "fnptr", ty := "int*(int)", globalTy := "Fn"
    uses := ["typedef Fn = int*(int);", "int inc(int x) { return x + 1; }", "int dbl(int x) { return x * 2; }", "int neg(int x) { return 0 - x; }",
      "string use_fnptr(int*(int) f) { int n = f(5); return \"{n}\"; }"]
    lit := fun k => ["inc", "dbl", "neg"].getD (k % 3) "", shown := fun k => toString (applied k) }

/-- `cstring` の要素 -/
def cstr : Kind :=
  { (default : Kind) with
    tag := "cstring", ty := "cstring", globalTy := "cstring"
    uses := ["string use_cstring(cstring c) { string s = c as string; return s; }"]
    lit := fun k => ["ca", "cb", "cc"].getD (k % 3) "", shown := fun k => ["alpha", "beta", "gamma"].getD (k % 3) "" }

/-- 要素を取り出して使う関数 -/
def pointerDecls (k : Kind) : List String := k.uses ++ carefulDecls ++ [
  s!"string at_{k.tag}({k.ty}[] xs, int i) \{ {k.ty} e = xs[i]; return use_{k.tag}(e); }",
  s!"string take_{k.tag}({k.ty}[] xs) \{ {k.ty} e = xs.pop(); return use_{k.tag}(e); }",
  s!"string each_{k.tag}({k.ty}[] xs) \{ string s = \"\"; for ({k.globalTy} e in xs) \{ s = s + use_{k.tag}(e) + \";\"; } return s; }",
  s!"struct Set_{k.tag} \{ int id; {k.ty}[] items; }"]

/-- 関数ポインタと `cstring` のスライスの検査（長さを出力してから、要素を1つ取り出して使う） -/
def pointerCases (k : Kind) : List ExecCase :=
  let vars := if k.tag == "cstring" then ["cstring ca = \"alpha\";", "cstring cb = \"beta\";", "cstring cc = \"gamma\";"] else []
  let one := fun (name : String) (setup : List String) (xs use : String) (init : List Nat) (acts : List Act) =>
    { name := s!"{name}_{k.tag}", decls := pointerDecls k, body := vars ++ setup ++ ["println(\"{" ++ xs ++ ".len()}\");"] ++ careful use
      expect := exacts (linesOf k init (.len :: acts)) : ExecCase }
  let pushes := [s!"{k.ty}[] xs = [];"] ++ [0, 1, 2].map fun i => s!"xs.push({k.lit i});"
  let at' := s!"at_{k.tag}"
  [ one "literal" [s!"{k.ty}[] xs = {k.arr [0, 1, 2]};"] "xs" s!"{at'}(xs, 1)" [0, 1, 2] [.read 1],
    one "push" pushes "xs" s!"{at'}(xs, 2)" [0, 1, 2] [.read 2],
    one "write" [s!"{k.ty}[] xs = {k.arr [0, 0]};", s!"xs[1] = {k.lit 2};"] "xs" s!"{at'}(xs, 1)" (put' [0, 0] 1 2) [.read 1],
    one "pop" pushes "xs" s!"take_{k.tag}(xs)" [0, 1, 2] [.pop],
    { one "each" pushes "xs" s!"each_{k.tag}(xs)" [0, 1, 2] [] with
      expect := exacts ["3", String.join ([0, 1, 2].map fun i => k.shown i ++ ";")] },
    { one "global" [] s!"g_{k.tag}" s!"{at'}(g_{k.tag}, 1)" [0, 1] [.read 1] with
      decls := pointerDecls k ++ [s!"{k.globalTy}[] g_{k.tag} = " ++ (if k.tag == "cstring" then "[\"alpha\", \"beta\"]" else k.arr [0, 1]) ++ ";"] },
    one "field" [s!"Set_{k.tag} t = Set_{k.tag}\{id: 1, items: {k.arr [0, 1]}};"] "t.items" s!"{at'}(t.items, 1)" [0, 1] [.read 1] ]
where
  put' (xs : List Nat) (i v : Nat) : List Nat := after xs [.write i v]

/-- `first()` か `last()` だけを使う検査 -/
def endCase (k : Kind) (act : Act) (name : String) (vs : List Nat := [0, 1, 2]) : ExecCase :=
  { localCase name k vs [act] with name := s!"{name}_{k.tag}" }

/-- ポインタの別名の `first()` と `last()`（取り出す直前にスタックとレジスタを埋めて、取り出す関数の中で、指す先の値を読む） -/
def pointerEnd (k : Kind) (act : Act) (name : String) : ExecCase :=
  { name := s!"{name}_{k.tag}"
    decls := k.base ++ carefulDecls ++ [s!"string end_{k.tag}({k.ty}[] xs) \{ {k.ty} e = xs.{name}(); return show_{k.tag}(e); }"]
    body := [s!"{k.ty}[] xs = {k.arr [0, 1, 2]};", "println(\"{xs.len()}\");"] ++ careful s!"end_{k.tag}(xs)"
    expect := exacts (linesOf k [0, 1, 2] [.len, act]) }

/-- インターフェース値の配列から変換したスライスの検査（長さの後に、2番目からの要素を、1つずつ出力する） -/
def ifaceCase (name : String) (decls setup : List String) (xs : String) : ExecCase :=
  let ns := [0, 1, 2, 3]
  let acts : List Act := [.len, .read 1, .read 2, .read 3]
  { name := s!"{name}_speak", decls := speak.base ++ decls
    body := setup ++ [s!"Speak[] ys = {xs};", "int n = ys.len();", "println(\"{n}\");", "for (int i = 1; i < n; i++) { println(show_speak(ys[i])); }"]
    expect := exacts (linesOf speak ns acts) }

/-- 今の `cm` で誤る形の検査（1件ずつ、別のまとまりにする） -/
def oddCases : List ExecCase :=
  pointerCases fnptr ++ pointerCases cstr ++
  [duo, speak, cmd, value, digit].flatMap (fun k => [endCase k .first "first", endCase k .last "last"]) ++
  [endCase alias .first "first", endCase alias .last "last" [4, 5, 6], pointerEnd recRef .first "first", pointerEnd recRef .last "last"] ++
  [ ifaceCase "from_return" [fixedDecl speak [0, 1, 2, 3]] [] "fixed_speak()",
    ifaceCase "from_array" [] [s!"Speak[4] arr = {speak.arr [0, 1, 2, 3]};"] "arr",
    ifaceCase "from_argument" ["Speak[] same(Speak[] xs) { return xs; }"] [] s!"same({speak.arr [0, 1, 2, 3]})",
    ifaceCase "from_global" [s!"Speak[] g_speak = {speak.arr [0, 1, 2, 3]};"] [] "g_speak" ]

/-- 1件ずつのまとまり -/
def oddBatches : List Batch := oddCases.map fun c => { name := "odd-" ++ c.name.map fun x => if x == '_' then '-' else x, cases := [c] }

end CmVerify.Items.Cm.Mem05
