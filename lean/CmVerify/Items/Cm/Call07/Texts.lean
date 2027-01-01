import CmVerify.Items.Cm.Call07.Extras

/-!
# CM-CALL-07 の、右の値の型と演算子の全ての組

`Forms.lean` の `right_` は、右の値の型ごとに演算子を1つだけ使うので、残りの組をここで確かめる。

- `pair_` — 右の値の型ごとに、全ての演算子の二項演算と複合代入を、1つのプログラムで確かめる
- `text_` — 右の値が `string` の `+` を、使う場所を変えて確かめる（文字列の連結と同じ記号なので、連結と取り違えないことを確かめる）
-/

namespace CmVerify.Items.Cm.Call07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Operator

/-! ## 全ての組 -/

/-- 表に無い整数の型を、右の値の型にしたもの -/
def integerRights : List Right :=
  let mk (t : String) (e0 e1 : String) (v0 v1 : Int) : Right := ⟨t, t, [], [e0, e1], fun x => s!"({x} as long)", [v0, v1]⟩
  [ mk "uint" "4000000003" "9" 4000000003 9, mk "short" "-30001" "12" (-30001) 12, mk "char" "'A'" "'z'" 65 122, mk "isize" "-7000000001" "3" (-7000000001) 3,
    mk "usize" "7000000002" "6" 7000000002 6, mk "tiny" "-100" "5" (-100) 5, mk "ushort" "65001" "2" 65001 2 ]

/-- 表に無い浮動小数の型を、右の値の型にしたもの（値は `1/4` の倍数だけを使い、4倍した整数で計算する） -/
def realRights : List Right :=
  let mk (t : String) (e0 e1 : String) (v0 v1 : Int) : Right := ⟨t, t, [], [e0, e1], fun x => s!"((({x} as double) * 4.0) as long)", [v0, v1]⟩
  [mk "ufloat" "2.75" "0.5" 11 2, mk "udouble" "1099511627776.25" "6.25" 4398046511105 25]

/-- 組の検査をする右の値の型（結果のフィールドがいつも失われる4つの型は、`right_` の検査だけにする） -/
def pairRights : List Right := rights.filter (fun r => !lostRights.contains r.name) ++ integerRights ++ realRights

/-- `i` 番目の演算子の本体が返す、2つのフィールドの値（番号が結果に残るので、別の演算子の本体が呼ばれると値が変わる） -/
def pairStep (i : Nat) (v : Int × Int) (k : Int) : Int × Int := (v.1 * 3 - k, v.2 * 10 + i)

/-- 1つの型を右に取る、全ての演算子の検査（`string` の `+` は、`text_` で確かめる） -/
def pairCase (r : Right) : ExecCase :=
  let t := s!"Pair_{r.name}"
  let used := ops.zipIdx.filter fun (op, _) => !(r.name == "string" && op == .add)
  let start : Int × Int := (4000000001, 7)
  { name := s!"pair_{r.name}"
    decls := r.decls ++ [s!"struct {t} \{ long n; int c; }", s!"impl {t} \{\n" ++
      "\n".intercalate (used.map fun (op, i) => s!"    operator {t} {op.symbol}({r.ty} k) \{ return {t}\{n: self.n * 3 - {r.toLong "k"}, c: self.c * 10 + {i}}; }") ++ "\n}"]
    body := [s!"const {t} v = {t}\{n: {start.1}, c: {start.2}};", s!"{r.ty} k0 = {r.exprs[0]!};", s!"{r.ty} k1 = {r.exprs[1]!};"] ++ used.flatMap fun (op, i) =>
      [s!"{t} u{i} = v {op.symbol} k0;", s!"{t} w{i} = v;", s!"w{i} {op.symbol}= k1;", s!"println(\"{op.name} \{u{i}.n} \{u{i}.c} \{w{i}.n} \{w{i}.c}\");"]
    expect := used.map fun (op, i) =>
      let u := pairStep i start r.vals[0]!
      let w := compound (pairStep i) start r.vals[1]!
      .exact s!"{op.name} {u.1} {u.2} {w.1} {w.2}" }

def pairCases : List ExecCase := pairRights.map pairCase

/-! ## 右の値が文字列の `+` -/

/-- 文字列を右に取る `+` を持つ構造体（`n` は3倍してから長さを足し、`last` は末尾に `.` を付ける） -/
def memoDecls (iface : Bool := false) (more : String := "") : List String :=
  ["struct Memo { long n; string last; }", s!"impl Memo{if iface then " for Add" else ""} \{\n    operator Memo +(string s) \{ return Memo\{n: self.n * 3 + (s.len() as long), last: s + \".\"}; }\n{more}}"]

/-- `Memo` の `+` -/
def memoAdd (v : Int × String) (s : String) : Int × String := (v.1 * 3 + s.length, s ++ ".")

/-- `Memo` の値を出力した行 -/
def memoLine (v : Int × String) : Line := .exact s!"{v.1} {v.2}"

