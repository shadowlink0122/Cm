import CmVerify.Items.Cm.Call09.Base

/-!
# CM-CALL-09: デフォルト引数の値に書いた名前の検査

デフォルト引数の値の式に書いた名前は、関数を宣言した場所から探す。
呼び出した側に同じ名前の変数があっても、その変数に置き換わらないことを確かめる。

- `default_hidden_`: 呼び出した側にある、グローバル変数と同じ名前の変数の種類を変える
- `default_form_`: デフォルト引数の値の式と、関数の種類を変える
- `default_space_`: 名前空間の中で宣言した関数とメソッドのデフォルト引数と、名前空間の中からの呼び出し

宣言した場所の変数は `70007`、呼び出した側の変数は `80009` を基本にして、取り違えると出力が変わるようにしてある。
-/

namespace CmVerify.Items.Cm.Call09

open CmVerify.Gen

/-- デフォルト引数の値 `value` を持つ関数（`i` は、名前の末尾） -/
def plain (i value : String) : String := s!"int plain{i}(int v, int w = {value}) \{ return v * 100000 + w; }"

/-- 仮引数 `param` を持ち、実引数を省いて `callee` を呼ぶ関数 -/
def run (i param : String) (callee : String := "plain" ++ i) : String := s!"int run{i}({param}) \{ return {callee}(1); }"

/-- デフォルト引数の値 `value` を持つメソッドの、構造体と実装 -/
def tool (i value : String) : List String := [s!"struct Tool{i} \{ int k; }", s!"impl Tool{i} \{ int take(int v, int w = {value}) \{ return v * 100000 + w; } }"]

/-- 呼び出した側にある、同じ名前の変数の種類を変える検査 -/
def hiddenCases : List ExecCase :=
  let make := fun (name i : String) (decls body expect : List String) =>
    ({ name := "default_hidden_" ++ name, decls := [s!"int base{i} = 70007;", plain i ("base" ++ i)] ++ decls, body, expect := lines expect } : ExecCase)
  let looped := fun (i : String) => ["    int a = plain" ++ i ++ "(1);", "    " ++ say "{a}", "}"]
  [ (let i := "_t01"; make "parameter" i [run i ("int base" ++ i)] [s!"int a = plain{i}(2);", s!"int b = run{i}(80009);", say "{a} {b}"] ["270007 170007"]),
    (let i := "_t02"; make "local" i [] [s!"int a = plain{i}(1);", s!"int base{i} = 80009;", s!"int b = plain{i}(2);", say ("{a} {b} " ++ hole ("base" ++ i))] ["170007 270007 80009"]),
    (let i := "_t03"; make "loop" i [] ([s!"for (int base{i} = 80009; base{i} < 80011; base{i}++) \{"] ++ looped i) ["170007", "170007"]),
    (let i := "_t04"; make "for_in" i [] (["int[] xs = [80009, 80010];", s!"for (int base{i} in xs) \{"] ++ looped i) ["170007", "170007"]),
    (let i := "_t05"; make "match" i [s!"enum Form{i} \{ Dot(int), Gone }"]
      [s!"Form{i} f = Form{i}::Dot(80009);", "match (f) {", s!"    Form{i}::Dot(base{i}) => \{ int a = plain{i}(1); {say ("{a} " ++ hole ("base" ++ i))} },", s!"    Form{i}::Gone => \{ {say "gone"} }", "}"] ["170007 80009"]),
    (let i := "_t06"; make "static" i [] [s!"static int base{i} = 80009;", s!"int a = plain{i}(1);", say ("{a} " ++ hole ("base" ++ i))] ["170007 80009"]),
    -- 呼び出した側の変数の型が、仮引数の型と違う
    (let i := "_t07"; make "type" i [run i ("long base" ++ i)] [s!"int a = run{i}(5000000000);", say "{a}"] ["170007"]),
    -- 文字列の補間の中の呼び出し
    (let i := "_t08"; make "interpolation" i [] [s!"int base{i} = 80009;", say (hole s!"plain{i}(1)" ++ " " ++ hole ("base" ++ i))] ["170007 80009"]) ]

