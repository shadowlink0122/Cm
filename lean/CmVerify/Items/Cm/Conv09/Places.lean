import CmVerify.Items.Cm.Conv09.Script

/-!
# CM-CONV-09 の、使う場所ごとの検査

`docs/design/v0.18.0/lean-backend-verification.md` の「使う場所の一覧」（`PL-01` から `PL-27`）のうち、インターフェースの型が期待される場所ごとに、具象の値（かそのポインタ）を書いて、変換の結果を確かめる。

- 変換した値を式で読める場所は、変換の直後、変換元を書き換えた後、インターフェース値を通して書き換えた後の3回、インターフェース値と変換元を読む（`checkAfter`）
- 呼び出し先の仮引数へ変換される場所は、呼び出し先で読み、書き、もう1回読んだ行を返させて、呼び出しの後で変換元を読む（`cv_touch` と `cv_ptouch`）
- 今のコンパイラで変換が入らない場所は、場所と形ごとに別のまとまりにし、構造体は `Low`（値が小さい数だけ）にする
  - 変換されなかった構造体のバイトが `data` と `vtable` の組として読まれると、`vtable` が小さい数になり、メソッドの表を引く所で必ず止まる
-/

namespace CmVerify.Items.Cm.Conv09

open CmVerify.Gen
open CmVerify.Spec

/-- 段の並びと、構造体と補助の関数のほかに要る宣言 -/
abbrev Shape := List String × List Act

/-- 使う場所の1行 -/
structure Place where
  /-- 検査の名前の先頭 -/
  name : String
  /-- 設計の文書の番号 -/
  pl : String
  /-- まとまりを分ける語 -/
  group : String
  /-- 構造体 -/
  kinds : List Kind
  /-- 変換の形 -/
  forms : List Form
  /-- 検査の形 -/
  shape : Kind → Form → Shape

/-- 1つの場所の検査 -/
def Place.cases (p : Place) : List ExecCase :=
  p.forms.flatMap fun f =>
    p.kinds.map fun k =>
      let (decls, acts) := p.shape k f
      mkCase s!"{p.name}_{f.word}_{k.word}" decls acts

/-- 具象の値を渡す式（値の形はそのまま、ポインタの形はアドレス） -/
def pass (f : Form) (e : String) : String := if f.isPtr then s!"&{e}" else e

/-- 関数の中の `return` に書く式（`v` は、仮引数の名前） -/
def returned (f : Form) : String :=
  match f with
  | .val | .ptr => "v"
  | .as => "v as Probe"
  | .ptrAs => "v as Probe*"

/-- 仮引数の型（値の形は構造体、ポインタの形は構造体へのポインタ） -/
def paramTy (f : Form) (k : Kind) : String := if f.isPtr then s!"{k.name}*" else k.name

/-- 前後のフィールドが壊れていないことを確かめる欄 -/
def neighbors (e : String) : Out := .fixed ("\"{" ++ e ++ ".before} {" ++ e ++ ".after}\"") "1 2"

/-- インターフェースへのポインタの別名（配列の要素の型に、後置の `[]` を付けて書くため） -/
def refDecl : String := "typedef ProbeRef = Probe*;"

/-- 要素の型 -/
def elemTy (f : Form) : String := if f.isPtr then "ProbeRef" else "Probe"

/-- `PL-01` 宣言の初期化 -/
def initShape (k : Kind) (f : Form) : Shape :=
  ([], [.var k [s!"{k.name} s = @I;"], f.up 0 [s!"{f.ty} k = {f.src "s"};"]] ++ checkAfter k f 0 0 "k" "s")

/-- `PL-02` 代入（先に入れた値を1回読んでから代入する） -/
def assignShape (k : Kind) (f : Form) : Shape :=
  ([], [ .var k [s!"{k.name} first = @I;"],
         .var k [s!"{k.name} s = @I;"],
         f.up 0 [s!"{f.ty} k = {f.src "first"};"],
         .copy 0 [s!"{f.ty} old = k;"],
         .out [.face 0 (f.see "k" k.size)] "代入の前に読んだ値",
         f.setUp 0 1 [s!"k = {f.src "s"};"] ] ++
       checkAfter k f 0 1 "k" "s" ++
       [ .out [.face 1 (f.see "old" k.size), .cell 0 "first"] "代入の前に作ったコピーと、先の変換元" ])

/-- 呼び出し先の仮引数へ変換される場所の検査（`call` は、呼び出しの式。`@S` が変換する式に、`@N` が位置の数になる） -/
def calleeShape (decls : List String) (pre : List String) (call : String) (k : Kind) (f : Form) : Shape :=
  let expr := (call.replace "@S" (f.src "s")).replace "@N" (toString k.size)
  (decls, [ .var k [s!"{k.name} s = @I;"], .code pre, f.up 0 [],
            .touch 0 [s!"string r = {expr};"],
            .out [.held 0 "r", .cell 0 "s"] "呼び出し先で読み書きした値と、呼び出しの後の変換元" ])

/-- `PL-04` 関数の実引数 -/
def argShape (k : Kind) (f : Form) : Shape := calleeShape [] [] s!"{f.touch}(@S, @N, @B)" k f

/-- `PL-05` 関数の戻り値（`return` の位置で変換する） -/
def retShape (k : Kind) (f : Form) : Shape :=
  let fn := s!"cv_ret_{f.word}_{k.word}"
  ([s!"{f.ty} {fn}({paramTy f k} v) \{ return {returned f}; }"],
   [.var k [s!"{k.name} s = @I;"], f.up 0 [s!"{f.ty} k = {fn}({pass f "s"});"]] ++ checkAfter k f 0 0 "k" "s")

/-- メソッドと静的メソッドの仮引数で受け取る構造体 -/
def agentDecl : String :=
  "\n".intercalate
    [ "struct Agent { int id; }",
      "impl Agent {",
      "    string m_touch(Probe k, int n, long base) { return cv_touch(k, n, base); }",
      "    string m_ptouch(Probe* k, int n, long base) { return cv_ptouch(k, n, base); }",
      "    static string s_first(Probe k, int n, long base) { return cv_touch(k, n, base); }",
      "    static string s_pfirst(Probe* k, int n, long base) { return cv_ptouch(k, n, base); }",
      "    static string s_second(int z, Probe k, int n, long base) { return cv_touch(k, n, base); }",
      "    static string s_psecond(int z, Probe* k, int n, long base) { return cv_ptouch(k, n, base); }",
      "}" ]

