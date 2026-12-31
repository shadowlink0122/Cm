import CmVerify.Items.Cm.Flow03.Names

/-!
# CM-FLOW-03 の、判別する文字列の出どころ

`text_from_<出どころ>` は、同じ `switch` で、文字列の値の型の書き方と、値を読む式を変える。

文字列の `switch` は、判別式の型を見て、文字列の比較を並べる形になる。
値が文字列になる型と式の全てで、内容の同じ `case` が選ばれることを確かめる。

根拠は、`docs/tutorials/ja/basics/control-flow.md` の「switch文」（判別式には文字列も使え、内容で比べる）と、次の文書である。

- `docs/tutorials/ja/types/typedef.md`（別名は元の型と同じで、文字列のリテラル型は `string` として扱う）
- `docs/tutorials/ja/types/generics.md`（型パラメータは、型引数に置き換わる）
-/

namespace CmVerify.Items.Cm.Flow03

/-- 判別する文字列の出どころ。関数の仮引数、判別の前に置く文、判別式、呼び出しの実引数（`#V` は文字列リテラル） -/
structure TextSource where
  name : String
  decls : List String := []
  /-- 関数名の前に書く型パラメータの並び -/
  generic : String := ""
  params : String := "string s"
  before : List String := []
  value : String := "s"
  arg : String := "#V"

def textSources : List TextSource := [
  { name := "param" },
  { name := "alias", decls := ["typedef TfName = string;"], params := "TfName s" },
  { name := "literals", decls := ["typedef TfWord = \"alpha\" | \"beta\" | \"gamma\";"], params := "TfWord s" },
  { name := "literals_cast", decls := ["typedef TfWord = \"alpha\" | \"beta\" | \"gamma\";"], params := "TfWord s", value := "s as string" },
  { name := "cstring", params := "cstring s" },
  { name := "generic", generic := "<T> ", params := "T s" },
  { name := "field", decls := ["struct TfBox { int k; string item; }"], params := "TfBox b", value := "b.item", arg := "TfBox{k: 1, item: #V}" },
  { name := "generic_field", decls := ["struct TfCell<T> { int k; T item; }"], params := "TfCell<string> b", value := "b.item", arg := "TfCell<string>{k: 1, item: #V}" },
  { name := "element", before := ["string[2] a = [\"-\", s];"], value := "a[1]" },
  { name := "slice_element", before := ["string[] a = [\"-\"];", "a.push(s);"], value := "a[1]" },
  { name := "pointer", before := ["string* p = &s;"], value := "*p" },
  { name := "result", decls := ["string tf_same(string s) { return s; }"], value := "tf_same(s)" },
  { name := "generic_result", decls := ["<T> T tf_give(T x) { return x; }"], value := "tf_give(s)" },
  { name := "joined", before := ["string none = \"\";"], value := "s + none" },
  { name := "substring", value := "s.substring(0, s.len())" },
  { name := "ternary", before := ["bool yes = s.len() > 0;"], value := "yes ? s : \"-\"" },
  { name := "global", decls := ["string tf_global = \"-\";"], before := ["tf_global = s;"], value := "tf_global" },
  { name := "static", before := ["static string kept = \"-\";", "kept = s;"], value := "kept" } ]

def TextSource.case (t : TextSource) : ExecCase :=
  let fn := s!"text_from_{t.name}"
  let words := [("alpha", 101), ("beta", 102), ("gamma", 100)]
  { name := fn
    decls := t.decls ++ ["\n".intercalate ([s!"{t.generic}int {fn}({t.params}) \{"] ++ (t.before ++ [s!"switch ({t.value}) \{", "    case(\"alpha\") { return 101; }", "    case(\"beta\") { return 102; }", "    else { return 100; }", "}", "return 99;"]).map ("    " ++ ·) ++ ["}"])]
    body := words.zipIdx.flatMap fun ((w, _), i) => [s!"int r{i} = {fn}({t.arg.replace "#V" (quote w)});", s!"println(\"\{r{i}}\");"]
    expect := words.map fun (w, n) => .exact (toString n) s!"`{w}` を判別した結果" }

def textFromCases : List ExecCase := textSources.map (·.case)

/-- 今の `cm` で、同じプログラムの他の検査を巻き込む（コンパイルできない）検査 -/
def textFromAlone (c : ExecCase) : Bool := ["cstring", "generic", "literals"].any fun n => c.name == s!"text_from_{n}"

#guard (textFromCases.filter textFromAlone).length == 3

end CmVerify.Items.Cm.Flow03
