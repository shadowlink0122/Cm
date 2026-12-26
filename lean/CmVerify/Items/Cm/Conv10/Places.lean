import CmVerify.Items.Cm.Conv10.Kinds

/-!
# CM-CONV-10 の、使う場所ごとの検査の形

値からユニオンへの変換が起こる場所ごとに、変換する文と、変換した後のユニオンの値を出力する文を作る。
場所の番号（`PL-01` から `PL-27`）は、`docs/design/v0.18.0/lean-backend-verification.md` の「使う場所の一覧」のものである。

- 検査の本体では、変換元の値を変数 `s` に、代入の前に入れておく値を変数 `b` に置く
- 変換した後のユニオンの値は、`cv_show_<名前>` の行で確かめる（有効な変種が1つだけで、その値が、入れた値と同じ）
- 代入の形は、先に別の変種の値を入れて1回出力してから、確かめる値を代入する（前の値の残りが見えないことと、`-O3` で先の代入が消えないこと）
- 前後に `long` の値を置く形（構造体のフィールド、前後の実引数）は、変換が隣の値を壊さないことも確かめる
- ラムダの本体からは、トップレベルの関数を呼ばない（ラムダは、ユニオンの値を返すだけにする）
-/

namespace CmVerify.Items.Cm.Conv10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/-- 変換元の書き方 -/
inductive Form where
  /-- 変換元の変数を、そのまま書く -/
  | val
  /-- 変換元の変数に、`as U` を書く -/
  | as
  /-- リテラルを、そのまま書く -/
  | lit
  /-- リテラルに、`as U` を書く -/
  | litAs
  deriving Repr, BEq, Inhabited

namespace Form

/-- 名前に使う語 -/
def word : Form → String
  | .val => "val"
  | .as => "as"
  | .lit => "lit"
  | .litAs => "litas"

/-- 変換元の変数を使う書き方かどうか -/
def usesVar : Form → Bool
  | .val | .as => true
  | .lit | .litAs => false

/-- `as` を書く書き方かどうか -/
def explicit : Form → Bool
  | .as | .litAs => true
  | .val | .lit => false

/-- 値を、その書き方で書けるかどうか -/
def fits (f : Form) (s : Sample) : Bool := if f.usesVar then s.var else s.lit.isSome

end Form

/-- 1つの検査の材料 -/
structure Use where
  /-- ユニオンの型 -/
  sub : Subject
  /-- 入れる値 -/
  s : Sample
  /-- 変換元の書き方 -/
  form : Form
  /-- 検査ごとに違う語（宣言の名前に使う） -/
  key : String
  deriving Inhabited

namespace Use

/-- 使う場所に書く、ユニオンの型の表記 -/
def U (u : Use) : String := u.sub.spell

/-- 宣言の名前の一部に使う、ユニオンの型の名前 -/
def N (u : Use) : String := u.sub.name

/-- 入れる値の型の表記 -/
def T (u : Use) : String := u.s.tyText

/-- 変換元の変数 `s` を作る文（リテラルの書き方では、何も置かない） -/
def setup (u : Use) : List String :=
  if u.form.usesVar then u.s.pre ++ [u.T ++ " s = " ++ u.s.expr ++ ";"] else []

/-- 場所に書く式（`name` は、変換元の値を持つ変数か仮引数の名前） -/
def srcOf (u : Use) (name : String) : String :=
  match u.form with
  | .val => name
  | .as => name ++ " as " ++ u.U
  | .lit => u.s.lit.getD missing
  | .litAs => u.s.lit.getD missing ++ " as " ++ u.U

/-- 検査の本体で、場所に書く式 -/
def src (u : Use) : String := u.srcOf "s"

/-- 変換元の値を受け取る仮引数（リテラルの書き方では、仮引数は無い） -/
def param (u : Use) : String := if u.form.usesVar then u.T ++ " v" else ""

/-- 前に別の仮引数があるときの、変換元の値を受け取る仮引数 -/
def paramAfter (u : Use) : String := if u.form.usesVar then ", " ++ u.T ++ " v" else ""

/-- 変換元の値を渡す実引数 -/
def arg (u : Use) : String := if u.form.usesVar then "s" else ""

/-- 前に別の実引数があるときの、変換元の値を渡す実引数 -/
def argAfter (u : Use) : String := if u.form.usesVar then ", s" else ""

/-- 期待する行 -/
def want (u : Use) : String := (wantOf u.sub u.s).getD missing

/-- 何を確かめる行か -/
def what (u : Use) : String := u.T ++ " の値を " ++ u.N ++ " へ入れた後の、有効な変種と値"

/-- 期待する行（1行） -/
def line (u : Use) : Line := .exact u.want u.what

/-- 代入の前に入れておく値（確かめる値と、変種の違う方） -/
def seed (u : Use) : Sample := u.sub.seedFor u.s

/-- 代入の前に入れておく値の変数 `b` を作る文 -/
def seedSetup (u : Use) : List String :=
  if u.seed.var then u.seed.pre ++ [u.seed.tyText ++ " b = " ++ u.seed.expr ++ ";"] else []

/-- 代入の前に入れておく値を、そのまま書いた式 -/
def seedRaw (u : Use) : String := if u.seed.var then "b" else u.seed.lit.getD missing

/-- 代入の前に入れておく値を、ユニオンの型の場所へ書く式（`as U` を書く。インラインのユニオンは、`as` を書かない） -/
def seedSrc (u : Use) : String := if u.sub.inline then u.seedRaw else u.seedRaw ++ " as " ++ u.U

/-- 配列リテラルの、確かめる値の隣に書く要素（確かめる値と同じ書き方にする） -/
def seedElem (u : Use) : String := if u.form.explicit then u.seedSrc else u.seedRaw

/-- 代入の前に入れておく値の行 -/
def seedWant (u : Use) : String := (wantOf u.sub u.seed).getD missing

/-- 代入の前に入れておく値の、期待する行 -/
def seedLine (u : Use) : Line := .exact u.seedWant ("先に入れた " ++ u.seed.tyText ++ " の値")

/-- 式 `e` のユニオンの値の行を出力する文 -/
def say (u : Use) (e : String) : String := u.sub.say e

/-- 式 `e` のユニオンの値の行の前後に、`long` の値を付けて出力する文 -/
def sayBetween (u : Use) (pre e post : String) : String :=
  "println(\"{" ++ pre ++ "}|\" + " ++ u.sub.showFn ++ "(" ++ e ++ ") + \"|{" ++ post ++ "}\");"

/-- 前後に `11` と `22` を付けた、期待する行 -/
def lineBetween (_ : Use) (text : String) (what : String) : Line := .exact ("11|" ++ text ++ "|22") what

end Use