/-- デフォルト引数の値の式と、関数の種類を変える検査（呼び出した側の仮引数が、グローバル変数と同じ名前である） -/
def shapeCases : List ExecCase :=
  let make := fun (name : String) (decls body : List String) (expect : String) => ({ name := "default_form_" ++ name, decls, body, expect := lines [expect] } : ExecCase)
  let called := fun (i : String) => [s!"int a = run{i}(80009);", say "{a}"]
  [ (let i := "_t11"; make "expression" [s!"int base{i} = 70007;", s!"int twice{i}(int n) \{ return n * 2; }", plain i s!"twice{i}(base{i}) + 1", run i ("int base" ++ i)] (called i) "240015"),
    (let i := "_t12"; make "constant" [s!"const int BASE{i} = 70007;", plain i ("BASE" ++ i), run i ("int BASE" ++ i)] (called i) "170007"),
    (let i := "_t13"; make "element" [s!"int[2] row{i} = [5, 70007];", plain i s!"row{i}[1]", run i ("int[2] row" ++ i)] ["int[2] mine = [6, 80009];", s!"int a = run{i}(mine);", say "{a}"] "170007"),
    (let i := "_t14"; make "field" [s!"struct Conf{i} \{ int k; }", s!"Conf{i} conf{i} = Conf{i}\{k: 70007};", plain i s!"conf{i}.k", run i s!"Conf{i} conf{i}"] [s!"Conf{i} mine = Conf{i}\{k: 80009};", s!"int a = run{i}(mine);", say "{a}"] "170007"),
    -- デフォルト引数の値が、デフォルト引数を省いた呼び出しである
    (let i := "_t15"; make "nested" [s!"int base{i} = 70007;", s!"int inner{i}(int w = base{i}) \{ return w; }", plain i s!"inner{i}()", run i ("int base" ++ i)] (called i) "170007"),
    (let i := "_t16"; make "method" ([s!"int base{i} = 70007;"] ++ tool i ("base" ++ i) ++ [run i s!"Tool{i} t, int base{i}" "t.take"]) [s!"Tool{i} t = Tool{i}\{k: 1};", s!"int a = run{i}(t, 80009);", say "{a}"] "170007"),
    (let i := "_t17"; make "generic" [s!"int base{i} = 70007;", s!"<T> int plain{i}(T v, int w = base{i}) \{ T x = v; return w; }", s!"int run{i}(int base{i}) \{ return plain{i}(\"a\") + plain{i}(5000000000); }"] (called i) "140014"),
    -- 変換と、文字列の補間の中の名前
    (let i := "_t18"; make "cast" [s!"int base{i} = 70007;", s!"long plain{i}(int v, long w = base{i} as long) \{ return (v as long) * 100000 + w; }", s!"long run{i}(int base{i}) \{ return plain{i}(1); }"] [s!"long a = run{i}(80009);", say "{a}"] "170007"),
    (let i := "_t19"; make "text" [s!"int base{i} = 70007;", s!"string plain{i}(int v, string w = \"<\{base{i}}>\") \{ return w; }", s!"string run{i}(int base{i}) \{ return plain{i}(1); }"] [s!"string a = run{i}(80009);", say "{a}"] "<70007>"),
    -- 変数のアドレス（呼び出した側の変数を指すと、書き込みがその変数へ届く）
    (let i := "_t1a"; make "address" [s!"int base{i} = 70007;", s!"void bump{i}(int v, int* p = &base{i}) \{ *p = *p + v; }", s!"int run{i}(int base{i}) \{ bump{i}(1); return base{i}; }"] [s!"int a = run{i}(80009);", say ("{a} " ++ hole ("base" ++ i))] "80009 70008"),
    -- 関数の名前と、関数の呼び出し（呼び出した側に、同じ名前の関数ポインタがある）
    (let i := "_t1b"; make "function" [s!"int twice{i}(int n) \{ return n * 2; }", s!"int thrice{i}(int n) \{ return n * 3; }", s!"int apply{i}(int v, int*(int) f = twice{i}) \{ return f(v); }", s!"int run{i}(int*(int) twice{i}) \{ return apply{i}(10); }"] [s!"int a = run{i}(thrice{i});", say "{a}"] "20"),
    (let i := "_t1c"; make "called" [s!"int base{i}() \{ return 70007; }", s!"int other{i}() \{ return 80009; }", plain i s!"base{i}()", run i s!"int*() base{i}"] [s!"int a = run{i}(other{i});", say "{a}"] "170007") ]

