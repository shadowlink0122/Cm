import CmVerify.Gen.Basic
import CmVerify.Gen.Lines
import CmVerify.Items.Cm.Diag01Types.Places

/-!
# CM-DIAG-01 のうち、型の名前の誤りを、型を書く全ての場所で拒否する検査

宣言していない型の名前と、数の合わない型引数を、型を書ける場所ごとに1か所だけ書き、コンパイルエラーになることを確かめる。

- `reject_type_<場所>_<誤り>`: 誤った型を書いたもの（宣言していない名前と、その名前の型引数では、診断が指す行も確かめる）
- `accept_type_<場所>_<型>`: 同じ場所に、正しい型を書いたもの

根拠は `docs/architecture/generics/instantiation-diagnostics.md` の「概要」と「型の妥当性検査での個数・存在の検証」（型引数の個数の不一致と、存在しない型引数は、型検査で診断付きのエラーにする。入れ子の型引数の中の名前も検出する）である。
-/

namespace CmVerify.Items.Cm.Diag01Types

open CmVerify.Gen CmVerify.Gen.Lines

def shared : List String := ["struct Pair<T, U> { T first; U second; }", "struct Spot { int x; }"]

def typeCase (p : Place) (kind : String) (t : Written) (ending : Ending) (expect : List Line) : ExecCase :=
  let put (s : String) := (s.replace "@" t.2).replace "#N" s!"{p.name}_{t.1}"
  { name := s!"{kind}_{p.name}_{t.1}", decls := shared ++ p.decls.map put, body := p.body.map put ++ ["println(\"made\");"], expect, ending }

def accepted : List ExecCase := places.flatMap fun p => p.rights.map (typeCase p "accept_type" · .normal [.exact "made" "最後まで実行した"])

def refused : List ExecCase := places.flatMap fun p => p.wrongs.map fun t =>
  let c := typeCase p "reject_type" t (.reject refusedAnywhere) []
  if t.1 == "unknown" || t.1 == "unknown_argument" then pointing c.name c (lineOf c (contains · "Nope")) else c

def batches (_ : Level) (_ : Nat) : List Batch :=
  (List.range ((accepted.length + 29) / 30)).map (fun i => { name := s!"types-{i + 1}", cases := (accepted.drop (i * 30)).take 30 }) ++
  [{ name := "types-refused", cases := refused }]

def item : Item :=
  { id := "CM-DIAG-01"
    minCases := 615
    exec := batches }

-- 最低の組み合わせの数は、検査の数と同じである
#guard accepted.length + refused.length == item.minCases
-- 検査の名前は重ならない
#guard (dedup ((accepted ++ refused).map (·.name))).length == item.minCases
-- 誤った型は、どのプログラムでも1行にだけ書いてある
#guard refused.all fun c => ((programLines c).filter fun l => ["Nope", "Pair<int>", "Pair<int, int, int>", "Spot<int>"].any (contains l)).length == 1

end CmVerify.Items.Cm.Diag01Types