/-- `PL-06` メソッドの実引数 -/
def methodArgShape (k : Kind) (f : Form) : Shape :=
  calleeShape [agentDecl] ["Agent agent = {id: 1};"] s!"agent.{if f.isPtr then "m_ptouch" else "m_touch"}(@S, @N, @B)" k f

/-- `PL-06` メソッドの戻り値 -/
def methodRetShape (k : Kind) (f : Form) : Shape :=
  let ty := s!"Giver_{f.word}_{k.word}"
  ([ "\n".intercalate
       [ s!"struct {ty} \{ int id; }",
         s!"impl {ty} \{",
         s!"    {f.ty} give({paramTy f k} v) \{ return {returned f}; }",
         "}" ] ],
   [ .var k [s!"{k.name} s = @I;"], .code [s!"{ty} giver = \{id: 1};"],
     f.up 0 [s!"{f.ty} k = giver.give({pass f "s"});"] ] ++ checkAfter k f 0 0 "k" "s")

/-- `PL-07` 静的メソッドの第2引数 -/
def staticSecondShape (k : Kind) (f : Form) : Shape :=
  calleeShape [agentDecl] [] s!"Agent::{if f.isPtr then "s_psecond" else "s_second"}(7, @S, @N, @B)" k f

/-- `PL-07` 静的メソッドの第1引数 -/
def staticFirstShape (k : Kind) (f : Form) : Shape :=
  calleeShape [agentDecl] [] s!"Agent::{if f.isPtr then "s_pfirst" else "s_first"}(@S, @N, @B)" k f

/-- コンストラクタの仮引数で受け取る構造体 -/
def keepDecl (f : Form) : String :=
  let ty := if f.isPtr then "PKeep" else "Keep"
  "\n".intercalate
    [ s!"struct {ty} \{ int before; {f.ty} held; int after; }",
      s!"impl {ty} \{",
      s!"    self({f.ty} k) \{ self.before = 1; self.held = k; self.after = 2; }",
      "}" ]

/-- `PL-07` コンストラクタの実引数（`expr` が真なら `T c = T(…);`、偽なら `T c(…);`） -/
def ctorShape (expr : Bool) (k : Kind) (f : Form) : Shape :=
  let ty := if f.isPtr then "PKeep" else "Keep"
  let stmt := if expr then s!"{ty} c = {ty}({f.src "s"});" else s!"{ty} c({f.src "s"});"
  ([keepDecl f],
   [.var k [s!"{k.name} s = @I;"], f.up 0 [stmt]] ++ checkAfter k f 0 0 "c.held" "s" ++
   [.out [neighbors "c"] "前後のフィールド"])

/-- インターフェースの値を経由して呼ぶメソッド（仮引数がインターフェースの型。引数と戻り値は、インターフェースの型のほかは整数だけにする） -/
def deskDecl (f : Form) : String :=
  let dot := if f.isPtr then "k->" else "k."
  let poke := if f.isPtr then "cv_ppoke" else "cv_poke"
  "\n".intercalate
    [ "interface Desk {", s!"    long relay({f.ty} k, int i);", s!"    void stir({f.ty} k, int n, long base);", "}",
      "struct Clerk { int id; }",
      "impl Clerk for Desk {",
      s!"    long relay({f.ty} k, int i) \{ return {dot}read(i); }",
      s!"    void stir({f.ty} k, int n, long base) \{ {poke}(k, n, base); }",
      "}" ]

/--
`PL-08` インターフェース経由の呼び出しの実引数。

1つ目の呼び出しは、呼び出し先が仮引数を通して読んだ値を返す。
2つ目の呼び出しは、呼び出し先が仮引数を通して全ての位置へ書く（値の形では変換元は変わらず、ポインタの形では変換元が変わる）。
-/
def ifaceArgShape (k : Kind) (f : Form) : Shape :=
  ([deskDecl f],
   [ .var k [s!"{k.name} s = @I;"], .code ["Clerk clerk = {id: 1};", "Desk desk = clerk;"],
     f.up 0 [s!"long got = desk.relay({f.src "s"}, 0);"],
     .out [.slot 0 0 "got"] "インターフェース経由の呼び出し先が、仮引数を通して読んだ値",
     f.up 0 [],
     .poke 1 [s!"desk.stir({f.src "s"}, {k.size}, @B);"],
     .out [.cell 0 "s"] "インターフェース経由の呼び出し先が、仮引数を通して書いた後の変換元" ])

/--
`PL-08` インターフェース経由の呼び出しの戻り値（`return` の位置で、`self` のフィールドを変換する）。

`Lender lender = vault;` が `vault` を複製するので、`return` が変換するのは、`lender` の中の複製のフィールドである。
`lender` の中のフィールドは、`peek` で読む（変換した値を通して書き換えても、`lender` の中のフィールドと `vault` のフィールドは変わらない）。
インターフェース値の番号は、`lender` が0、`k` が1である（セルは、`vault.inner` が0、`lender` の中のフィールドが1）。
-/
def ifaceRetShape (k : Kind) (f : Form) : Shape :=
  let ty := s!"Vault_{f.word}_{k.word}"
  let n := k.size
  let inside : List Out := (List.range n).map fun i => .slot 0 i s!"lender.peek({i})"
  ([ "\n".intercalate ["interface Lender {", "    Probe lend(int z);", "    long peek(int i);", "}"],
     s!"struct {ty} \{ int id; {k.name} inner; }",
     "\n".intercalate
       [ s!"impl {ty} for Lender \{",
         s!"    Probe lend(int z) \{ return {f.src "self.inner"}; }",
         "    long peek(int i) { return self.inner.read(i); }",
         "}" ] ],
   [ .var k [s!"{ty} vault = \{id: 1, inner: @T};"],
     .up 0 ["Lender lender = vault;"] "Lender",
     .up 1 ["Probe k = lender.lend(0);"],
     .out ([.face 1 (f.see "k" n)] ++ inside) "変換の直後に読んだ値と、呼び出したインターフェース値の中のフィールド",
     .poke 1 [f.poke "k" n],
     .out ([.face 1 (f.see "k" n)] ++ inside ++ [.cell 0 "vault.inner"])
       "変換した値を通して書き換えた後の値と、呼び出したインターフェース値の中のフィールドと、元の構造体のフィールド" ])