/-- 検査の形（追加の宣言、本体の文、期待する行） -/
abbrev Shape := Use → List String × List String × List Line

/-- `PL-01` ローカル変数の初期化 -/
def initShape : Shape := fun u =>
  ([], u.setup ++ [u.U ++ " u = " ++ u.src ++ ";", u.say "u"], [u.line])

/-- `PL-01` ローカルの `const` の初期化 -/
def constInitShape : Shape := fun u =>
  ([], u.setup ++ ["const " ++ u.U ++ " u = " ++ u.src ++ ";", u.say "u"], [u.line])

/-- `PL-01` `move` での初期化 -/
def moveInitShape : Shape := fun u =>
  ([], u.setup ++ [u.U ++ " u = move s;", u.say "u"], [u.line])

/-- `PL-02` ローカル変数への代入 -/
def assignShape : Shape := fun u =>
  ([], u.seedSetup ++ u.setup ++
     [u.U ++ " u = " ++ u.seedSrc ++ ";", u.say "u", "u = " ++ u.src ++ ";", u.say "u"],
   [u.seedLine, u.line])

/-- `PL-04` 関数の実引数 -/
def argShape : Shape := fun u => ([], u.setup ++ [u.say u.src], [u.line])

/-- `PL-04` 関数の実引数（前後に別の実引数がある） -/
def argMidShape : Shape := fun u =>
  let fn := "cv_mid_" ++ u.N
  ([ "string " ++ fn ++ "(long lead, " ++ u.U ++ " v, long trail) { return \"{lead}|\" + " ++ u.sub.showFn ++
       "(v) + \"|{trail}\"; }" ],
   u.setup ++ ["println(" ++ fn ++ "(11, " ++ u.src ++ ", 22));"],
   [u.lineBetween u.want u.what])

/-- `PL-05` 関数の戻り値 -/
def retShape : Shape := fun u =>
  let fn := "cv_ret_" ++ u.key
  ([u.U ++ " " ++ fn ++ "(" ++ u.param ++ ") { return " ++ u.srcOf "v" ++ "; }"],
   u.setup ++ [u.U ++ " u = " ++ fn ++ "(" ++ u.arg ++ ");", u.say "u"], [u.line])

/-- `PL-06` メソッドの実引数 -/
def methodArgShape : Shape := fun u =>
  let st := "CvMa" ++ u.N
  ([ "struct " ++ st ++ " { long base; }",
     "impl " ++ st ++ " { string take(" ++ u.U ++ " v) { return \"{self.base}|\" + " ++ u.sub.showFn ++ "(v); } }" ],
   u.setup ++ [st ++ " o = " ++ st ++ "{base: 11};", "println(o.take(" ++ u.src ++ ") + \"|22\");"],
   [u.lineBetween u.want u.what])

/-- `PL-06` メソッドの戻り値 -/
def methodRetShape : Shape := fun u =>
  let st := "CvMr_" ++ u.key
  ([ "struct " ++ st ++ " { long base; }",
     "impl " ++ st ++ " { " ++ u.U ++ " give(" ++ u.param ++ ") { return " ++ u.srcOf "v" ++ "; } }" ],
   u.setup ++ [st ++ " o = " ++ st ++ "{base: 11};", u.U ++ " u = o.give(" ++ u.arg ++ ");", u.say "u"], [u.line])

/-- `PL-07` 静的メソッドの第1引数 -/
def staticArg1Shape : Shape := fun u =>
  let st := "CvSf" ++ u.N
  ([ "struct " ++ st ++ " { long base; }",
     "impl " ++ st ++ " { static string take(" ++ u.U ++ " v) { return " ++ u.sub.showFn ++ "(v); } }" ],
   u.setup ++ ["println(" ++ st ++ "::take(" ++ u.src ++ "));"], [u.line])

/-- `PL-07` 静的メソッドの第2引数 -/
def staticArg2Shape : Shape := fun u =>
  let st := "CvSs" ++ u.N
  ([ "struct " ++ st ++ " { long base; }",
     "impl " ++ st ++ " { static string take(long lead, " ++ u.U ++ " v) { return \"{lead}|\" + " ++ u.sub.showFn ++
       "(v); } }" ],
   u.setup ++ ["println(" ++ st ++ "::take(11, " ++ u.src ++ ") + \"|22\");"],
   [u.lineBetween u.want u.what])

/-- `PL-07` 静的メソッドの戻り値 -/
def staticRetShape : Shape := fun u =>
  let st := "CvSr_" ++ u.key
  ([ "struct " ++ st ++ " { long base; }",
     "impl " ++ st ++ " { static " ++ u.U ++ " give(" ++ u.param ++ ") { return " ++ u.srcOf "v" ++ "; } }" ],
   u.setup ++ [u.U ++ " u = " ++ st ++ "::give(" ++ u.arg ++ ");", u.say "u"], [u.line])

/-- `PL-07` コンストラクタの実引数 -/
def ctorShape : Shape := fun u =>
  let st := "CvCt" ++ u.N
  ([ "struct " ++ st ++ " { long pre; " ++ u.U ++ " held; long post; }",
     "impl " ++ st ++ " { self(" ++ u.U ++ " v) { self.pre = 11; self.held = v; self.post = 22; } }" ],
   u.setup ++ [st ++ " made(" ++ u.src ++ ");", u.sayBetween "made.pre" "made.held" "made.post"],
   [u.lineBetween u.want u.what])

/-- `PL-08` インターフェース経由の呼び出しの実引数 -/
def ifaceArgShape : Shape := fun u =>
  let st := "CvIa" ++ u.N
  let it := "CvTaker" ++ u.N
  ([ "struct " ++ st ++ " { long base; }",
     "interface " ++ it ++ " { string take(" ++ u.U ++ " v); }",
     "impl " ++ st ++ " for " ++ it ++ " { string take(" ++ u.U ++ " v) { return " ++ u.sub.showFn ++ "(v); } }" ],
   u.setup ++ [st ++ " o = " ++ st ++ "{base: 11};", it ++ " k = o;", "println(k.take(" ++ u.src ++ "));"],
   [u.line])

/-- `PL-08` インターフェース経由の呼び出しの戻り値 -/
def ifaceRetShape : Shape := fun u =>
  let st := "CvIr_" ++ u.key
  let it := "CvGiver_" ++ u.key
  let sig := u.U ++ " give(" ++ u.param ++ ")"
  ([ "struct " ++ st ++ " { long base; }",
     "interface " ++ it ++ " { " ++ sig ++ "; }",
     "impl " ++ st ++ " for " ++ it ++ " { " ++ sig ++ " { return " ++ u.srcOf "v" ++ "; } }" ],
   u.setup ++ [st ++ " o = " ++ st ++ "{base: 11};", it ++ " k = o;", u.U ++ " u = k.give(" ++ u.arg ++ ");", u.say "u"],
   [u.line])

