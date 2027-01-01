import CmVerify.Gen.Lines

/-!
# CM-DIAG-01 の誤った使い方の検査のうち、組み込みメソッドの実引数

- `accept_method_<受け手>_<メソッド>`: 文書のメソッドの表のとおりに呼ぶ（結果の値も確かめる）
- `reject_method_<受け手>_<メソッド>_<誤り>`: 実引数の個数か型を、1か所だけ誤る
- `reject_method_<受け手>_<名前>_unknown`: その型の表に無い名前のメソッドを呼ぶ
- `reject_method_<受け手>_<メソッド>_element`: 要素の型が対応していない高階関数（`docs/tutorials/ja/basics/arrays.md` の「高階関数」）

実引数の型は、ユーザーの関数の実引数と同じ規則（`docs/design/CANONICAL_SPEC.md` の10.3節）で照合する。
-/

namespace CmVerify.Items.Cm.Diag01Misuse

open CmVerify.Gen.Lines

/-- 実引数の種類 -/
inductive Arg
  | int (v : String)   -- 位置、回数、整数の要素
  | text (v : String)  -- 文字列
  | test               -- 要素を受け取り、`bool` を返す関数
  | change             -- 要素を受け取り、整数を返す関数
  | each               -- 要素を受け取り、値を返さない関数
  | join               -- 途中の値と要素を受け取り、途中の値を返す関数
  | order              -- 2つの要素を比べて、整数を返す関数

def Arg.shown : Arg → String
  | .int v => v
  | .text v => v
  | .test => "(int v) => v > 1"
  | .change => "(int v) => v + 1"
  | .each => "(int v) => { println(\"{v}\"); }"
  | .join => "(int a, int v) => a + v"
  | .order => "(int a, int b) => a - b"

/-- 種類の合わない実引数 -/
def Arg.wrong : Arg → List (String × String)
  | .int _ => [("text", "\"q\""), ("bool", "true"), ("struct", "z"), ("null", "null")]
  | .text _ => [("number", "1"), ("bool", "true"), ("struct", "z")]
  | .test => values ++ [("params", "(int v, int w) => v > w"), ("param_type", "(Spot v) => v.x > 1"), ("result", "(int v) => \"t\"")]
  | .change => values ++ [("params", "(int v, int w) => v + w"), ("param_type", "(Spot v) => v.x")]
  | .each => values ++ [("params", "(int v, int w) => { println(\"{v} {w}\"); }"), ("param_type", "(Spot v) => { println(\"{v.x}\"); }")]
  | .join => values ++ [("params", "(int a, int v, int w) => a + v + w"), ("param_type", "(Spot a, Spot v) => a")]
  | .order => values ++ [("params", "(int a, int b, int c) => a - b"), ("param_type", "(Spot a, Spot b) => a.x - b.x"), ("result", "(int a, int b) => \"t\"")]
where values := [("number", "1"), ("text", "\"q\""), ("struct", "z")]

structure Method where
  name : String
  args : List Arg := []
  /-- 結果を受ける変数 `r` の型（空なら、文として呼ぶ） -/
  type : String := ""
  /-- 呼び出しの後に出力する値（`x` は受け手、`r` は結果） -/
  shown : String
  want : List String
  /-- 後ろの実引数を省ける（`reduce` は、初期値を省いたときの扱いを決めた文書が無いので、省いた形を確かめない） -/
  optional : Bool := false