/-- 関数ポインタの型の別名 -/
def touchFnDecls : List String :=
  [refDecl, "typedef TouchFn = string*(Probe, int, long);", "typedef PTouchFn = string*(ProbeRef, int, long);"]

/-- `PL-09` 関数ポインタ経由の呼び出しの実引数（関数ポインタは、ローカル変数） -/
def fnptrArgShape (k : Kind) (f : Form) : Shape :=
  calleeShape touchFnDecls [if f.isPtr then "PTouchFn fp = cv_ptouch;" else "TouchFn fp = cv_touch;"] "fp(@S, @N, @B)" k f

/-- `PL-09` 関数ポインタ経由の呼び出しの戻り値 -/
def fnptrRetShape (k : Kind) (f : Form) : Shape :=
  let fn := s!"cv_ret_{f.word}_{k.word}"
  ([ s!"{f.ty} {fn}({paramTy f k} v) \{ return {returned f}; }",
     s!"typedef RetFn_{k.word} = Probe*({k.name});" ],
   [ .var k [s!"{k.name} s = @I;"], .code [s!"RetFn_{k.word} fp = {fn};"],
     f.up 0 ["Probe k = fp(s);"] ] ++ checkAfter k f 0 0 "k" "s")

/-- `PL-09` 関数ポインタの仮引数を経由した呼び出しの実引数 -/
def fnptrParamShape (k : Kind) (f : Form) : Shape :=
  let fn := s!"cv_via_{k.word}"
  (touchFnDecls ++ [s!"string {fn}(TouchFn fp, {k.name} v, int n, long base) \{ return fp(v, n, base); }"],
   [ .var k [s!"{k.name} s = @I;"], f.up 0 [],
     .touch 0 [s!"string r = {fn}(cv_touch, s, {k.size}, @B);"],
     .out [.held 0 "r", .cell 0 "s"] "呼び出し先で読み書きした値と、呼び出しの後の変換元" ])

/-- ラムダの本体で、仮引数 `k` を読み、書き、もう1回読んだ行を作る文（`cv_touch` と同じ行を作る。ラムダの本体からは、トップレベルの関数を呼ばない） -/
def inlineTouch (f : Form) : List String :=
  let dot := if f.isPtr then "k->" else "k."
  [ s!"    string line = \"\{{dot}tag()}:\";",
    s!"    for (int i = 0; i < n; i++) \{ long x = {dot}read(i); line = line + \" \{x}\"; }",
    s!"    for (int j = 0; j < n; j++) \{ long v = base + (j as long); {dot}put(j, v); }",
    s!"    line = line + \" > \{{dot}tag()}:\";",
    s!"    for (int m = 0; m < n; m++) \{ long y = {dot}read(m); line = line + \" \{y}\"; }",
    "    return line;" ]

/-- `PL-10` ラムダの実引数 -/
def lambdaArgShape (k : Kind) (f : Form) : Shape :=
  calleeShape [] ([s!"auto fn = ({f.ty} k, int n, long base) => \{"] ++ inlineTouch f ++ ["};"]) "fn(@S, @N, @B)" k f

/-- `PL-10` ラムダの戻り値（式形式のラムダの本体に `as` を書く。戻り値の型は、式から決まる） -/
def lambdaRetShape (k : Kind) (f : Form) : Shape :=
  ([], [ .var k [s!"{k.name} s = @I;"],
         .code [s!"auto fn = ({paramTy f k} v) => {returned f};"],
         f.up 0 [s!"{f.ty} k = fn({pass f "s"});"] ] ++ checkAfter k f 0 0 "k" "s")

/-- ジェネリック関数の、型パラメータを含まない仮引数 -/
def genericDecls : List String :=
  [ "<T> string cv_gen_touch(T lead, Probe k, int n, long base) { return cv_touch(k, n, base); }",
    "<T> string cv_gen_ptouch(T lead, Probe* k, int n, long base) { return cv_ptouch(k, n, base); }" ]

/-- `PL-11` ジェネリック関数の実引数 -/
def genericArgShape (k : Kind) (f : Form) : Shape :=
  calleeShape genericDecls [] s!"{if f.isPtr then "cv_gen_ptouch" else "cv_gen_touch"}(1, @S, @N, @B)" k f

/-- `PL-11` ジェネリック関数の戻り値 -/
def genericRetShape (k : Kind) (f : Form) : Shape :=
  let fn := s!"cv_gen_ret_{f.word}_{k.word}"
  ([s!"<T> Probe {fn}(T lead, {k.name} v) \{ return {returned f}; }"],
   [.var k [s!"{k.name} s = @I;"], f.up 0 [s!"Probe k = {fn}(1, s);"]] ++ checkAfter k f 0 0 "k" "s")

/-- `PL-11` 境界を持つ型パラメータの値からの変換（`<T: Probe>` の本体の `t as Probe` を、`return` に書く） -/
def boundRetShape (k : Kind) (f : Form) : Shape :=
  (["<T: Probe> Probe cv_wrap(T t) { return t as Probe; }"],
   [.var k [s!"{k.name} s = @I;"], f.up 0 ["Probe k = cv_wrap(s);"]] ++ checkAfter k f 0 0 "k" "s")

/--
境界を持つ型パラメータの値を変換する関数を呼ぶ検査。

呼び出し先は、変換した値を通して読み書きした行に続けて、仮引数 `t` をもう1回変換して読んだ行を出力する（1回目の変換が複製を作っていれば、`t` は変わっていない）。
インターフェース値の番号は、1回目の変換が0、2回目の変換が1である。
-/
def boundCalleeShape (decl : String) (call : String) (k : Kind) : Shape :=
  ([decl],
   [ .var k [s!"{k.name} s = @I;"], .up 0 [],
     .touch 0 [call.replace "@N" (toString k.size)],
     .up 0 [],
     .said 0 "呼び出し先で読み書きした値と、その後の仮引数" [.face 1 ""],
     .out [.cell 0 "s"] "呼び出しの後の変換元" ])

/-- `PL-11` 境界を持つ型パラメータの値からの変換（`<T: Probe>` の本体の `t as Probe` を、実引数に書く） -/
def boundArgShape (k : Kind) (_ : Form) : Shape :=
  boundCalleeShape
    ("\n".intercalate
      [ "<T: Probe> void cv_wrap_touch(T t, int n, long base) {",
        "    string r = cv_touch(t as Probe, n, base);",
        "    println(r + \" | \" + cv_face(t as Probe, n));",
        "}" ])
    "cv_wrap_touch(s, @N, @B);" k