/-- 初めの値と、それを入れた変数の宣言 -/
def memoStart : Int × String := (5, "none")
def memoVar : String := "Memo m = Memo{n: 5, last: \"none\"};"
/-- `Memo` の変数を出力する文 -/
def putMemo (x : String) : String := s!"println(\"\{{x}.n} \{{x}.last}\");"

/-- 右の値が文字列の `+` の検査（今の `cm` では、コンパイルできないか、変数の領域の外へ書くので、検査ごとに別のプログラムにする） -/
def textCases : List ExecCase :=
  let two := memoAdd (memoAdd memoStart "ab") "c"
  [ { name := "text_literal", decls := memoDecls, body := [memoVar, "Memo u = m + \"ab\";", putMemo "u", putMemo "m"], expect := [memoLine (memoAdd memoStart "ab"), memoLine memoStart] },
    { name := "text_values", decls := memoDecls ++ ["string memo_text(int k) { return \"k{k}\"; }"]
      body := [memoVar, "string s = \"xyz\";", "Memo u = m + s;", putMemo "u", "Memo w = m + memo_text(40);", putMemo "w", "Memo x = m + (s + \"-\");", putMemo "x"]
      expect := ["xyz", "k40", "xyz-"].map fun s => memoLine (memoAdd memoStart s) },
    { name := "text_assign", decls := memoDecls, body := [memoVar, "m += \"ab\";", putMemo "m", "m += \"c\";", putMemo "m"], expect := [memoLine (memoAdd memoStart "ab"), memoLine two] },
    { name := "text_assign_places", decls := memoDecls ++ ["struct MemoBox { int id; Memo m; int tail; }"]
      body := ["MemoBox b = MemoBox{id: 1, m: Memo{n: 5, last: \"none\"}, tail: 2};", "b.m += \"ab\";", putMemo "b.m", "println(\"{b.id} {b.tail}\");", "Memo[2] ms = [Memo{n: 5, last: \"none\"}, Memo{n: 6, last: \"six\"}];", "ms[1] += \"abc\";", putMemo "ms[0]", putMemo "ms[1]",
        memoVar, "Memo* p = &m;", "*p += \"c\";", putMemo "m"]
      expect := [memoLine (memoAdd memoStart "ab"), .exact "1 2", memoLine memoStart, memoLine (memoAdd (6, "six") "abc"), memoLine (memoAdd memoStart "c")] },
    { name := "text_result_string", decls := ["struct Folder { string name; int depth; }", "impl Folder {\n    operator string +(string suffix) { return self.name + suffix; }\n}"]
      body := ["Folder home = Folder{name: \"home\", depth: 1};", "string file = home + \".txt\";", "println(file);", "println(\"{file.len()} {file == \\\"home.txt\\\"}\");"], expect := [.exact "home.txt", .exact "8 true"] },
    { name := "text_interface", decls := memoDecls true, body := [memoVar, "Memo u = m + \"ab\";", putMemo "u", "m += \"c\";", putMemo "m"], expect := [memoLine (memoAdd memoStart "ab"), memoLine (memoAdd memoStart "c")] },
    { name := "text_chain", decls := memoDecls ++ ["void show_memo(Memo v) { println(\"{v.n} {v.last}\"); }"], body := [memoVar, "Memo u = m + \"ab\" + \"c\";", putMemo "u", "show_memo(m + \"ab\");"], expect := [memoLine two, memoLine (memoAdd memoStart "ab")] },
    { name := "text_method", decls := memoDecls (more := "    Memo joined(Memo o, string s) { Memo r = o + s; r += \"c\"; return r; }\n")
      body := [memoVar, "Memo other = Memo{n: 9, last: \"nine\"};", "Memo u = m.joined(other, \"abcd\");", putMemo "u"], expect := [memoLine (memoAdd (memoAdd (9, "nine") "abcd") "c")] },
    { name := "text_small_assign", decls := ["struct Score { int n; }", "impl Score {\n    operator Score +(string s) { return Score{n: self.n * 3 + (s.len() as int)}; }\n}"]
      body := ["Score a = Score{n: 10};", "a += \"abcd\";", "println(\"{a.n}\");"], expect := [.exact "34"] } ]

/-- 文字列を右に取る `+` を定義していない構造体に、文字列を足す文は、コンパイルエラーになる -/
def textRejectCase : ExecCase := reject "undefined_add_text" ["impl Rj { operator Rj +(Rj o) { return Rj{x: self.x + o.x, y: 0}; } }"] ["string s = a + \".txt\";", "println(\"{s.len()}\");"] anyDiag

-- 表の型は全て、`right_` で確かめる20種類のうち、結果のフィールドが失われない16種類である
#guard pairRights.length == 16 && (dedup (pairRights.map (·.name))).length == 16
-- 全ての演算子の番号は、1桁である
#guard ops.length == 10

end CmVerify.Items.Cm.Call07
