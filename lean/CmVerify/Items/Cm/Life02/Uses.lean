import CmVerify.Items.Cm.Life02.Loops

/-!
# CM-LIFE-02 のうち、宣言する場所と使い方

ループを置く場所（メソッド、ジェネリック関数、ラムダなど）と、反復ごとの変数の使い方（外側のスライスへ入れる、アドレスを取る、フィールドを省いた構造体リテラルなど）を変えて、代表の型で確かめる。
-/

namespace CmVerify.Items.Cm.Life02

open CmVerify.Gen
open CmVerify.Gen.Zero
open CmVerify.Spec.Zero (Value)
open CmVerify.Spec.Iteration (Step loop)

/-- 3回の `for` で、本体を囲む -/
def three (body : List String) : List String := forLoop "int i = 0; i < 3; i++" body

/-- 初期化子の無い宣言で始まり、読んでから値を書く本体の、読む値の並び -/
def zeroThenGiven (k : Kind) (n : Nat := 3) : String := spaced ((List.replicate n [k.zero, render (putAfter k (blank k))]).flatten)

/-- 変数 `v` を読んでから、値を書いて読む文 -/
def readPutRead (k : Kind) : List String := [note k] ++ k.put ++ [note k]

/-- ループを置く場所を変えたもの -/
def placeCases : List ExecCase := (mainKinds.flatMap fun k => [
  -- メソッドの中のループ
  { name := s!"method_{k.tag}"
    decls := [dirty] ++ k.helpers ++ [s!"struct M_{k.tag} \{ int n; }", fn s!"impl M_{k.tag}" (["string run() {"] ++
      inner (["string r = \"\";"] ++ forLoop "int i = 0; i < self.n; i++" ([s!"{k.type} v;"] ++ readPutRead k) ++ ["return r;"]) ++ ["}"])]
    body := ["dirty(5);", s!"M_{k.tag} m = M_{k.tag} \{ n: 3 };", "println(m.run());", "println(m.run());"]
    expect := ["1回目", "2回目"].map fun t => .exact (zeroThenGiven k) s!"{t}の呼び出しで、反復ごとに読んだ値" },
  -- 前のループと、同じ名前の変数を宣言した次のループ
  looped s!"again_{k.tag}" k.helpers (forLoop "int i = 0; i < 2; i++" ([s!"{k.type} v;"] ++ k.put ++ [note k]) ++ forLoop "int i = 0; i < 2; i++" ([s!"{k.type} v;"] ++ readPutRead k))
    (spaced ([render (putAfter k (blank k)), render (putAfter k (blank k))]) ++ zeroThenGiven k 2),
  -- 外側と内側の本体の、両方の宣言
  looped s!"layers_{k.tag}" k.helpers (forLoop "int i = 0; i < 2; i++" ([s!"{k.type} v;", note k] ++ forLoop "int j = 0; j < 2; j++" ([s!"{k.type} w;", note k "w"] ++ k.put "w") ++ k.put ++ [note k]))
    (spaced ((List.replicate 2 [k.zero, k.zero, k.zero, render (putAfter k (blank k))]).flatten)) ]) ++
  -- ジェネリック関数の中のループの `T z;`（前の反復で、引数の値を入れる。固定長配列は、`T` へ渡した値が壊れるので外す）
  (mainKinds.filter fun k => k.family == .slice || !k.type.contains '[').map fun k =>
    looped s!"generic_{k.tag}" (k.helpers ++ ["<T> T last_blank(T given, int n) {\n    T out = given;\n    for (int i = 0; i < n; i++) {\n        T z;\n        out = z;\n        z = given;\n    }\n    return out;\n}"])
      ([s!"{k.type} given = {k.source};"] ++ (List.range 4).flatMap fun n => [s!"{k.type} g{n} = last_blank(given, {n});", note k s!"g{n}"])
      (spaced [k.given, k.zero, k.zero, k.zero]) "0回から3回の反復の、最後に宣言した変数の値"

/-- ラムダの中のループ（ラムダの本体から関数を呼び出さずに、値を返す） -/
def lambdaCases : List ExecCase := (mainKinds.filter fun k => k.type.all Char.isAlphanum && k.family != .slice).map fun k =>
  looped s!"lambda_{k.tag}" k.helpers [
    s!"const {k.type}*(int) f = (int n) => \{ {k.type} out = {k.source}; for (int i = 0; i < n; i++) \{ {k.type} v; out = v; v = {k.source}; } return out; };",
    s!"{k.type} got = f(3);", note k "got"] (spaced [k.zero]) "最後の反復で宣言した変数の値"