/-- `PL-11` 境界を持つ型パラメータの値からの変換（`<T: Probe>` の本体の `t as Probe` を、宣言の初期化子に書く） -/
def boundInitShape (k : Kind) (_ : Form) : Shape :=
  boundCalleeShape
    ("\n".intercalate
      [ "<T: Probe> void cv_wrap_init(T t, int n, long base) {",
        "    Probe k = t as Probe;",
        "    string r = cv_touch(k, n, base);",
        "    println(r + \" | \" + cv_face(t as Probe, n));",
        "}" ])
    "cv_wrap_init(s, @N, @B);" k

/-- インターフェースの型のフィールドを持つ構造体 -/
def holderDecl (f : Form) : String :=
  if f.isPtr then "struct PHolder { int before; Probe* p; int after; }" else "struct Holder { int before; Probe p; int after; }"

/-- インターフェースの型のフィールドを持つ構造体の名前 -/
def holderTy (f : Form) : String := if f.isPtr then "PHolder" else "Holder"

/-- `PL-12` 構造体リテラルのフィールド -/
def fieldInitShape (k : Kind) (f : Form) : Shape :=
  ([holderDecl f],
   [ .var k [s!"{k.name} s = @I;"],
     f.up 0 [s!"{holderTy f} h = \{before: 1, p: {f.src "s"}, after: 2};"] ] ++
   checkAfter k f 0 0 "h.p" "s" ++ [.out [neighbors "h"] "前後のフィールド"])

/-- フィールドへ代入する検査（`assign` は、代入の文。`@S` が変換する式になる） -/
def fieldStoreShape (pre : List String) (assign : String) (k : Kind) (f : Form) : Shape :=
  ([holderDecl f],
   [ .var k [s!"{k.name} first = @I;"],
     .var k [s!"{k.name} s = @I;"],
     f.up 0 [s!"{holderTy f} h = \{before: 1, p: {f.src "first"}, after: 2};"],
     .code pre,
     .out [.face 0 (f.see "h.p" k.size)] "代入の前に読んだ値",
     f.setUp 0 1 [assign.replace "@S" (f.src "s")] ] ++
   checkAfter k f 0 1 "h.p" "s" ++ [.out [neighbors "h", .cell 0 "first"] "前後のフィールドと、先の変換元"])

/-- `PL-13` フィールドへの代入 -/
def fieldAssignShape : Kind → Form → Shape := fieldStoreShape [] "h.p = @S;"

/-- `PL-19` ポインタ経由の代入 -/
def ptrFieldAssignShape (k : Kind) (f : Form) : Shape :=
  fieldStoreShape [s!"{holderTy f}* hp = &h;"] "hp->p = @S;" k f

/-- 2つの値を要素にして作る検査（`make` は、宣言の文。`@E` が要素の型に、`@A` と `@C` が変換する式になる） -/
def pairLitShape (make : String) (e : String) (k : Kind) (f : Form) : Shape :=
  let stmt := ((make.replace "@E" (elemTy f)).replace "@A" (f.src "s")).replace "@C" (f.src "s2")
  ([refDecl],
   [ .var k [s!"{k.name} s = @I;"], .var k [s!"{k.name} s2 = @I;"],
     f.up 0 [stmt], f.up 1 [] ] ++
   checkAfter k f 0 0 s!"{e}[0]" "s" ++
   [.out [.face 1 (f.see s!"{e}[1]" k.size), .cell 1 "s2"] "隣の要素と、その変換元"])

/-- `PL-14` 配列リテラルの要素 -/
def arrayLitShape : Kind → Form → Shape := pairLitShape "@E[2] arr = [@A, @C];" "arr"

/-- `PL-14` スライスのリテラルの要素 -/
def sliceLitShape : Kind → Form → Shape := pairLitShape "@E[] sl = [@A, @C];" "sl"

/-- 要素へ代入する検査（`make` は、宣言の文。`@E` が要素の型に、`@A` が変換する式になる） -/
def elemStoreShape (make : String) (e : String) (k : Kind) (f : Form) : Shape :=
  let stmt := (make.replace "@E" (elemTy f)).replace "@A" (f.src "first")
  ([refDecl],
   [ .var k [s!"{k.name} first = @I;"], .var k [s!"{k.name} s = @I;"],
     f.up 0 [stmt], f.up 0 [],
     .out [.face 1 (f.see s!"{e}[1]" k.size)] "代入の前に読んだ値",
     f.setUp 1 1 [s!"{e}[1] = {f.src "s"};"] ] ++
   checkAfter k f 1 1 s!"{e}[1]" "s" ++
   [.out [.face 0 (f.see s!"{e}[0]" k.size), .cell 0 "first"] "隣の要素と、先の変換元"])

/-- `PL-15` 配列の要素への代入 -/
def elemAssignShape : Kind → Form → Shape := elemStoreShape "@E[2] arr = [@A, @A];" "arr"

/-- `PL-15` スライスの要素への代入 -/
def sliceElemAssignShape : Kind → Form → Shape := elemStoreShape "@E[] sl = [@A, @A];" "sl"

/-- `PL-16` スライスの `push` の実引数 -/
def pushShape (k : Kind) (f : Form) : Shape :=
  ([refDecl],
   [ .var k [s!"{k.name} first = @I;"], .var k [s!"{k.name} s = @I;"],
     f.up 0 [s!"{elemTy f}[] sl = [{f.src "first"}];"],
     .out [.face 0 (f.see "sl[0]" k.size)] "push の前に読んだ値",
     f.up 1 [s!"sl.push({f.src "s"});"] ] ++
   checkAfter k f 1 1 "sl[1]" "s" ++
   [.out [.fixed "\"{sl.len()}\"" "2", .face 0 (f.see "sl[0]" k.size), .cell 0 "first"] "長さと、先の要素と、その変換元"])

/-- `PL-16` インターフェース型の変数の `push`（変数と、格納した要素が、同じ値を共有する） -/
def pushSharedShape (k : Kind) (_ : Form) : Shape :=
  let n := k.size
  ([],
   [ .var k [s!"{k.name} first = @I;"], .var k [s!"{k.name} s = @I;"],
     .up 0 ["Probe kfirst = first;"], .up 1 ["Probe k = s;"],
     .copy 0 ["Probe[] sl = [kfirst];"], .copy 1 ["sl.push(k);"],
     .poke 1 [s!"cv_poke(k, {n}, @B);"],
     .out [.face 3 s!"cv_face(sl[1], {n})", .face 1 s!"cv_face(k, {n})", .cell 1 "s"] "変数を通して書き換えた後の、要素と変数と変換元",
     .poke 3 [s!"cv_poke(sl[1], {n}, @B);"],
     .out [.face 3 s!"cv_face(sl[1], {n})", .face 1 s!"cv_face(k, {n})", .face 2 s!"cv_face(sl[0], {n})"] "要素を通して書き換えた後の、要素と変数と先の要素" ])