/-- ユニオンを受け取る関数と、その関数ポインタ型 -/
def takeFnDecls (u : Use) : List String :=
  [ "string cv_take_" ++ u.N ++ "(" ++ u.U ++ " v) { return " ++ u.sub.showFn ++ "(v); }",
    "typedef CvTakeFn" ++ u.N ++ " = string*(" ++ u.U ++ ");" ]

/-- `PL-09` 関数ポインタ経由の呼び出しの実引数（関数の名前で初期化したローカル変数） -/
def fnptrLocalArgShape : Shape := fun u =>
  (takeFnDecls u,
   u.setup ++ ["CvTakeFn" ++ u.N ++ " fp = cv_take_" ++ u.N ++ ";", "println(fp(" ++ u.src ++ "));"], [u.line])

/-- `PL-09` 関数ポインタの仮引数を経由した呼び出しの実引数 -/
def fnptrParamArgShape : Shape := fun u =>
  let fn := "cv_via_" ++ u.key
  (takeFnDecls u ++
     ["string " ++ fn ++ "(CvTakeFn" ++ u.N ++ " fp" ++ u.paramAfter ++ ") { return fp(" ++ u.srcOf "v" ++ "); }"],
   u.setup ++ ["println(" ++ fn ++ "(cv_take_" ++ u.N ++ u.argAfter ++ "));"], [u.line])

/-- `PL-09` 関数ポインタ経由の呼び出しの戻り値（関数ポインタの仮引数を経由して呼ぶ） -/
def fnptrRetShape : Shape := fun u =>
  let fn := "cv_fpret_" ++ u.key
  let ft := "CvRetFn_" ++ u.key
  let via := "cv_fpvia_" ++ u.key
  ([ u.U ++ " " ++ fn ++ "(" ++ u.T ++ " v) { return " ++ u.srcOf "v" ++ "; }",
     "typedef " ++ ft ++ " = " ++ u.U ++ "*(" ++ u.T ++ ");",
     u.U ++ " " ++ via ++ "(" ++ ft ++ " fp, " ++ u.T ++ " v) { " ++ u.U ++ " got = fp(v); return got; }" ],
   u.setup ++ [u.U ++ " u = " ++ via ++ "(" ++ fn ++ ", s);", u.say "u"], [u.line])

/-- `PL-10` ラムダの実引数（ラムダは、受け取ったユニオンの値をそのまま返す） -/
def lambdaArgShape : Shape := fun u =>
  ([], u.setup ++ ["auto fn = (" ++ u.U ++ " v) => v;", u.U ++ " u = fn(" ++ u.src ++ ");", u.say "u"], [u.line])

/-- `PL-10` ラムダの本体の中の、ローカル変数の初期化 -/
def lambdaBodyShape : Shape := fun u =>
  ([], u.setup ++
     [ "auto fn = (" ++ u.T ++ " v) => { " ++ u.U ++ " k = " ++ u.srcOf "v" ++ "; return k; };",
       u.U ++ " u = fn(s);", u.say "u" ], [u.line])

/-- `PL-10` ラムダの戻り値（式形式のラムダの本体に `as` を書く。戻り値の型は、式から決まる） -/
def lambdaRetShape : Shape := fun u =>
  ([], u.setup ++ ["auto fn = (" ++ u.T ++ " v) => v as " ++ u.U ++ ";", u.U ++ " u = fn(s);", u.say "u"], [u.line])

/-- `PL-11` ジェネリック関数の、型パラメータを含まない仮引数 -/
def genericArgShape : Shape := fun u =>
  let fn := "cv_gen_" ++ u.N
  ([ "<G> string " ++ fn ++ "(G lead, " ++ u.U ++ " v) { return " ++ u.sub.showFn ++ "(v); }" ],
   u.setup ++ ["println(" ++ fn ++ "(1, " ++ u.src ++ "));"], [u.line])

/-- `PL-11` ジェネリック関数の戻り値 -/
def genericRetShape : Shape := fun u =>
  let fn := "cv_genret_" ++ u.key
  ([ "<G> " ++ u.U ++ " " ++ fn ++ "(G lead" ++ u.paramAfter ++ ") { return " ++ u.srcOf "v" ++ "; }" ],
   u.setup ++ [u.U ++ " u = " ++ fn ++ "(1" ++ u.argAfter ++ ");", u.say "u"], [u.line])

/-- `PL-11` 型引数を明示した呼び出しの、型パラメータの仮引数 -/
def genericExplicitShape : Shape := fun u =>
  ([ "<G> G cv_ident(G v) { return v; }" ],
   u.setup ++ [u.U ++ " u = cv_ident<" ++ u.U ++ ">(" ++ u.src ++ ");", u.say "u"], [u.line])

/-- `PL-11` ジェネリック構造体のメソッドの実引数 -/
def genericMethodShape : Shape := fun u =>
  let st := "CvRack" ++ u.N
  ([ "struct " ++ st ++ "<G> { G first; }",
     "impl<G> " ++ st ++ "<G> { string put(" ++ u.U ++ " v) { return " ++ u.sub.showFn ++ "(v); } }" ],
   u.setup ++ [st ++ "<int> rack = " ++ st ++ "<int>{first: 1};", "println(rack.put(" ++ u.src ++ "));"], [u.line])

/-- `PL-11` ジェネリック構造体の、型引数にユニオンを渡したフィールド -/
def genericFieldShape : Shape := fun u =>
  ([ "struct CvCrate<G> { long pre; G held; long post; }" ],
   u.setup ++
     [ "CvCrate<" ++ u.U ++ "> c = CvCrate<" ++ u.U ++ ">{pre: 11, held: " ++ u.src ++ ", post: 22};",
       u.sayBetween "c.pre" "c.held" "c.post" ],
   [u.lineBetween u.want u.what])

/-- ユニオンのフィールドの前後に、`long` のフィールドを置いた構造体 -/
def holdDecl (u : Use) : String := "struct CvHold" ++ u.N ++ " { long pre; " ++ u.U ++ " held; long post; }"

/-- 構造体 `CvHold<名前>` の変数 `h` を、フィールドに式 `e` を書いた構造体リテラルで作る文 -/
def holdInit (u : Use) (e : String) : String :=
  "CvHold" ++ u.N ++ " h = CvHold" ++ u.N ++ "{pre: 11, held: " ++ e ++ ", post: 22};"

/-- `PL-12` 構造体リテラルのフィールド -/
def fieldInitShape : Shape := fun u =>
  ([holdDecl u], u.setup ++ [holdInit u u.src, u.sayBetween "h.pre" "h.held" "h.post"],
   [u.lineBetween u.want u.what])