/-- 反復ごとの変数の使い方を変えたもの -/
def useCases : List ExecCase := (mainKinds.flatMap fun k =>
  let e := named k
  let slice := k.family == .slice
  let setBlank := if slice then [] else [s!"{k.type} blank;"]
  let write := fun (v : String) => if slice then [s!"{v}.push({k.elements.headD ""});"] else [s!"{v} = blank;"]
  let readAll := ["for (int j = 0; j < keep.len(); j++) {", s!"    {k.type} got = keep[j];", s!"    {note k "got"}", "}"]
  [ -- 反復ごとの変数を、外側のスライスへ入れる（真ん中の反復でだけ、入れる前に値を変える）
    looped s!"keep_{k.tag}" e.helpers (setBlank ++ [s!"{e.type}[] keep;"] ++ three ([s!"{k.type} v = {k.source};", "if (i == 1) {"] ++ inner (write "v") ++ ["}", "keep.push(v);"]) ++ readAll)
      (let changed := match slice, k.value with
        | true, .seq (x :: xs) => render (.seq (x :: xs ++ [x]))
        | _, _ => k.zero
      spaced [k.given, changed, k.given]) "外側のスライスの要素",
    -- 外側のスライスへ入れた後に、変数の値を変える
    looped s!"keep_after_{k.tag}" e.helpers (setBlank ++ [s!"{e.type}[] keep;"] ++ three ([s!"{k.type} v = {k.source};", "keep.push(v);"] ++ write "v") ++ readAll)
      (spaced [k.given, k.given, k.given]) "外側のスライスの要素",
    -- ポインタ越しに読み書きする
    looped s!"address_{k.tag}" (e.helpers ++ [fn s!"void put_{k.tag}({e.type}* p)" [s!"*p = {k.source};"]])
      (three [s!"{e.type} v;", s!"{e.type}* p = &v;", note k "*p", s!"put_{k.tag}(p);", note k "*p"])
      (spaced ((List.replicate 3 [k.zero, k.given]).flatten)),
    -- 構造体リテラルで省いたフィールド
    looped s!"omitted_{k.tag}" (k.helpers ++ [holder k]) (three ([s!"In_{k.tag} h = In_{k.tag} \{ front: 1, back: 2 };", note k "h.v"] ++ k.put "h.v" ++ [note k "h.v"]))
      (zeroThenGiven k),
    -- 関数の戻り値で初期化する
    looped s!"made_{k.tag}" (k.helpers ++ [fn s!"{k.type} make_{k.tag}(int n)" ([s!"{k.type} out;", "if (n % 2 == 0) {", "    return out;", "}", s!"{k.type} full = {k.source};", "return full;"])])
      (setBlank ++ three ([s!"{k.type} v = make_{k.tag}(i);", note k] ++ write "v"))
      (spaced [k.zero, k.given, k.zero]) ]) ++
  -- 次の2つは、値を複製する型だけで確かめる（スライスの代入が、内容を共有するか複製するかを定めた文書は無い）
  (noSlices mainKinds).flatMap fun k =>
    let e := named k
    [ -- ループの外の変数を複製して初期化する
      looped s!"copied_{k.tag}" k.helpers ([s!"{k.type} blank;", s!"{k.type} origin = {k.source};"] ++ three [s!"{k.type} v = origin;", note k, "v = blank;"] ++ [note k "origin"])
        (spaced [k.given, k.given, k.given, k.given]),
      -- `for-in` の変数（反復ごとに要素の値で始まり、書いても元のスライスは変わらない）
      looped s!"loop_variable_{k.tag}" e.helpers ([s!"{k.type} blank;", s!"{k.type} full = {k.source};", s!"{e.type}[] many;", "many.push(full);", "many.push(blank);", "many.push(full);",
          s!"for ({e.type} v in many) \{", s!"    {note k}", "    v = blank;", s!"    {note k}", "}", s!"for ({e.type} v in many) \{", s!"    {note k}", "}"])
        (spaced [k.given, k.zero, k.zero, k.zero, k.given, k.zero, k.given, k.zero, k.given]) "1回目のループの変数の値と、元のスライスの要素" ]

end CmVerify.Items.Cm.Life02