/-- インターフェースの型のペイロードを持つenum -/
def slotDecls (f : Form) : List String :=
  let ty := if f.isPtr then "PSlot" else "Slot"
  [ s!"enum {ty} \{ Hold({f.ty}), Empty }",
    "\n".intercalate
      [ s!"string cv_{if f.isPtr then "pslot" else "slot"}_touch({ty} e, int n, long base) \{",
        "    match (e) {",
        s!"        {ty}::Hold(k) => \{ return {f.touch}(k, n, base); }",
        s!"        {ty}::Empty => \{ return \"empty\"; }",
        "    }",
        "    return \"none\";",
        "}" ] ]

/-- `PL-17` enumのペイロード -/
def enumShape (k : Kind) (f : Form) : Shape :=
  calleeShape (slotDecls f) []
    (if f.isPtr then "cv_pslot_touch(PSlot::Hold(@S), @N, @B)" else "cv_slot_touch(Slot::Hold(@S), @N, @B)") k f

/-- `PL-17` 組み込みの `Option` のペイロード -/
def optionShape (k : Kind) (f : Form) : Shape :=
  calleeShape
    [ "\n".intercalate
        [ "string cv_opt_touch(Option<Probe> e, int n, long base) {",
          "    match (e) {",
          "        Option::Some(k) => { return cv_touch(k, n, base); }",
          "        Option::None => { return \"empty\"; }",
          "    }",
          "    return \"none\";",
          "}" ] ]
    [] "cv_opt_touch(Option::Some(@S), @N, @B)" k f

/-- `self` のフィールドと配列へ代入するメソッドを持つ構造体 -/
def ownDecl (k : Kind) (f : Form) : String :=
  let ty := s!"Own_{f.word}_{k.word}"
  "\n".intercalate
    [ s!"struct {ty} \{ int before; {f.ty} p; {elemTy f}[2] slots; int after; }",
      s!"impl {ty} \{",
      s!"    void set_p({paramTy f k} v) \{ self.p = {returned f}; }",
      s!"    void set_slot({paramTy f k} v) \{ self.slots[1] = {returned f}; }",
      "}" ]

/-- `self` を経由して代入する検査（`value` は代入先のインターフェース値、`e` はそれを読む式） -/
def selfStoreShape (method : String) (value : Nat) (e : String) (k : Kind) (f : Form) : Shape :=
  let ty := s!"Own_{f.word}_{k.word}"
  let first := f.src "first"
  let rest := [(0, "o.p"), (1, "o.slots[0]"), (2, "o.slots[1]")].filter (·.1 != value)
  ([refDecl, ownDecl k f],
   [ .var k [s!"{k.name} first = @I;"], .var k [s!"{k.name} s = @I;"],
     f.up 0 [s!"{ty} o = \{before: 1, p: {first}, slots: [{first}, {first}], after: 2};"], f.up 0 [], f.up 0 [],
     .out [.face value (f.see e k.size)] "代入の前に読んだ値",
     f.setUp value 1 [s!"o.{method}({pass f "s"});"] ] ++
   checkAfter k f value 1 e "s" ++
   [.out ([neighbors "o"] ++ rest.map fun (v, x) => .face v (f.see x k.size)) "前後のフィールドと、他のインターフェース値"])

/-- `PL-20` `self` のフィールドへの代入 -/
def selfAssignShape : Kind → Form → Shape := selfStoreShape "set_p" 0 "o.p"

/-- `PL-20` `self` の配列のフィールドの要素への代入 -/
def selfElemAssignShape : Kind → Form → Shape := selfStoreShape "set_slot" 2 "o.slots[1]"

/--
`PL-19` ポインタを経由した、配列のフィールドの要素への代入。

構造体へのポインタ `op` を経由して、配列のフィールドの要素へ代入する（読むのは、構造体の変数 `o` からにする）。
インターフェース値の番号は、`o.p` が0、`o.slots[0]` が1、`o.slots[1]` が2である。
-/
def ptrElemAssignShape (k : Kind) (f : Form) : Shape :=
  let ty := s!"Own_{f.word}_{k.word}"
  let first := f.src "first"
  ([refDecl, ownDecl k f],
   [ .var k [s!"{k.name} first = @I;"], .var k [s!"{k.name} s = @I;"],
     f.up 0 [s!"{ty} o = \{before: 1, p: {first}, slots: [{first}, {first}], after: 2};"], f.up 0 [], f.up 0 [],
     .code [s!"{ty}* op = &o;"],
     .out [.face 2 (f.see "o.slots[1]" k.size)] "代入の前に読んだ値",
     f.setUp 2 1 [s!"op->slots[1] = {f.src "s"};"] ] ++
   checkAfter k f 2 1 "o.slots[1]" "s" ++
   [ .out [neighbors "o", .face 0 (f.see "o.p" k.size), .face 1 (f.see "o.slots[0]" k.size), .cell 0 "first"]
       "前後のフィールドと、他のインターフェース値と、先の変換元" ])

/-- `PL-21` グローバル変数の宣言の初期化子（変換元は、先に宣言したグローバル変数） -/
def globalInitShape (k : Kind) (f : Form) : Shape :=
  let gs := s!"gs_{f.word}_{k.word}"
  let gk := s!"gk_{f.word}_{k.word}"
  ([s!"{k.name} {gs} = {k.lit 0};", s!"{f.ty} {gk} = {f.src gs};"],
   [.var k [], f.up 0 []] ++ checkAfter k f 0 0 gk gs)

/-- `PL-21` グローバル変数への代入 -/
def globalAssignShape (k : Kind) (f : Form) : Shape :=
  let gs := s!"gfirst_{f.word}_{k.word}"
  let gk := s!"gheld_{f.word}_{k.word}"
  ([s!"{k.name} {gs} = {k.lit 0};", s!"Probe {gk} = {gs};"],
   [ .var k [], .var k [s!"{k.name} s = @I;"], .up 0 [],
     .out [.face 0 (f.see gk k.size)] "代入の前に読んだ値",
     f.setUp 0 1 [s!"{gk} = {f.src "s"};"] ] ++
   checkAfter k f 0 1 gk "s" ++ [.out [.cell 0 gs] "先の変換元"])