/-- `PL-12` 型の名前を書かない構造体リテラルのフィールド -/
def fieldBareShape : Shape := fun u =>
  ([holdDecl u],
   u.setup ++ ["CvHold" ++ u.N ++ " h = {pre: 11, held: " ++ u.src ++ ", post: 22};", u.sayBetween "h.pre" "h.held" "h.post"],
   [u.lineBetween u.want u.what])

/-- `PL-13` フィールドへの代入 -/
def fieldAssignShape : Shape := fun u =>
  ([holdDecl u],
   u.seedSetup ++ u.setup ++
     [ holdInit u u.seedSrc, u.sayBetween "h.pre" "h.held" "h.post",
       "h.held = " ++ u.src ++ ";", u.sayBetween "h.pre" "h.held" "h.post" ],
   [u.lineBetween u.seedWant "先に入れた値", u.lineBetween u.want u.what])

/-- `PL-14` 配列リテラルの要素 -/
def arrayLitShape : Shape := fun u =>
  ([], u.seedSetup ++ u.setup ++
     [ u.U ++ "[2] arr = [" ++ u.src ++ ", " ++ u.seedElem ++ "];", u.say "arr[0]", u.say "arr[1]" ],
   [u.line, u.seedLine])

/-- `PL-14` スライスを作る配列リテラルの要素 -/
def sliceLitShape : Shape := fun u =>
  ([], u.seedSetup ++ u.setup ++
     [ u.U ++ "[] sl = [" ++ u.seedElem ++ ", " ++ u.src ++ "];", "println(\"{sl.len()}\");", u.say "sl[0]", u.say "sl[1]" ],
   [.exact "2" "スライスの長さ", u.seedLine, u.line])

/-- `PL-15` 配列の要素への代入 -/
def elemAssignShape : Shape := fun u =>
  ([], u.seedSetup ++ u.setup ++
     [ u.U ++ "[2] arr = [" ++ u.seedSrc ++ ", " ++ u.seedSrc ++ "];", u.say "arr[0]",
       "arr[0] = " ++ u.src ++ ";", u.say "arr[0]", u.say "arr[1]" ],
   [u.seedLine, u.line, u.seedLine])

/-- `PL-15` スライスの要素への代入 -/
def sliceElemAssignShape : Shape := fun u =>
  ([], u.seedSetup ++ u.setup ++
     [ u.U ++ "[] sl = [" ++ u.seedSrc ++ ", " ++ u.seedSrc ++ "];", u.say "sl[1]",
       "sl[1] = " ++ u.src ++ ";", u.say "sl[0]", u.say "sl[1]" ],
   [u.seedLine, u.seedLine, u.line])

/-- `PL-16` スライスの `push` の実引数 -/
def pushShape : Shape := fun u =>
  ([], u.seedSetup ++ u.setup ++
     [ u.U ++ "[] sl = [];", "sl.push(" ++ u.seedSrc ++ ");", "sl.push(" ++ u.src ++ ");",
       "println(\"{sl.len()}\");", u.say "sl[0]", u.say "sl[1]" ],
   [.exact "2" "スライスの長さ", u.seedLine, u.line])

/-- `PL-17` enumのペイロード -/
def enumShape : Shape := fun u =>
  let en := "CvWrap" ++ u.N
  ([ "enum " ++ en ++ " { Full(" ++ u.U ++ "), Blank }" ],
   u.setup ++
     [ en ++ " w = " ++ en ++ "::Full(" ++ u.src ++ ");",
       "match (w) {",
       "    " ++ en ++ "::Full(x) => { " ++ u.say "x" ++ " }",
       "    " ++ en ++ "::Blank => { println(\"blank\"); }",
       "}" ],
   [u.line])

/-- `PL-17` `Option` の `Some` のペイロード -/
def optionShape : Shape := fun u =>
  ([], u.setup ++
     [ "Option<" ++ u.U ++ "> o = Option::Some(" ++ u.src ++ ");",
       "match (o) {",
       "    Option::Some(x) => { " ++ u.say "x" ++ " }",
       "    Option::None => { println(\"none\"); }",
       "}" ],
   [u.line])

/-- `PL-19` ポインタ経由の代入 -/
def ptrAssignShape : Shape := fun u =>
  ([], u.seedSetup ++ u.setup ++
     [ u.U ++ " u = " ++ u.seedSrc ++ ";", u.U ++ "* p = &u;", u.say "u", "*p = " ++ u.src ++ ";", u.say "u" ],
   [u.seedLine, u.line])

/-- `PL-19` ポインタ経由の、フィールドへの代入 -/
def ptrFieldAssignShape : Shape := fun u =>
  ([holdDecl u],
   u.seedSetup ++ u.setup ++
     [ holdInit u u.seedSrc, "CvHold" ++ u.N ++ "* p = &h;", u.sayBetween "h.pre" "h.held" "h.post",
       "p->held = " ++ u.src ++ ";", u.sayBetween "h.pre" "h.held" "h.post" ],
   [u.lineBetween u.seedWant "先に入れた値", u.lineBetween u.want u.what])

/-- `PL-20` `self` のフィールドへの代入 -/
def selfFieldShape : Shape := fun u =>
  let st := "CvSelf_" ++ u.key
  ([ "struct " ++ st ++ " { long pre; " ++ u.U ++ " held; long post; }",
     "impl " ++ st ++ " { void set(" ++ u.param ++ ") { self.held = " ++ u.srcOf "v" ++ "; } }" ],
   u.seedSetup ++ u.setup ++
     [ st ++ " h = " ++ st ++ "{pre: 11, held: " ++ u.seedSrc ++ ", post: 22};", u.sayBetween "h.pre" "h.held" "h.post",
       "h.set(" ++ u.arg ++ ");", u.sayBetween "h.pre" "h.held" "h.post" ],
   [u.lineBetween u.seedWant "先に入れた値", u.lineBetween u.want u.what])

/-- `PL-20` `self` の配列のフィールドの要素への代入 -/
def selfElemShape : Shape := fun u =>
  let st := "CvSelfArr_" ++ u.key
  ([ "struct " ++ st ++ " { long pre; " ++ u.U ++ "[2] cells; long post; }",
     "impl " ++ st ++ " { void put(int at" ++ u.paramAfter ++ ") { self.cells[at] = " ++ u.srcOf "v" ++ "; } }" ],
   u.seedSetup ++ u.setup ++
     [ st ++ " h = " ++ st ++ "{pre: 11, cells: [" ++ u.seedSrc ++ ", " ++ u.seedSrc ++ "], post: 22};",
       u.sayBetween "h.pre" "h.cells[1]" "h.post",
       "h.put(1" ++ u.argAfter ++ ");",
       u.sayBetween "h.pre" "h.cells[0]" "h.post", u.sayBetween "h.pre" "h.cells[1]" "h.post" ],
   [ u.lineBetween u.seedWant "先に入れた値", u.lineBetween u.seedWant "代入しなかった要素",
     u.lineBetween u.want u.what ])