/-- 受け手の名前と宣言、メソッド -/
def receivers : List (String × String × List Method) :=
  let search := fun (arg : Arg) (place : String) =>
    [ ({ name := "indexOf", args := [arg], type := "int", shown := "{r}", want := [place] } : Method), { name := "includes", args := [arg], type := "bool", shown := "{r}", want := ["true"] },
      { name := "contains", args := [arg], type := "bool", shown := "{r}", want := ["true"] } ]
  let higher : List Method := [
    { name := "some", args := [.test], type := "bool", shown := "{r}", want := ["true"] }, { name := "every", args := [.test], type := "bool", shown := "{r}", want := ["false"] },
    { name := "find", args := [.test], type := "int", shown := "{r}", want := ["3"] }, { name := "findIndex", args := [.test], type := "int", shown := "{r}", want := ["0"] },
    { name := "filter", args := [.test], type := "int[]", shown := "{r.len()} {r[0]} {r[1]}", want := ["2 3 2"] }, { name := "map", args := [.change], type := "int[]", shown := "{r.len()} {r[0]} {r[2]}", want := ["3 4 3"] },
    { name := "forEach", args := [.each], shown := "end", want := ["3", "1", "2", "end"] }, { name := "reduce", args := [.join, .int "10"], type := "int", shown := "{r}", want := ["16"], optional := true },
    { name := "sort", type := "int[]", shown := "{r[0]} {r[2]}", want := ["1 3"] }, { name := "sortBy", args := [.order], type := "int[]", shown := "{r[0]} {r[2]}", want := ["1 3"] },
    { name := "reverse", type := "int[]", shown := "{r[0]} {r[2]}", want := ["2 3"] }, { name := "first", type := "int", shown := "{r}", want := ["3"] }, { name := "last", type := "int", shown := "{r}", want := ["2"] } ]
  let count := fun (names : List String) (n : String) => names.map fun name => ({ name, type := "int", shown := "{r}", want := [n] } : Method)
  let cut := ["remove", "delete"].map fun name => ({ name, args := [.int "1"], shown := "{x.len()} {x[0]} {x[1]}", want := ["2 3 2"] } : Method)
  let word := fun (name : String) (args : List Arg) (want : String) => ({ name, args, type := "string", shown := "{r}", want := [want] } : Method)
  let holds := fun (name : String) (args : List Arg) => ({ name, args, type := "bool", shown := "{r}", want := ["true"] } : Method)
  let value := fun (name : String) (args : List Arg) => ({ name, args, type := "int", shown := "{r}", want := ["3"] } : Method)
  [ ("slice", "int[] x = [3, 1, 2];",
      count ["len", "size", "length"] "3" ++ (["cap", "capacity"].map fun name => { name, type := "int", shown := "{r >= 3}", want := ["true"] }) ++
      [{ name := "push", args := [.int "4"], shown := "{x.len()} {x[3]}", want := ["4 4"] }, { name := "pop", type := "int", shown := "{r} {x.len()}", want := ["2 2"] }] ++ cut ++
      [{ name := "clear", shown := "{x.len()}", want := ["0"] }] ++ search (.int "2") "2" ++ higher),
    ("array", "int[3] x = [3, 1, 2];", count ["len", "size", "length"] "3" ++ count ["dim"] "1" ++ search (.int "2") "2" ++ higher),
    ("text_slice", "string[] x = [\"b\", \"a\"];", [{ name := "push", args := [.text "\"c\""], shown := "{x.len()} {x[2]}", want := ["3 c"] }] ++ search (.text "\"a\"") "1"),
    ("string", "string x = \"abcabc\";",
      count ["len", "size", "length", "byte_len"] "6" ++
      [{ name := "codepoint_at", args := [.int "1"], type := "uint", shown := "{r}", want := ["98"] }, { name := "byte_at", args := [.int "1"], type := "int", shown := "{r}", want := ["98"] },
       { name := "charAt", args := [.int "1"], type := "char", shown := "{r}", want := ["b"] }, { name := "at", args := [.int "1"], type := "char", shown := "{r}", want := ["b"] },
       { name := "chars", type := "uint[]", shown := "{r.len()} {r[1]}", want := ["6 98"] },
       { name := "indexOf", args := [.text "\"c\""], type := "int", shown := "{r}", want := ["2"] }, { name := "first", type := "char", shown := "{r}", want := ["a"] }, { name := "last", type := "char", shown := "{r}", want := ["c"] },
       { word "substring" [.int "1", .int "3"] "bc" with optional := true }, { word "slice" [.int "1", .int "3"] "bc" with optional := true },
       word "toUpperCase" [] "ABCABC", word "toLowerCase" [] "abcabc", word "trim" [] "abcabc", word "repeat" [.int "2"] "abcabcabcabc", word "replace" [.text "\"b\"", .text "\"zz\""] "azzcabc",
       holds "startsWith" [.text "\"ab\""], holds "endsWith" [.text "\"bc\""], holds "includes" [.text "\"ca\""], holds "contains" [.text "\"ca\""]]),
    ("option", "Option<int> x = Option::Some(3);", [holds "is_some" [], { name := "is_none", type := "bool", shown := "{r}", want := ["false"] }, value "unwrap" [], value "unwrap_or" [.int "7"], value "expect" [.text "\"no\""]]),
    ("result", "Result<int, string> x = Result::Ok(3);",
      [holds "is_ok" [], { name := "is_err", type := "bool", shown := "{r}", want := ["false"] }, value "unwrap" [], value "unwrap_or" [.int "7"], value "expect" [.text "\"no\""]]),
    ("failed", "Result<int, string> x = Result::Err(\"bad\");", [word "unwrap_err" [] "bad"]) ]

