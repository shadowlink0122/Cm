import CmVerify.Gen.Basic
import CmVerify.Gen.Lines
import CmVerify.Items.Cm.Diag01Undefined.Places

/-!
# CM-DIAG-01 のうち、宣言していない名前を、式を書く全ての場所で拒否する検査

- `reject_undefined_<場所>_<名前の種類>`: 宣言していない変数、関数、フィールド、メソッド、バリアント、型、名前空間の名前を書いたもの（診断が、名前を書いた行を指すことも確かめる）
- `accept_undefined_<場所>`: 同じ場所に、宣言した関数の呼び出しを書いたもの

呼ばれない関数と、型引数が決まらないジェネリック関数の本体、実行されない文の中でも、名前は宣言が要る。
-/

namespace CmVerify.Items.Cm.Diag01Undefined

open CmVerify.Gen CmVerify.Gen.Lines

def shared : List String := [
  "struct Pin { int n; }", "enum Hue { Red, Blue }", "enum Opt { None, Some(int) }",
  "impl Pin {\n    int size() { return self.n; }\n    int add(int k) { return self.n + k; }\n    static int zero() { return 0; }\n    static int keep(int k) { return k; }\n}",
  "Pin g_pin = Pin{n: 3};", "int one() { return 1; }", "int one_more(int k) { return k + 1; }", "int sum(int a, int b) { return a + b; }", "<T> T same(T a) { return a; }"]

def undefinedCase (p : Place) (name e : String) (expect : List Line) : ExecCase :=
  let put (s : String) := (s.replace "#E" e).replace "#N" p.name
  { name, decls := shared ++ p.decls.map put, body := p.body.map put ++ ["println(\"made\");"], expect }

def accepted : List ExecCase := places.map fun p => undefinedCase p s!"accept_undefined_{p.name}" "one()" ((p.out ++ ["made"] ++ p.after).map (Line.exact · "最後まで実行した"))

def refused : List ExecCase := places.flatMap fun p => wrongs.map fun (tag, e) =>
  let c := undefinedCase p s!"reject_undefined_{p.name}_{tag}" e []
  pointing c.name c (lineOf c fun l => contains l "nope" || contains l "Nope")

def batches (_ : Level) (_ : Nat) : List Batch :=
  (List.range ((accepted.length + 29) / 30)).map (fun i => { name := s!"undefined-{i + 1}", cases := (accepted.drop (i * 30)).take 30 }) ++
  [{ name := "undefined-refused", cases := refused }]

def item : Item :=
  { id := "CM-DIAG-01"
    minCases := 935
    exec := batches }

-- 最低の組み合わせの数は、検査の数と同じである
#guard accepted.length + refused.length == item.minCases
-- 検査の名前は重ならない
#guard (dedup ((accepted ++ refused).map (·.name))).length == item.minCases
-- 宣言していない名前は、どのプログラムでも1行にだけ書いてある
#guard refused.all fun c => ((programLines c).filter fun l => contains l "nope" || contains l "Nope").length == 1

end CmVerify.Items.Cm.Diag01Undefined