/-- `PL-21` グローバル変数の初期化（変数の書き方は、値を返す関数の呼び出しを初期化子に書く） -/
def globalInitShape : Shape := fun u =>
  let g := "cv_g_" ++ u.key
  let mk := "cv_mk_" ++ u.key
  let (decls, init) : List String × String :=
    match u.form with
    | .val => ([u.s.maker mk], mk ++ "()")
    | .as => ([u.s.maker mk], mk ++ "() as " ++ u.U)
    | .lit => ([], u.s.lit.getD missing)
    | .litAs => ([], u.s.lit.getD missing ++ " as " ++ u.U)
  (decls ++ [u.U ++ " " ++ g ++ " = " ++ init ++ ";"], [u.say g], [u.line])

/-- 代入の前に入れておく値で初期化した、グローバル変数か `static` 変数の初期化子（定数だけの初期化子にしない） -/
def seedInit (u : Use) (mk : String) : List String × String :=
  if u.seed.var then ([u.seed.maker mk], mk ++ "() as " ++ u.U) else ([], u.seedSrc)

/-- `PL-21` グローバル変数への代入 -/
def globalAssignShape : Shape := fun u =>
  let g := "cv_ga_" ++ u.key
  let (decls, init) := seedInit u ("cv_gs_" ++ u.key)
  (decls ++ [u.U ++ " " ++ g ++ " = " ++ init ++ ";"],
   u.setup ++ [u.say g, g ++ " = " ++ u.src ++ ";", u.say g], [u.seedLine, u.line])

/-- `PL-22` `static` 変数の初期化（変数の書き方は、値を返す関数の呼び出しを初期化子に書く） -/
def staticInitShape : Shape := fun u =>
  let fn := "cv_sti_" ++ u.key
  let mk := "cv_smk_" ++ u.key
  let (decls, init) : List String × String :=
    match u.form with
    | .val => ([u.s.maker mk], mk ++ "()")
    | .as => ([u.s.maker mk], mk ++ "() as " ++ u.U)
    | .lit => ([], u.s.lit.getD missing)
    | .litAs => ([], u.s.lit.getD missing ++ " as " ++ u.U)
  (decls ++ ["string " ++ fn ++ "() { static " ++ u.U ++ " keep = " ++ init ++ "; return " ++ u.sub.showFn ++ "(keep); }"],
   ["println(" ++ fn ++ "());", "println(" ++ fn ++ "());"],
   [u.line, .exact u.want "2回目の呼び出しでも、同じ値"])

/-- `PL-22` `static` 変数への代入 -/
def staticAssignShape : Shape := fun u =>
  let fn := "cv_sta_" ++ u.key
  let (decls, init) := seedInit u ("cv_ss_" ++ u.key)
  (decls ++
     [ "string " ++ fn ++ "(" ++ u.param ++ ") { static " ++ u.U ++ " keep = " ++ init ++ "; string r = " ++
         u.sub.showFn ++ "(keep); keep = " ++ u.srcOf "v" ++ "; return r; }" ],
   u.setup ++ ["println(" ++ fn ++ "(" ++ u.arg ++ "));", "println(" ++ fn ++ "(" ++ u.arg ++ "));"],
   [u.seedLine, u.line])

/-- `PL-23` 式形式の `match` のアームの値（どのアームも、同じ型の値） -/
def matchSameShape : Shape := fun u =>
  ([], u.setup ++
     [ "int sel = 1;", u.U ++ " u = match (sel) { 1 => " ++ u.src ++ ", _ => " ++ u.src ++ " };", u.say "u" ],
   [u.line])

/-- `PL-23` 式形式の `match` のアームの値（アームごとに `as` を書く。変種の違う値を、アームごとに入れる） -/
def matchEachShape : Shape := fun u =>
  let arms := "{ 1 => " ++ u.src ++ ", _ => " ++ u.seedSrc ++ " };"
  ([], u.seedSetup ++ u.setup ++
     [ "int sel = 1;", u.U ++ " u = match (sel) " ++ arms, u.say "u",
       "int other = 2;", u.U ++ " w = match (other) " ++ arms, u.say "w" ],
   [u.line, u.seedLine])

/-- `PL-24` 三項演算子の分岐の値（どの分岐も、同じ型の値） -/
def ternarySameShape : Shape := fun u =>
  ([], u.setup ++
     [ "bool pick = true;", u.U ++ " u = pick ? (" ++ u.src ++ ") : (" ++ u.src ++ ");", u.say "u" ],
   [u.line])

/-- `PL-24` 三項演算子の分岐の値（分岐ごとに `as` を書く。変種の違う値を、分岐ごとに入れる） -/
def ternaryEachShape : Shape := fun u =>
  let arms := " ? (" ++ u.src ++ ") : (" ++ u.seedSrc ++ ");"
  ([], u.seedSetup ++ u.setup ++
     [ "bool pick = true;", u.U ++ " u = pick" ++ arms, u.say "u",
       "bool other = false;", u.U ++ " w = other" ++ arms, u.say "w" ],
   [u.line, u.seedLine])

/-- `PL-25` ラムダのキャプチャ（キャプチャした値を、ラムダの本体のローカル変数の初期化で変換する） -/
def captureShape : Shape := fun u =>
  ([], u.setup ++
     [ "auto fn = (int pad) => { " ++ u.U ++ " k = " ++ u.src ++ "; return k; };", u.U ++ " u = fn(0);", u.say "u" ],
   [u.line])

/-- `PL-26` `for-in` のループ変数（変種の型の配列を、ユニオンの型のループ変数で回す） -/
def forInShape : Shape := fun u =>
  ([], u.setup ++ [u.T ++ "[2] xs = [s, s];", "for (" ++ u.U ++ " x in xs) {", "    " ++ u.say "x", "}"],
   [u.line, .exact u.want "2周目のループ変数"])

/-- `PL-27` デフォルト引数（初期値がリテラル） -/
def defaultLitShape : Shape := fun u =>
  let fn := "cv_dflt_" ++ u.key
  ([ "string " ++ fn ++ "(long lead, " ++ u.U ++ " v = " ++ u.srcOf missing ++ ") { return \"{lead}|\" + " ++
       u.sub.showFn ++ "(v); }" ],
   ["println(" ++ fn ++ "(11) + \"|22\");"], [u.lineBetween u.want u.what])