/-- `PL-21` グローバル変数への代入（ポインタの形。代入先は `null` で初期化しておき、変換元はグローバル変数にする） -/
def globalAssignPtrShape (k : Kind) (f : Form) : Shape :=
  let gs := s!"gsrcp_{f.word}_{k.word}"
  let gk := s!"gheldp_{f.word}_{k.word}"
  ([s!"{k.name} {gs} = {k.lit 0};", s!"Probe* {gk} = null;"],
   [.var k [], f.up 0 [s!"{gk} = {f.src gs};"]] ++ checkAfter k f 0 0 gk gs)

/-- `PL-21` グローバル変数の宣言の初期化子の中の、構造体リテラルのフィールドと配列リテラルの要素 -/
def globalNestedShape (k : Kind) (f : Form) : Shape :=
  let gs := s!"gin_{f.word}_{k.word}"
  let gh := s!"ghold_{f.word}_{k.word}"
  let ga := s!"garr_{f.word}_{k.word}"
  ([ refDecl, holderDecl f, s!"{k.name} {gs} = {k.lit 0};",
     s!"{holderTy f} {gh} = {holderTy f}\{before: 1, p: {f.src gs}, after: 2};",
     s!"{elemTy f}[2] {ga} = [{f.src gs}, {f.src gs}];" ],
   [.var k [], f.up 0 [], f.up 0 [], f.up 0 []] ++ checkAfter k f 0 0 s!"{gh}.p" gs ++
   [ .out [neighbors gh] "前後のフィールド",
     .poke 1 [f.poke s!"{ga}[0]" k.size],
     .out [.face 1 (f.see s!"{ga}[0]" k.size), .face 2 (f.see s!"{ga}[1]" k.size), .cell 0 gs] "配列の2つの要素と、変換元" ])

/-- `PL-22` `static` 変数の宣言の初期化子（変換元は、同じ関数のローカル変数） -/
def staticInitShape (k : Kind) (f : Form) : Shape :=
  ([], [.var k [s!"{k.name} s = @I;"], f.up 0 [s!"static Probe kept = {f.src "s"};"]] ++ checkAfter k f 0 0 "kept" "s")

/-- `PL-22` `static` 変数の宣言の初期化子（ポインタの形。変換元はグローバル変数にする） -/
def staticInitPtrShape (k : Kind) (f : Form) : Shape :=
  let gs := s!"gstp_{f.word}_{k.word}"
  ([s!"{k.name} {gs} = {k.lit 0};"],
   [.var k [], f.up 0 [s!"static Probe* kept = {f.src gs};"]] ++ checkAfter k f 0 0 "kept" gs)

/-- `PL-22` `static` 変数への代入 -/
def staticAssignShape (k : Kind) (f : Form) : Shape :=
  ([], [ .var k [s!"{k.name} first = @I;"], .var k [s!"{k.name} s = @I;"],
         f.up 0 [s!"static Probe kept = {f.src "first"};"],
         .out [.face 0 (f.see "kept" k.size)] "代入の前に読んだ値",
         f.setUp 0 1 [s!"kept = {f.src "s"};"] ] ++
       checkAfter k f 0 1 "kept" "s" ++ [.out [.cell 0 "first"] "先の変換元"])

/-- 2つの分岐から選ぶ検査（`pick` は、選ぶ式を作る。引数は、選ぶ値と、2つの分岐の式） -/
def branchShape (pre : List String) (pick : String → String → String → List String) (sel : String × String)
    (k : Kind) (f : Form) : Shape :=
  let chosen := fun (name which : String) =>
    match pick which (f.src "s") (f.src "s2") with
    | [] => []
    | first :: rest => [s!"{f.ty} {name} = {first}"] ++ rest
  ([], [ .var k [s!"{k.name} s = @I;"], .var k [s!"{k.name} s2 = @I;"], .code pre,
         f.up 0 (chosen "k" sel.1), f.up 1 (chosen "k2" sel.2) ] ++
       checkAfter k f 0 0 "k" "s" ++ checkAfter k f 1 1 "k2" "s2")

/-- `PL-23` 式形式の `match` のアームの値（どのアームも同じ構造体。判別する値は、変数に入れてから渡す） -/
def matchShape : Kind → Form → Shape :=
  branchShape ["int one = 1;", "int two = 2;"]
    (fun which a b => [s!"match ({which}) \{", s!"    1 => {a},", s!"    _ => {b},", "};"]) ("one", "two")

/-- `PL-24` 三項演算子の分岐の値（どの分岐も同じ構造体。分岐は括弧で囲む） -/
def ternaryShape : Kind → Form → Shape :=
  branchShape ["bool yes = true;", "bool no = false;"] (fun which a b => [s!"{which} ? ({a}) : ({b});"]) ("yes", "no")

/-- `PL-25` ラムダのキャプチャ（キャプチャした構造体を、ラムダの本体で変換する。ラムダを作ってから呼ぶまでの間に、キャプチャした変数を書き換えない） -/
def captureShape (k : Kind) (f : Form) : Shape :=
  ([], [ .var k [s!"{k.name} s = @I;"],
         .code (["auto fn = (int n, long base) => {", s!"    Probe k = {f.src "s"};"] ++ inlineTouch .val ++ ["};"]),
         f.up 0 [],
         .touch 0 [s!"string r = fn({k.size}, @B);"],
         .out [.held 0 "r", .cell 0 "s"] "ラムダの本体で読み書きした値と、呼び出しの後の変換元" ])

/-- `PL-26` `for-in` のループ変数（構造体の配列を、インターフェースの型のループ変数で回す） -/
def forInShape (k : Kind) (f : Form) : Shape :=
  ([], [ .var k [s!"{k.name} e0 = @I;"], .var k [s!"{k.name} e1 = @I;"],
         .code [s!"{k.name}[2] ks = [e0, e1];"],
         f.up 0 [],
         .touch 0 ["long base = @B;", "for (Probe k in ks) {", s!"    println(cv_touch(k, {k.size}, base));",
                   "    base = base + 10;", "}"],
         .said 0 "1周目のループ変数を通して読み書きした値",
         f.up 1 [],
         .touch 1 [],
         .said 1 "2周目のループ変数を通して読み書きした値",
         .out [.cell 0 "ks[0]", .cell 1 "ks[1]"] "ループの後の配列の要素" ])

