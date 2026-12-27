import CmVerify.Gen.Zero.Source

/-!
# 型の一覧を使う検査の、関数の本体の部品

読んだ値を1つの文字列（`r`）へ足していき、最後に返す関数を作って、`main` から2回呼び出す検査の書き方を揃える。
-/

namespace CmVerify.Gen.Zero

open CmVerify.Spec.Zero (Value)

/-- 型のゼロ値 -/
def blank (k : Kind) : Value := CmVerify.Spec.Zero.zero k.ty

/-- `Kind.put` の文で値を書いた後の値（スライスは、要素を後ろへ足す） -/
def putAfter (k : Kind) (v : Value) : Value := match k.family, v, k.value with
  | .slice, .seq xs, .seq ys => .seq (xs ++ ys)
  | _, _, w => w

/-- 読んだ値を、結果の文字列へ足す文 -/
def note (k : Kind) (v : String := "v") : String := s!"r = r + {k.text}({v}) + \" \";"

/-- 値の表記を、空白で区切って並べる -/
def spaced (ts : List String) : String := String.join (ts.map (· ++ " "))

/-- 前後にフィールドのある構造体 -/
def holder (k : Kind) : String := s!"struct In_{k.tag} \{ tiny front; {k.type} v; tiny back; }"

/-- 要素の型の名前（`Point*[]` や `int[3][]` を、別名で書く。値を1行の文字列にする関数は仮引数の型が変わるので、関数の名前も変える） -/
def named (k : Kind) : Kind := if k.type.all Char.isAlphanum then k else { k.byName s!"T_{k.tag}" with tag := s!"named_{k.tag}" }

/-- 文字列を返す関数を、2回呼び出す検査（`body` は、結果の文字列 `r` へ、読んだ値を足す） -/
def twice (name : String) (decls body : List String) (expect : String) (what : String) : ExecCase :=
  { name, decls := [dirty] ++ decls ++ [fn s!"string {name}()" (["string r = \"\";"] ++ body ++ ["return r;"])]
    body := ["dirty(5);", s!"println({name}());", s!"println({name}());"]
    expect := [.exact expect s!"1回目の呼び出しで、{what}", .exact expect s!"2回目の呼び出しで、{what}"] }

-- 値を書いた後の値は、代入では新しい値、スライスでは要素を足した値になる
#guard render (putAfter (kind "int") (blank (kind "int"))) == "-2147483647"
#guard render (putAfter (kind "ints") (kind "ints").value) == "<-70001 12 -70001 12>"
#guard (twice "t" [] ["r = r + \"x\";"] "x" "値").expect.length == 2

end CmVerify.Gen.Zero