/-- `PL-27` デフォルト引数（初期値がグローバル変数） -/
def defaultGlobalShape : Shape := fun u =>
  let fn := "cv_dfg_" ++ u.key
  let g := "cv_dsrc_" ++ u.key
  ([ u.T ++ " " ++ g ++ " = " ++ u.s.expr ++ ";",
     "string " ++ fn ++ "(long lead, " ++ u.U ++ " v = " ++ u.srcOf g ++ ") { return \"{lead}|\" + " ++
       u.sub.showFn ++ "(v); }" ],
   ["println(" ++ fn ++ "(11) + \"|22\");"], [u.lineBetween u.want u.what])

/-- 検査する場所 -/
structure Place where
  /-- 組み合わせの名前の頭 -/
  name : String
  /-- 場所の番号 -/
  pl : String
  /-- まとまりの名前 -/
  group : String
  /-- 確かめる、ユニオンの型と値の組 -/
  pairs : List (Subject × Sample)
  /-- 確かめる書き方 -/
  forms : List Form
  /-- 検査の形 -/
  shape : Shape
  /-- 検査ごとに、別のプログラムにする（今の `cm` で、コンパイルできないか、異常終了しうる形） -/
  apart : Bool := false

namespace Place

/-- 組み合わせの名前 -/
def caseName (p : Place) (sub : Subject) (s : Sample) (f : Form) : String :=
  p.name ++ "_" ++ f.word ++ "_" ++ sub.name.toLower ++ "_" ++ s.word

/-- 場所の検査の全て -/
def cases (p : Place) : List ExecCase :=
  p.pairs.flatMap fun (sub, s) =>
    (p.forms.filter (·.fits s)).map fun f =>
      let name := p.caseName sub s f
      let u : Use := { sub, s, form := f, key := name }
      let (decls, body, expect) := p.shape u
      { name, decls := dedup (sub.decls ++ tyDecls s.val.ty ++ tyDecls u.seed.val.ty ++ decls), body, expect }

end Place

/-- 値の型が、関数ポインタ型とラムダの仮引数に書ける組（後置の `[]` と `*` が無く、式より前に置く文も無い） -/
def plain (pairs : List (Subject × Sample)) : List (Subject × Sample) :=
  pairs.filter fun (_, s) =>
    s.var && s.pre.isEmpty &&
      match s.val.ty with
      | .slice _ | .array _ _ | .pointer _ | .null => false
      | _ => true

/-- 値の型が、スカラか `string` の組（構造体を、関数ポインタの値を経由した呼び出しへ値で渡さない） -/
def scalar (pairs : List (Subject × Sample)) : List (Subject × Sample) :=
  (plain pairs).filter fun (_, s) =>
    match s.val.ty with
    | .record _ | .face _ | .choice _ => false
    | _ => true

/-- 式より前に置く文が無く、変数に入れられる組（値を返す関数とグローバル変数に書ける） -/
def movable (pairs : List (Subject × Sample)) : List (Subject × Sample) :=
  pairs.filter fun (_, s) => s.var && s.pre.isEmpty

/-- 変数とリテラルを、そのまま書く書き方 -/
def bare : List Form := [.val, .lit]

/-- `as` を書く書き方 -/
def cast : List Form := [.as, .litAs]

/-- 全ての書き方 -/
def anyForm : List Form := [.val, .as, .lit, .litAs]

