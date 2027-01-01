import CmVerify.Items.Cm.Call10.Styles

/-!
# CM-CALL-10: 取り込んだモジュールの中の取り込みの検査

`shop` を取り込んで使うモジュール `mid` を、取り込む側のプログラムが、さらに取り込む。
`mid` の中の名前の解決は、`mid` を誰がどう取り込んだかに影響されないことを、次の組で確かめる。

- `shop` の取り込み方 — `Styles.lean` の6つ
- `mid` の取り込み方 — `outers` の6つ
- `shop` の物の使い方 — `Styles.lean` の `useRows`（1段の取り込みでもコンパイルできない `brokenUse` は除く）
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify CmVerify.Gen

/-- `mid` の取り込み方 -/
structure Outer where
  tag : String
  /-- `import` の右側（引数は、使う関数の名前） -/
  imp : String → String
  /-- 関数の呼び方 -/
  call : String → String

def outers : List Outer := [
  { tag := "whole", imp := fun _ => "./mid", call := ("mid::" ++ ·) },
  { tag := "plain", imp := fun _ => "./mid", call := id },
  { tag := "alias", imp := fun _ => "./mid as m", call := ("m::" ++ ·) },
  { tag := "star", imp := fun _ => "./mid::*", call := id },
  { tag := "select", imp := fun f => "./mid::{" ++ f ++ "}", call := id },
  { tag := "rename", imp := fun f => "./mid::{" ++ f ++ " as " ++ f ++ "_r}", call := (· ++ "_r") } ]

/-- `mid` の、使った結果を文字列で返す関数の名前 -/
def shows (u : Use) : String := "show_" ++ u.name

/-- `shop` の物を使った結果を返す関数（文の `@@` と `@` は、`useCase` と同じように置き換える） -/
def showFunc (s : Style) (u : Use) : List String :=
  let put := fun (t : String) => (t.replace "@@" u.name).replace "@" s.pre
  u.decls.map put ++ ["export string " ++ shows u ++ "() {"] ++ (u.body.map fun l => "    " ++ put l) ++ ["    return \"" ++ put u.text ++ "\";", "}"]

/-- `shop` を取り込んで使うモジュール -/
def mid (s : Style) (us : List Use) : List String :=
  (s.imports (dedup (us.flatMap (·.uses)))).map (s!"import {·};") ++ us.flatMap (showFunc s)

def innerCase (s : Style) (o : Outer) (u : Use) : ExecCase :=
  { name := s!"inner_{s.tag}_{o.tag}_{u.name}", imports := [o.imp (shows u)], body := [say (hole (o.call (shows u) ++ "()"))], expect := lines [u.expect] }

/-- `shop` の公開した関数 -/
def functions : List String := ["total", "tick", "make_item", "make_box", "code", "tone_value", "num_value", "ask", "pick", "apply", "with_default", "plus_one", "read_gauge"]

/-- 今の `cm` でコンパイルできない組（`mid` に別名を付けるか、関数の名前を変えて取り込むと、`mid` が `::*` で取り込んだ関数が見つからない） -/
def brokenInner (s : Style) (o : Outer) (u : Use) : Bool := s.tag == "star" && ["alias", "rename"].contains o.tag && u.uses.any functions.contains

/-- 取り込み方の組ごとに1つのプログラムにする（今の `cm` でコンパイルできないものは、1つずつ別のプログラムにする） -/
def innerBatches : List Batch := styles.flatMap fun s => outers.flatMap fun o =>
  let batch := fun (name : String) (us : List Use) => ({ name, modules := [("shop.cm", source shop), ("mid.cm", source (mid s us))], cases := us.map (innerCase s o) } : Batch)
  let us := useRows.filter (!brokenUse s ·)
  batch s!"inner-{s.tag}-{o.tag}" (us.filter (!brokenInner s o ·)) :: (us.filter (brokenInner s o)).map fun u => batch s!"inner-{s.tag}-{o.tag}-{u.name.replace "_" "-"}" [u]

-- `functions` は、`shop` の公開した関数の全てである
#guard (shop.filter fun l => l.startsWith "export " && Str.hasSub l "(" && Str.hasSub l "{" && !["export enum", "export interface"].any (l.startsWith ·)).length == functions.length
#guard functions.all fun f => shop.any fun l => l.startsWith "export " && Str.hasSub l s!" {f}("

end CmVerify.Items.Cm.Call10