/-- `PL-27` デフォルト引数（初期値がグローバル変数。呼び出しのたびに、その時のグローバル変数の値を変換する） -/
def defaultArgShape (k : Kind) (f : Form) : Shape :=
  let gs := s!"gdef_{f.word}_{k.word}"
  let fn := s!"cv_dflt_{f.word}_{k.word}"
  ([ s!"{k.name} {gs} = {k.lit 0};",
     s!"string {fn}(int n, long base, Probe k = {gs}) \{ return cv_touch(k, n, base); }" ],
   [ .var k [], f.up 0 [],
     .touch 0 [s!"string r = {fn}({k.size}, @B);"],
     .out [.held 0 "r", .cell 0 gs] "1回目の呼び出し先で読み書きした値と、呼び出しの後の変換元",
     .write 0 gs,
     f.up 0 [],
     .touch 1 [s!"string r2 = {fn}({k.size}, @B);"],
     .out [.held 1 "r2", .cell 0 gs] "変換元を書き換えた後の呼び出し先で読み書きした値と、呼び出しの後の変換元" ])

/-- `PL-27` デフォルト引数（初期値が関数の呼び出し。値の形は構造体を返す関数、ポインタの形はグローバル変数のアドレスを返す関数） -/
def defaultCallShape (k : Kind) (f : Form) : Shape :=
  let gs := s!"gdefc_{f.word}_{k.word}"
  let fn := s!"cv_dfltc_{f.word}_{k.word}"
  let make := s!"cv_dflt_make_{f.word}_{k.word}"
  if f.isPtr then
    ([ s!"{k.name} {gs} = {k.lit 0};",
       s!"{k.name}* {make}() \{ return &{gs}; }",
       s!"string {fn}(int n, long base, Probe* k = {make}()) \{ return cv_ptouch(k, n, base); }" ],
     [ .var k [], f.up 0 [],
       .touch 0 [s!"string r = {fn}({k.size}, @B);"],
       .out [.held 0 "r", .cell 0 gs] "1回目の呼び出し先で読み書きした値と、呼び出しの後のグローバル変数",
       .write 0 gs,
       f.up 0 [],
       .touch 1 [s!"string r2 = {fn}({k.size}, @B);"],
       .out [.held 1 "r2", .cell 0 gs] "グローバル変数を書き換えた後の呼び出し先で読み書きした値と、呼び出しの後のグローバル変数" ])
  else
    ([ s!"{k.name} {make}() \{ {k.name} made = {k.lit 0}; return made; }",
       s!"string {fn}(int n, long base, Probe k = {make}()) \{ return cv_touch(k, n, base); }" ],
     [ .var k [], f.up 0 [],
       .touch 0 [s!"string r = {fn}({k.size}, @B);"],
       .out [.held 0 "r"] "1回目の呼び出し先で読み書きした値",
       f.up 0 [],
       .touch 1 [s!"string r2 = {fn}({k.size}, @B);"],
       .out [.held 1 "r2"] "2回目の呼び出し先で読み書きした値（1回目の書き込みは残らない）" ])

/-- 値の形と、ポインタの形 -/
def both : List Form := [.val, .ptr]