/-- 型が変種と一致する値の、場所の表 -/
def exactPlaces : List Place := [
  { name := "init", pl := "PL-01", group := "init", pairs := exactAll, forms := anyForm, shape := initShape },
  { name := "const_init", pl := "PL-01", group := "init", pairs := exactFew, forms := bare, shape := constInitShape },
  { name := "move_init", pl := "PL-01", group := "init", pairs := exactFew, forms := [.val], shape := moveInitShape },
  { name := "assign", pl := "PL-02", group := "assign", pairs := exactTypes, forms := bare, shape := assignShape },
  { name := "assign", pl := "PL-02", group := "assign", pairs := exactCast, forms := cast, shape := assignShape },
  { name := "arg", pl := "PL-04", group := "arg", pairs := exactTypes, forms := bare, shape := argShape },
  { name := "arg", pl := "PL-04", group := "arg", pairs := exactCast, forms := cast, shape := argShape },
  { name := "arg_mid", pl := "PL-04", group := "arg", pairs := exactFew, forms := bare, shape := argMidShape },
  { name := "ret", pl := "PL-05", group := "ret", pairs := exactTypes, forms := bare, shape := retShape },
  { name := "ret", pl := "PL-05", group := "ret", pairs := exactCast, forms := cast, shape := retShape },
  { name := "method_arg", pl := "PL-06", group := "method", pairs := exactFew, forms := bare, shape := methodArgShape },
  { name := "method_arg", pl := "PL-06", group := "method", pairs := exactCast, forms := cast, shape := methodArgShape },
  { name := "method_ret", pl := "PL-06", group := "method", pairs := exactFew, forms := bare, shape := methodRetShape },
  { name := "static_arg1", pl := "PL-07", group := "static-first", pairs := exactAlone, forms := bare,
    shape := staticArg1Shape, apart := true },
  { name := "static_arg1", pl := "PL-07", group := "method", pairs := exactCast, forms := cast, shape := staticArg1Shape },
  { name := "static_arg2", pl := "PL-07", group := "method", pairs := exactFew, forms := bare, shape := staticArg2Shape },
  { name := "static_ret", pl := "PL-07", group := "method", pairs := exactFew, forms := bare, shape := staticRetShape },
  { name := "ctor_arg", pl := "PL-07", group := "ctor", pairs := exactAlone, forms := bare, shape := ctorShape, apart := true },
  { name := "ctor_arg", pl := "PL-07", group := "method", pairs := exactCast, forms := cast, shape := ctorShape },
  { name := "iface_arg", pl := "PL-08", group := "iface-arg", pairs := exactAlone, forms := [.val, .lit, .as],
    shape := ifaceArgShape, apart := true },
  { name := "iface_ret", pl := "PL-08", group := "iface-ret", pairs := exactFew, forms := bare, shape := ifaceRetShape },
  { name := "fnptr_local_arg", pl := "PL-09", group := "fnptr", pairs := exactFew, forms := bare,
    shape := fnptrLocalArgShape },
  { name := "fnptr_param_arg", pl := "PL-09", group := "fnptr-param", pairs := exactAlone, forms := [.val, .as],
    shape := fnptrParamArgShape, apart := true },
  { name := "fnptr_ret", pl := "PL-09", group := "fnptr", pairs := scalar exactFew, forms := [.val, .as],
    shape := fnptrRetShape },
  { name := "lambda_arg", pl := "PL-10", group := "lambda", pairs := exactFew, forms := bare, shape := lambdaArgShape },
  { name := "lambda_arg", pl := "PL-10", group := "lambda", pairs := exactCast, forms := cast, shape := lambdaArgShape },
  { name := "lambda_body", pl := "PL-10", group := "lambda", pairs := plain exactFew, forms := [.val, .as],
    shape := lambdaBodyShape },
  { name := "lambda_ret", pl := "PL-10", group := "lambda", pairs := plain exactFew, forms := [.as],
    shape := lambdaRetShape },
  { name := "generic_arg", pl := "PL-11", group := "generic", pairs := exactFew, forms := bare, shape := genericArgShape },
  { name := "generic_arg", pl := "PL-11", group := "generic", pairs := exactCast, forms := cast, shape := genericArgShape },
  { name := "generic_ret", pl := "PL-11", group := "generic", pairs := exactFew, forms := bare, shape := genericRetShape },
  { name := "generic_explicit", pl := "PL-11", group := "generic", pairs := exactFew, forms := bare,
    shape := genericExplicitShape },
  { name := "generic_method", pl := "PL-11", group := "generic-method", pairs := exactAlone, forms := bare,
    shape := genericMethodShape, apart := true },
  { name := "generic_method", pl := "PL-11", group := "generic", pairs := exactCast, forms := cast,
    shape := genericMethodShape },
  { name := "generic_field", pl := "PL-11", group := "generic", pairs := exactFew, forms := bare,
    shape := genericFieldShape },
  { name := "field_init", pl := "PL-12", group := "field", pairs := exactTypes, forms := bare, shape := fieldInitShape },
  { name := "field_init", pl := "PL-12", group := "field", pairs := exactCast, forms := cast, shape := fieldInitShape },
  { name := "field_bare", pl := "PL-12", group := "field", pairs := exactFew, forms := bare, shape := fieldBareShape },
  { name := "field_assign", pl := "PL-13", group := "field", pairs := exactFew, forms := bare, shape := fieldAssignShape },
  { name := "field_assign", pl := "PL-13", group := "field", pairs := exactCast, forms := cast, shape := fieldAssignShape },
  { name := "array_lit", pl := "PL-14", group := "array", pairs := exactFew, forms := bare, shape := arrayLitShape },
  { name := "array_lit", pl := "PL-14", group := "array", pairs := exactCast, forms := cast, shape := arrayLitShape },
  { name := "slice_lit", pl := "PL-14", group := "array", pairs := exactFew, forms := bare, shape := sliceLitShape },
  { name := "elem_assign", pl := "PL-15", group := "array", pairs := exactFew, forms := bare, shape := elemAssignShape },
  { name := "elem_assign", pl := "PL-15", group := "array", pairs := exactCast, forms := cast, shape := elemAssignShape },
  { name := "slice_elem_assign", pl := "PL-15", group := "array", pairs := exactFew, forms := bare,
    shape := sliceElemAssignShape },
  { name := "push", pl := "PL-16", group := "array", pairs := exactFew, forms := bare, shape := pushShape },
  { name := "push", pl := "PL-16", group := "array", pairs := exactCast, forms := cast, shape := pushShape },
  { name := "enum_payload", pl := "PL-17", group := "enum-payload", pairs := exactAlone, forms := bare,
    shape := enumShape, apart := true },
  { name := "enum_payload", pl := "PL-17", group := "enum", pairs := exactCast, forms := cast, shape := enumShape },
  { name := "option_some", pl := "PL-17", group := "option-some", pairs := exactAlone, forms := bare,
    shape := optionShape, apart := true },
  { name := "option_some", pl := "PL-17", group := "enum", pairs := exactCast, forms := cast, shape := optionShape },
  { name := "ptr_assign", pl := "PL-19", group := "store", pairs := exactFew, forms := bare, shape := ptrAssignShape },
  { name := "ptr_assign", pl := "PL-19", group := "store", pairs := exactCast, forms := cast, shape := ptrAssignShape },
  { name := "ptr_field_assign", pl := "PL-19", group := "store", pairs := exactFew, forms := bare,
    shape := ptrFieldAssignShape },
  { name := "self_field_assign", pl := "PL-20", group := "store", pairs := exactFew, forms := bare,
    shape := selfFieldShape },
  { name := "self_field_assign", pl := "PL-20", group := "store", pairs := exactCast, forms := cast,
    shape := selfFieldShape },
  { name := "self_elem_assign", pl := "PL-20", group := "store", pairs := exactFew, forms := bare, shape := selfElemShape },
  { name := "global_init", pl := "PL-21", group := "global", pairs := movable exactFew, forms := [.val, .as],
    shape := globalInitShape },
  { name := "global_init", pl := "PL-21", group := "global", pairs := exactFew, forms := [.litAs],
    shape := globalInitShape },
  { name := "global_init", pl := "PL-21", group := "global-const", pairs := exactFew ++ globalDouble, forms := [.lit],
    shape := globalInitShape, apart := true },
  { name := "global_assign", pl := "PL-21", group := "global", pairs := exactFew, forms := bare,
    shape := globalAssignShape },
  { name := "global_assign", pl := "PL-21", group := "global", pairs := exactCast, forms := cast,
    shape := globalAssignShape },
  { name := "static_init", pl := "PL-22", group := "static", pairs := movable exactFew, forms := [.val, .as],
    shape := staticInitShape },
  { name := "static_init", pl := "PL-22", group := "static", pairs := exactFew, forms := [.lit, .litAs],
    shape := staticInitShape },
  { name := "static_assign", pl := "PL-22", group := "static", pairs := exactFew, forms := bare,
    shape := staticAssignShape },
  { name := "static_assign", pl := "PL-22", group := "static", pairs := exactCast, forms := cast,
    shape := staticAssignShape },
  { name := "match_same", pl := "PL-23", group := "branch", pairs := exactFew, forms := bare, shape := matchSameShape },
  { name := "match_each", pl := "PL-23", group := "branch", pairs := exactFew, forms := cast, shape := matchEachShape },
  { name := "ternary_same", pl := "PL-24", group := "branch", pairs := exactFew, forms := bare, shape := ternarySameShape },
  { name := "ternary_each", pl := "PL-24", group := "branch", pairs := exactFew, forms := cast, shape := ternaryEachShape },
  { name := "capture", pl := "PL-25", group := "lambda", pairs := movable exactFew, forms := [.val, .as],
    shape := captureShape },
  { name := "for_in", pl := "PL-26", group := "branch", pairs := plain exactFew, forms := [.val], shape := forInShape },
  { name := "default_lit", pl := "PL-27", group := "default", pairs := exactFew, forms := [.lit, .litAs],
    shape := defaultLitShape },
  { name := "default_global", pl := "PL-27", group := "default", pairs := plain exactFew, forms := [.val, .as],
    shape := defaultGlobalShape } ]