/-- 誤った実引数の並び -/
def Method.slips (m : Method) : List (String × List String) :=
  let args := m.args.map Arg.shown
  [("more", args ++ ["1"])] ++ (if args.isEmpty then [] else [("none", [])]) ++ (if args.length == 2 && !m.optional then [("one", args.take 1)] else []) ++
  m.args.zipIdx.flatMap fun (a, i) => a.wrong.map fun (tag, v) => ((if args.length == 2 then s!"{tag}_{i + 1}" else tag), args.set i v)

/-- 呼び出しの行 -/
def Method.line (m : Method) (args : List String) : String :=
  let call := s!"x.{m.name}({", ".intercalate args})"
  if m.type == "" then s!"{call};" else s!"{m.type} r = {call};"

def spot := "struct Spot { int x; }"

def methodAccepted : List ExecCase := receivers.flatMap fun (on, decl, ms) => ms.map fun m =>
  { name := s!"accept_method_{on}_{m.name}", body := [decl, m.line (m.args.map Arg.shown), s!"println(\"{m.shown}\");"], expect := m.want.map (Line.exact · "メソッドの結果") }

/-- 誤りのある行を指す診断で、拒否する -/
def refused (name : String) (decls body : List String) (line : String) : ExecCase :=
  let c : ExecCase := { name, decls, body, expect := [] }
  pointing name c (lineOf c fun l => l.trimAscii.toString == line)

def methodRefused : List ExecCase := receivers.flatMap fun (on, decl, ms) => ms.flatMap fun m => m.slips.map fun (slip, args) =>
  refused s!"reject_method_{on}_{m.name}_{slip}" [spot] [decl, "Spot z = Spot{x: 1};", m.line args, "println(\"{z.x}\");"] (m.line args)

/-- 文書のメソッドの表に無い名前の呼び出し（ほかの型にあるメソッドの名前を含む） -/
def unknownRefused : List ExecCase :=
  let on (tag : String) (calls : List (String × String)) : List (String × String × String) := calls.map fun (name, args) => (tag, name, args)
  let all : List (String × String × String) := on "slice" [("nope", ""), ("charAt", "1"), ("trim", ""), ("unwrap", "")] ++ on "array" [("nope", ""), ("push", "4"), ("pop", ""), ("remove", "1"), ("clear", ""), ("charAt", "1"), ("unwrap", "")] ++
    on "string" [("nope", ""), ("push", "\"q\""), ("pop", ""), ("clear", ""), ("map", "(int v) => v"), ("unwrap", "")] ++
    on "option" [("nope", ""), ("is_ok", ""), ("is_err", ""), ("unwrap_err", ""), ("len", "")] ++ on "result" [("nope", ""), ("is_some", ""), ("is_none", ""), ("len", "")]
  all.filterMap fun (tag, name, args) => (receivers.lookup tag).map fun (decl, _) =>
    let line := s!"x.{name}({args});"
    refused s!"reject_method_{tag}_{name}_unknown" [] [decl, line, "println(\"end\");"] line

/-- 要素の型が対応していない高階関数 -/
def elementRefused : List ExecCase :=
  let on := [("text_slice", "string[] x = [\"b\", \"a\"];", "string", "v.len()"), ("struct_slice", "Spot[] x = [Spot{x: 2}, Spot{x: 1}];", "Spot", "v.x"), ("text_array", "string[2] x = [\"b\", \"a\"];", "string", "v.len()"), ("struct_array", "Spot[2] x = [Spot{x: 2}, Spot{x: 1}];", "Spot", "v.x")]
  on.flatMap fun (tag, decl, type, value) =>
    let call := fun (name arg type : String) =>
      let line := s!"{type}x.{name}({arg});"
      refused s!"reject_method_{tag}_{name}_element" [spot] [decl, line, "println(\"end\");"] line
    let test := s!"({type} v) => {value} > 1"
    [ call "some" test "bool r = ", call "every" test "bool r = ", call "findIndex" test "int r = ", call "find" test s!"{type} r = ", call "filter" test s!"{type}[] r = ", call "map" s!"({type} v) => v" s!"{type}[] r = ",
      call "forEach" (s!"({type} v) => " ++ "{ println(\"{" ++ value ++ "}\"); }") "", call "reduce" s!"(int a, {type} v) => a + {value}, 0" "int r = ", call "sortBy" s!"({type} v, {type} w) => {value}" s!"{type}[] r = " ]

end CmVerify.Items.Cm.Diag01Misuse