/-- 名前空間の中で宣言した関数とメソッドと、名前空間の中からの呼び出しの検査 -/
def spaceCases : List ExecCase :=
  let make := fun (name : String) (decls body : List String) (expect : String) => ({ name := "default_space_" ++ name, decls, body, expect := lines [expect] } : ExecCase)
  let taken := fun (i : String) => [s!"one{i}::Tool{i} t = one{i}::Tool{i}\{k: 1};", "int a = t.take(1);", say "{a}"]
  [ (let i := "_t21"; make "function" [s!"int base{i} = 5;", block ("namespace one" ++ i) [s!"int base{i} = 70007;", plain i ("base" ++ i)], run i ("int base" ++ i) s!"one{i}::plain{i}"]
      [s!"int a = one{i}::plain{i}(2);", s!"int b = run{i}(80009);", say "{a} {b}"] "270007 170007"),
    (let i := "_t22"; make "caller" [s!"int base{i} = 70007;", plain i ("base" ++ i), block ("namespace one" ++ i) [s!"int base{i} = 80009;", run i ""]] [s!"int a = one{i}::run{i}();", say ("{a} " ++ hole s!"one{i}::base{i}")] "170007 80009"),
    (let i := "_t23"; make "two" [block ("namespace one" ++ i) [s!"int base{i} = 70007;", plain i ("base" ++ i)], block ("namespace two" ++ i) [s!"int base{i} = 80009;", run i ("int base" ++ i) s!"one{i}::plain{i}", s!"int other{i}() \{ return one{i}::plain{i}(2); }"]]
      [s!"int a = two{i}::run{i}(5);", s!"int b = two{i}::other{i}();", say "{a} {b}"] "170007 270007"),
    -- 名前空間の関数が、名前空間の外の変数を使う
    (let i := "_t27"; make "outer" [s!"int base{i} = 70007;", block ("namespace one" ++ i) [plain i ("base" ++ i)], run i ("int base" ++ i) s!"one{i}::plain{i}"] [s!"int a = run{i}(80009);", s!"int b = one{i}::plain{i}(2);", say "{a} {b}"] "170007 270007"),
    (let i := "_t24"; make "method" [block ("namespace one" ++ i) ([s!"int base{i} = 70007;"] ++ tool i ("base" ++ i))] (taken i) "170007"),
    -- トップレベルに、同じ名前の変数がある
    (let i := "_t25"; make "method_top" [s!"int base{i} = 5;", block ("namespace one" ++ i) ([s!"int base{i} = 70007;"] ++ tool i ("base" ++ i))] (taken i) "170007"),
    -- デフォルト引数の値が、同じ名前空間の関数の呼び出しである
    (let i := "_t26"; make "method_call" [block ("namespace one" ++ i) ([s!"int helper{i}() \{ return 70007; }"] ++ tool i s!"helper{i}()")] (taken i) "170007") ]

def defaultCases : List ExecCase := hiddenCases ++ shapeCases ++ spaceCases

end CmVerify.Items.Cm.Call09