/-- 型が変種と一致しない数値（10.3節の拡大）と、固定長の配列（スライスの変種）の、場所の表 -/
def widenPlaces : List Place := [
  { name := "init", pl := "PL-01", group := "widen", pairs := widenAll, forms := [.val, .as, .lit], shape := initShape },
  { name := "assign", pl := "PL-02", group := "widen", pairs := widenAll, forms := [.val], shape := assignShape },
  { name := "arg", pl := "PL-04", group := "widen", pairs := widenAll, forms := [.val], shape := argShape },
  { name := "ret", pl := "PL-05", group := "widen", pairs := widenAll, forms := [.val], shape := retShape },
  { name := "field_init", pl := "PL-12", group := "widen", pairs := widenAll, forms := [.val], shape := fieldInitShape },
  { name := "init", pl := "PL-01", group := "array-to-slice", pairs := arrayToSlice, forms := [.val, .as],
    shape := initShape },
  { name := "assign", pl := "PL-02", group := "array-to-slice", pairs := arrayToSlice, forms := [.val, .as],
    shape := assignShape },
  { name := "arg", pl := "PL-04", group := "array-to-slice-arg", pairs := arrayToSlice, forms := [.val],
    shape := argShape, apart := true },
  { name := "arg", pl := "PL-04", group := "array-to-slice", pairs := arrayToSlice, forms := [.as], shape := argShape },
  { name := "ret", pl := "PL-05", group := "array-to-slice", pairs := arrayToSlice, forms := [.val, .as],
    shape := retShape },
  { name := "field_init", pl := "PL-12", group := "array-to-slice", pairs := arrayToSlice, forms := [.val, .as],
    shape := fieldInitShape } ]

/-- インターフェースの変種と、固定長の配列の変種を持つユニオンの、場所の表 -/
def specialPlaces : List Place := [
  { name := "init", pl := "PL-01", group := "special", pairs := specialAll, forms := anyForm, shape := initShape },
  { name := "assign", pl := "PL-02", group := "special", pairs := specialAll, forms := [.val, .as], shape := assignShape },
  { name := "arg", pl := "PL-04", group := "special", pairs := specialRest, forms := [.val], shape := argShape },
  { name := "arg", pl := "PL-04", group := "array-exact-arg", pairs := arrayExact, forms := [.val], shape := argShape,
    apart := true },
  { name := "arg", pl := "PL-04", group := "special", pairs := specialAll, forms := [.as], shape := argShape },
  { name := "ret", pl := "PL-05", group := "special", pairs := specialAll, forms := [.val, .as], shape := retShape },
  { name := "field_init", pl := "PL-12", group := "special", pairs := specialAll, forms := [.val, .as],
    shape := fieldInitShape } ]

/-- enumの変種を持つユニオンの、場所の表 -/
def enumPlaces : List Place := [
  { name := "init", pl := "PL-01", group := "enum-variant", pairs := enumAll, forms := [.val, .as], shape := initShape },
  { name := "arg", pl := "PL-04", group := "enum-variant", pairs := enumAll, forms := [.val, .as], shape := argShape },
  { name := "ret", pl := "PL-05", group := "enum-variant", pairs := enumAll, forms := [.val, .as], shape := retShape } ]

/-- インラインのユニオンの、場所の表（`as` の右へ、変種の並びをそのまま書く形は、使わない） -/
def inlinePlaces : List Place := [
  { name := "init", pl := "PL-01", group := "inline", pairs := inlineAll, forms := bare, shape := initShape },
  { name := "assign", pl := "PL-02", group := "inline", pairs := inlineAll, forms := bare, shape := assignShape },
  { name := "arg", pl := "PL-04", group := "inline", pairs := inlineAll, forms := bare, shape := argShape },
  { name := "ret", pl := "PL-05", group := "inline", pairs := inlineAll, forms := bare, shape := retShape },
  { name := "field_init", pl := "PL-12", group := "inline", pairs := inlineAll, forms := bare, shape := fieldInitShape } ]

/-- 変種を型の別名で書いたユニオンの、場所の表 -/
def aliasPlaces : List Place := [
  { name := "init", pl := "PL-01", group := "alias-named", pairs := aliasNamed, forms := [.val, .as], shape := initShape,
    apart := true },
  { name := "arg", pl := "PL-04", group := "alias-named", pairs := aliasNamed, forms := [.val], shape := argShape,
    apart := true },
  { name := "init", pl := "PL-01", group := "alias-direct", pairs := aliasDirect, forms := anyForm, shape := initShape },
  { name := "arg", pl := "PL-04", group := "alias-direct", pairs := aliasDirect, forms := bare, shape := argShape },
  { name := "ret", pl := "PL-05", group := "alias-direct", pairs := aliasDirect, forms := bare, shape := retShape } ]

/-- 場所の表の全て -/
def places : List Place := exactPlaces ++ widenPlaces ++ specialPlaces ++ enumPlaces ++ inlinePlaces ++ aliasPlaces

/-- 検査する場所の番号（`PL-03` と `PL-18` は、対象にしない。理由は項目の文書に書く） -/
def coveredPlaces : List String :=
  [ "PL-01", "PL-02", "PL-04", "PL-05", "PL-06", "PL-07", "PL-08", "PL-09", "PL-10", "PL-11", "PL-12", "PL-13", "PL-14",
    "PL-15", "PL-16", "PL-17", "PL-19", "PL-20", "PL-21", "PL-22", "PL-23", "PL-24", "PL-25", "PL-26", "PL-27" ]

-- 表は、検査する場所を全て含み、それ以外の番号を含まない
#guard coveredPlaces.all fun pl => places.any (·.pl == pl)
#guard places.all fun p => coveredPlaces.contains p.pl
-- どの場所にも、検査が1つ以上ある
#guard places.all fun p => !p.cases.isEmpty

/-- 場所の検査のまとまり（検査ごとに別のプログラムにする場所は、検査ごとのまとまりにする） -/
def placeBatches : List Batch :=
  let groups := dedup (places.filter (!·.apart) |>.map (·.group))
  let together := groups.map fun g =>
    ({ name := g, cases := (places.filter fun p => !p.apart && p.group == g).flatMap (·.cases) } : Batch)
  let apart := (places.filter (·.apart)).flatMap fun p =>
    p.cases.map fun c => ({ name := p.group ++ "-" ++ c.name, cases := [c] } : Batch)
  together ++ apart

end CmVerify.Items.Cm.Conv10