/-- 使う場所の表 -/
def places : List Place := [
  { name := "init", pl := "PL-01", group := "core", kinds := Kind.all, forms := Form.all, shape := initShape },
  { name := "assign", pl := "PL-02", group := "core", kinds := Kind.all, forms := Form.all, shape := assignShape },
  { name := "arg", pl := "PL-04", group := "call", kinds := Kind.all, forms := both, shape := argShape },
  { name := "arg", pl := "PL-04", group := "call", kinds := [kDuo], forms := [.as, .ptrAs], shape := argShape },
  { name := "ret", pl := "PL-05", group := "call", kinds := Kind.all, forms := both, shape := retShape },
  { name := "ret", pl := "PL-05", group := "call", kinds := [kDuo], forms := [.as, .ptrAs], shape := retShape },
  { name := "method_arg", pl := "PL-06", group := "method", kinds := Kind.few, forms := [.val, .as, .ptr], shape := methodArgShape },
  { name := "method_ret", pl := "PL-06", group := "method", kinds := Kind.few, forms := both, shape := methodRetShape },
  { name := "static_arg2", pl := "PL-07", group := "method", kinds := Kind.few, forms := both, shape := staticSecondShape },
  { name := "static_arg1", pl := "PL-07", group := "method", kinds := [kDuo], forms := [.as, .ptrAs], shape := staticFirstShape },
  { name := "static_arg1", pl := "PL-07", group := "static-first-val", kinds := [kLow], forms := [.val], shape := staticFirstShape },
  { name := "static_arg1", pl := "PL-07", group := "static-first-ptr", kinds := [kLow], forms := [.ptr], shape := staticFirstShape },
  { name := "ctor_decl", pl := "PL-07", group := "ctor", kinds := [kDuo], forms := [.as, .ptrAs], shape := ctorShape false },
  { name := "ctor_expr", pl := "PL-07", group := "ctor", kinds := [kDuo], forms := [.as], shape := ctorShape true },
  { name := "ctor_decl", pl := "PL-07", group := "ctor-decl-val", kinds := [kLow], forms := [.val], shape := ctorShape false },
  { name := "ctor_decl", pl := "PL-07", group := "ctor-decl-ptr", kinds := [kLow], forms := [.ptr], shape := ctorShape false },
  { name := "ctor_expr", pl := "PL-07", group := "ctor-expr-val", kinds := [kLow], forms := [.val], shape := ctorShape true },
  { name := "iface_ret", pl := "PL-08", group := "iface", kinds := Kind.few, forms := [.val, .as], shape := ifaceRetShape },
  { name := "iface_arg", pl := "PL-08", group := "iface-arg-val", kinds := [kLow], forms := [.val], shape := ifaceArgShape },
  { name := "iface_arg", pl := "PL-08", group := "iface-arg-ptr", kinds := [kLow], forms := [.ptr], shape := ifaceArgShape },
  { name := "fnptr_arg", pl := "PL-09", group := "fnptr", kinds := Kind.few, forms := [.val, .as, .ptr], shape := fnptrArgShape },
  { name := "fnptr_ret", pl := "PL-09", group := "fnptr", kinds := Kind.few, forms := [.val], shape := fnptrRetShape },
  { name := "fnptr_param_arg", pl := "PL-09", group := "fnptr-param", kinds := [kDuo], forms := [.val], shape := fnptrParamShape },
  { name := "lambda_arg", pl := "PL-10", group := "fnptr", kinds := Kind.few, forms := both, shape := lambdaArgShape },
  { name := "lambda_ret", pl := "PL-10", group := "fnptr", kinds := Kind.few, forms := [.as, .ptrAs], shape := lambdaRetShape },
  { name := "generic_arg", pl := "PL-11", group := "generic", kinds := Kind.few, forms := [.val, .as, .ptr], shape := genericArgShape },
  { name := "generic_ret", pl := "PL-11", group := "generic", kinds := Kind.few, forms := [.val], shape := genericRetShape },
  { name := "bound_ret", pl := "PL-11", group := "generic", kinds := Kind.all, forms := [.as], shape := boundRetShape },
  { name := "bound_arg", pl := "PL-11", group := "generic", kinds := Kind.few, forms := [.as], shape := boundArgShape },
  { name := "bound_init", pl := "PL-11", group := "generic", kinds := Kind.few, forms := [.as], shape := boundInitShape },
  { name := "field_init", pl := "PL-12", group := "store", kinds := Kind.all, forms := both, shape := fieldInitShape },
  { name := "field_init", pl := "PL-12", group := "store", kinds := [kDuo], forms := [.as, .ptrAs], shape := fieldInitShape },
  { name := "field_assign", pl := "PL-13", group := "store", kinds := Kind.all, forms := both, shape := fieldAssignShape },
  { name := "array_lit", pl := "PL-14", group := "array", kinds := Kind.all, forms := [.val], shape := arrayLitShape },
  { name := "array_lit", pl := "PL-14", group := "array", kinds := [kDuo], forms := [.as, .ptr], shape := arrayLitShape },
  { name := "slice_lit", pl := "PL-14", group := "array", kinds := Kind.few, forms := [.val], shape := sliceLitShape },
  { name := "elem_assign", pl := "PL-15", group := "array", kinds := Kind.all, forms := [.val], shape := elemAssignShape },
  { name := "elem_assign", pl := "PL-15", group := "array", kinds := [kDuo], forms := [.ptr], shape := elemAssignShape },
  { name := "slice_elem_assign", pl := "PL-15", group := "array", kinds := Kind.few, forms := [.val], shape := sliceElemAssignShape },
  { name := "push", pl := "PL-16", group := "array", kinds := Kind.few, forms := [.val, .as], shape := pushShape },
  { name := "push", pl := "PL-16", group := "array", kinds := [kDuo], forms := [.ptr], shape := pushShape },
  { name := "push_shared", pl := "PL-16", group := "array", kinds := [kDuo], forms := [.val], shape := pushSharedShape },
  { name := "enum_payload", pl := "PL-17", group := "enum", kinds := [kDuo], forms := [.as, .ptrAs], shape := enumShape },
  { name := "option_some", pl := "PL-17", group := "enum", kinds := [kDuo], forms := [.as], shape := optionShape },
  { name := "enum_payload", pl := "PL-17", group := "enum-payload-val", kinds := [kLow], forms := [.val], shape := enumShape },
  { name := "enum_payload", pl := "PL-17", group := "enum-payload-ptr", kinds := [kLow], forms := [.ptr], shape := enumShape },
  { name := "option_some", pl := "PL-17", group := "option-some-val", kinds := [kLow], forms := [.val], shape := optionShape },
  { name := "ptr_field_assign", pl := "PL-19", group := "store", kinds := Kind.few, forms := both, shape := ptrFieldAssignShape },
  { name := "ptr_elem_assign", pl := "PL-19", group := "ptr-elem", kinds := Kind.few, forms := [.val], shape := ptrElemAssignShape },
  { name := "ptr_elem_assign", pl := "PL-19", group := "ptr-elem", kinds := [kDuo], forms := [.ptr], shape := ptrElemAssignShape },
  { name := "self_assign", pl := "PL-20", group := "self", kinds := Kind.few, forms := [.val, .as, .ptr], shape := selfAssignShape },
  { name := "self_elem_assign", pl := "PL-20", group := "self", kinds := Kind.few, forms := [.val], shape := selfElemAssignShape },
  { name := "global_init", pl := "PL-21", group := "global", kinds := Kind.all, forms := [.val], shape := globalInitShape },
  { name := "global_init", pl := "PL-21", group := "global", kinds := [kDuo], forms := [.as], shape := globalInitShape },
  { name := "global_assign", pl := "PL-21", group := "global", kinds := Kind.few, forms := [.val], shape := globalAssignShape },
  { name := "global_nested", pl := "PL-21", group := "global", kinds := [kDuo], forms := both, shape := globalNestedShape },
  { name := "global_init", pl := "PL-21", group := "global-init-ptr", kinds := [kLow], forms := [.ptr], shape := globalInitShape },
  { name := "global_assign", pl := "PL-21", group := "global-assign-ptr", kinds := [kLow], forms := [.ptr], shape := globalAssignPtrShape },
  { name := "static_init", pl := "PL-22", group := "static", kinds := Kind.all, forms := [.val], shape := staticInitShape },
  { name := "static_init", pl := "PL-22", group := "static", kinds := [kDuo], forms := [.as], shape := staticInitShape },
  { name := "static_assign", pl := "PL-22", group := "static", kinds := Kind.few, forms := [.val], shape := staticAssignShape },
  { name := "static_init", pl := "PL-22", group := "static-init-ptr", kinds := [kLow], forms := [.ptr], shape := staticInitPtrShape },
  { name := "match_same", pl := "PL-23", group := "branch", kinds := Kind.few, forms := both, shape := matchShape },
  { name := "ternary_same", pl := "PL-24", group := "branch", kinds := Kind.few, forms := both, shape := ternaryShape },
  { name := "capture", pl := "PL-25", group := "fnptr", kinds := Kind.few, forms := [.val, .as], shape := captureShape },
  { name := "forin", pl := "PL-26", group := "branch", kinds := Kind.few, forms := [.val], shape := forInShape },
  { name := "default_arg", pl := "PL-27", group := "call", kinds := Kind.few, forms := [.val], shape := defaultArgShape },
  { name := "default_call", pl := "PL-27", group := "call", kinds := Kind.few, forms := both, shape := defaultCallShape } ]

end CmVerify.Items.Cm.Conv09
