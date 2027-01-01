import CmVerify.Gen.Basic
import CmVerify.Item

/-!
# 残した文字列が壊れないことの検査の部品

変数へ文字列を代入し、その値をほかの場所に残してから、同じ変数へもう一度代入する。
残した値と、変数の値の両方が正しいことを確かめる。
早く解放された領域が、必ず別の内容になるように、出力の前に、いろいろな長さの文字列をたくさん作る。
-/

namespace CmVerify.Items.Cm.Life09Kept

/-- つなげる文字列（どの値も、16文字より長くする） -/
def one : String := "-first-part-of-text"
def two : String := "-second-part-of-text"

/-- 解放された領域を、別の内容で埋める関数（`#` と数字だけの文字列を作る） -/
def fillDecl : String := "\n".intercalate [
  "int kept_fill(int n) {",
  "    string[] fill = [];",
  "    for (int turn = 0; turn < 8; turn++) {",
  "        string s = \"##\";",
  "        for (int i = 0; i < 14; i++) {",
  "            fill.push(s + \"{turn}{i}\");",
  "            s = s + \"########\";",
  "        }",
  "    }",
  "    return fill.len() as int + n;",
  "}" ]

/-- 新しい文字列を返す、利用者の関数 -/
def makeDecl : String := "string kept_make(int n) { return \"made-by-function-{n}\"; }"

/-- 変数を置く場所（`s` は、検査ごとに別の名前にするための文字列） -/
structure Spot where
  tag : String
  decls : String → List String := fun _ => []
  setup : String → List String := fun _ => []
  place : String → String
  /-- ほかの関数からも読み書きできる -/
  reach : Bool := false
  first : String := "start-of-the-text"
  deriving Inhabited

def quoted (t : String) : String := s!"\"{t}\""

def spots : List Spot := [
  { tag := "global", decls := fun s => [s!"string text_{s} = \"start-of-the-text\";"], place := fun s => s!"text_{s}", reach := true },
  { tag := "exported", decls := fun s => [s!"export string text_{s} = \"start-of-the-text\";"], place := fun s => s!"text_{s}", reach := true },
  { tag := "global_field", decls := fun s => [s!"struct Page_{s}x \{ string text; int k; }", s!"Page_{s}x page_{s} = Page_{s}x\{text: \"start-of-the-text\", k: 1};"], place := fun s => s!"page_{s}.text", reach := true },
  { tag := "global_element", decls := fun s => [s!"string[3] texts_{s} = [\"\", \"start-of-the-text\", \"\"];"], place := fun s => s!"texts_{s}[1]", reach := true },
  { tag := "global_slice", decls := fun s => [s!"string[] texts_{s} = [\"\", \"start-of-the-text\", \"\"];"], place := fun s => s!"texts_{s}[1]", reach := true },
  { tag := "global_pointer", decls := fun s => [s!"string text_{s} = \"start-of-the-text\";"], setup := fun s => [s!"string* spot = &text_{s};"], place := fun _ => "*spot" },
  { tag := "local", setup := fun _ => ["string text = \"start-of-the-text\";"], place := fun _ => "text" },
  { tag := "bare", setup := fun _ => ["string text;"], place := fun _ => "text", first := "" },
  { tag := "static", setup := fun _ => ["static string text = \"start-of-the-text\";"], place := fun _ => "text" },
  { tag := "field", decls := fun s => [s!"struct Page_{s}x \{ string text; int k; }"], setup := fun s => [s!"Page_{s}x page = Page_{s}x\{text: \"start-of-the-text\", k: 1};"], place := fun _ => "page.text" },
  { tag := "element", setup := fun _ => ["string[3] texts = [\"\", \"start-of-the-text\", \"\"];"], place := fun _ => "texts[1]" },
  { tag := "slice_element", setup := fun _ => ["string[] texts = [\"\", \"start-of-the-text\", \"\"];"], place := fun _ => "texts[1]" },
  { tag := "pointer", setup := fun _ => ["string text = \"start-of-the-text\";", "string* spot = &text;"], place := fun _ => "*spot" } ]

/-- 代入の形（文と、前の値から決まる新しい値） -/
structure Way where
  tag : String
  write : String → String → String
  value : String → String → String
  deriving Inhabited

/-- `p` は代入する場所、`x` はつなげる文字列 -/
def ways : List Way := [
  { tag := "append", write := fun p x => s!"{p} += \"{x}\";", value := fun v x => v ++ x },
  { tag := "plus", write := fun p x => s!"{p} = {p} + \"{x}\";", value := fun v x => v ++ x },
  { tag := "front", write := fun p x => s!"{p} = \"{x}\" + {p};", value := fun v x => x ++ v },
  { tag := "interp", write := fun p x => s!"{p} = \"<\{{p}}>{x}\";", value := fun v x => s!"<{v}>{x}" },
  { tag := "fresh", write := fun p x => s!"{p} = \"fresh-value-\{n}{x}\";", value := fun _ x => s!"fresh-value-7{x}" },
  { tag := "call", write := fun p _ => s!"{p} = kept_make(n);", value := fun _ _ => "made-by-function-7" },
  { tag := "upper", write := fun p _ => s!"{p} = {p}.toUpperCase();", value := fun v _ => v.toUpper },
  { tag := "literal", write := fun p x => s!"{p} = \"literal{x}\";", value := fun _ x => s!"literal{x}" } ]

def way (t : String) : Way := (ways.find? (·.tag == t)).getD default

/-- 値を残す形（文と、残した値を読む式） -/
structure Hold where
  tag : String
  /-- `s` は検査ごとの名前、`p` は変数を読む式 -/
  decls : String → String → List String := fun _ _ => []
  run : String → String → List String
  /-- 残した値を `seen` へ読み出す式 -/
  read : String → String
  deriving Inhabited

/-- 値を、その場で残す形（どの場所の変数でも使える） -/
def holds : List Hold := [
  { tag := "variable", run := fun _ p => [s!"string kept = {p};"], read := fun _ => "kept" },
  { tag := "pushed", run := fun _ p => ["string[] held = [];", s!"held.push({p});"], read := fun _ => "held[0]" },
  { tag := "listed", run := fun _ p => [s!"string[2] held = [\"none\", {p}];"], read := fun _ => "held[1]" },
  { tag := "record", decls := fun s _ => [s!"struct Rec_{s}x \{ string word; int k; }"], run := fun s p => [s!"Rec_{s}x held = Rec_{s}x\{word: {p}, k: 2};"], read := fun _ => "held.word" },
  { tag := "option", run := fun _ p => [s!"Option<string> held = Option::Some({p});"], read := fun _ => "held.unwrap_or(\"none\")" },
  { tag := "passed", decls := fun s _ => [s!"string same_{s}(string v) \{ return v; }"], run := fun s p => [s!"string kept = same_{s}({p});"], read := fun _ => "kept" },
  { tag := "generic", decls := fun s _ => [s!"<T> T any_{s}(T v) \{ return v; }"], run := fun s p => [s!"string kept = any_{s}({p});"], read := fun _ => "kept" },
  { tag := "ternary", run := fun _ p => [s!"string kept = n > 0 ? ({p}) : \"none\";"], read := fun _ => "kept" },
  { tag := "chosen", run := fun _ p => [s!"string kept = match (n) \{ 7 => {p}, _ => \"none\", };"], read := fun _ => "kept" },
  { tag := "given", decls := fun s _ => [s!"string seen_{s} = \"none\";", s!"void give_{s}(string v) \{ seen_{s} = v; }"], run := fun s p => [s!"give_{s}({p});"], read := fun s => s!"seen_{s}" },
  { tag := "collected", decls := fun s _ => [s!"string[] rows_{s} = [];", s!"void collect_{s}(string v) \{ rows_{s}.push(v); }"], run := fun s p => [s!"collect_{s}({p});"], read := fun s => s!"rows_{s}[0]" },
  { tag := "method", decls := fun s _ => [s!"struct Box_{s}x \{ string word; int k; }", s!"impl Box_{s}x \{ void put(string v) \{ self.word = v; } }"], run := fun s p => [s!"Box_{s}x box = Box_{s}x\{word: \"none\", k: 2};", s!"box.put({p});"], read := fun _ => "box.word" },
  { tag := "wrapped", decls := fun s _ => [s!"struct Rec_{s}x \{ string word; int k; }", s!"Rec_{s}x wrap_{s}(string v) \{ return Rec_{s}x\{word: v, k: 3}; }"], run := fun s p => [s!"Rec_{s}x held = wrap_{s}({p});"], read := fun _ => "held.word" },
  { tag := "constructed", decls := fun s _ => [s!"struct Box_{s}x \{ string word; }", s!"impl Box_{s}x \{ self(string v) \{ self.word = v; } }"], run := fun s p => [s!"Box_{s}x box({p});"], read := fun _ => "box.word" } ]

/-- ほかの関数から読める変数の値を、呼んだ関数の中で残す形（呼び出した側の文には、変数の名前が現れない） -/
def callHolds : List Hold := [
  { tag := "got", decls := fun s p => [s!"string current_{s}() \{ return {p}; }"], run := fun s _ => [s!"string kept = current_{s}();"], read := fun _ => "kept" },
  { tag := "stored", decls := fun s p => [s!"string seen_{s} = \"none\";", s!"void store_{s}() \{ seen_{s} = {p}; }"], run := fun s _ => [s!"store_{s}();"], read := fun s => s!"seen_{s}" },
  { tag := "gathered", decls := fun s p => [s!"string[] rows_{s} = [];", s!"void gather_{s}() \{ rows_{s}.push({p}); }"], run := fun s _ => [s!"gather_{s}();"], read := fun s => s!"rows_{s}[0]" },
  { tag := "built", decls := fun s p => [s!"struct Rec_{s}x \{ string word; int k; }", s!"Rec_{s}x build_{s}() \{ return Rec_{s}x\{word: {p}, k: 3}; }"], run := fun s _ => [s!"Rec_{s}x held = build_{s}();"], read := fun _ => "held.word" },
  { tag := "found", decls := fun s p => [s!"Option<string> find_{s}() \{ return Option::Some({p}); }"], run := fun s _ => [s!"Option<string> held = find_{s}();"], read := fun _ => "held.unwrap_or(\"none\")" },
  { tag := "nested", decls := fun s p => [s!"string inner_{s}() \{ return {p}; }", s!"string outer_{s}() \{ string v = inner_{s}(); return v; }"], run := fun s _ => [s!"string kept = outer_{s}();"], read := fun _ => "kept" },
  { tag := "tool", decls := fun s p => [s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x \{ string get() \{ return {p}; } }"], run := fun s _ => [s!"Tool_{s}x tool = Tool_{s}x\{k: 1};", "string kept = tool.get();"], read := fun _ => "kept" },
  { tag := "static_tool", decls := fun s p => [s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x \{ static string get() \{ return {p}; } }"], run := fun s _ => [s!"string kept = Tool_{s}x::get();"], read := fun _ => "kept" },
  { tag := "interface", decls := fun s p => [s!"interface Get_{s}x \{ string get(); }", s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x for Get_{s}x \{ string get() \{ return {p}; } }"]
    run := fun s _ => [s!"Tool_{s}x tool = Tool_{s}x\{k: 1};", s!"Get_{s}x view = tool;", "string kept = view.get();"], read := fun _ => "kept" },
  { tag := "constructor", decls := fun s p => [s!"struct Tool_{s}x \{ string word; }", s!"impl Tool_{s}x \{ self() \{ self.word = {p}; } }"], run := fun s _ => [s!"Tool_{s}x tool();"], read := fun _ => "tool.word" },
  { tag := "destructor", decls := fun s p => [s!"string seen_{s} = \"none\";", s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x \{ ~self() \{ seen_{s} = {p}; } }"], run := fun s _ => ["{", s!"    Tool_{s}x tool = Tool_{s}x\{k: 1};", "}"], read := fun s => s!"seen_{s}" },
  { tag := "deferred", decls := fun s p => [s!"string seen_{s} = \"none\";", s!"void store_{s}() \{ seen_{s} = {p}; }"], run := fun s _ => ["{", s!"    defer store_{s}();", "}"], read := fun s => s!"seen_{s}" },
  { tag := "pointer_call", decls := fun s p => [s!"string current_{s}() \{ return {p}; }"], run := fun s _ => [s!"string*() get = current_{s};", "string kept = get();"], read := fun _ => "kept" },
  { tag := "lambda", run := fun _ p => [s!"string*() get = () => {p};", "string kept = get();"], read := fun _ => "kept" },
  { tag := "generic_call", decls := fun s p => [s!"<T> string ask_{s}(T v) \{ return {p}; }"], run := fun s _ => [s!"string kept = ask_{s}(n);"], read := fun _ => "kept" } ]

/--
埋めた後で、残した値と変数の値を出力する文。
変数の値は、補間で直接出力する（別の変数へ入れる文があると、今のコンパイラは、変数の文字列を解放しない）。
-/
def outcome (read : String) (held : String) (place : String) (value : String) : List String × List Line :=
  ([ "int filled = kept_fill(n);", s!"string seen = {read};", "println(seen);", s!"println(\"\{{place}}\");", "println(\"{filled}\");" ],
   [ .exact held "残した値", .exact value "変数の値", .exact "119" "埋めた領域の数" ])

/-- 1つ目の代入、値を残す文、2つ目の代入を順に並べた検査 -/
def keep (name : String) (spot : Spot) (hold : Hold) (w1 w2 : Way) : ExecCase :=
  let p := spot.place name
  let v1 := w1.value spot.first one
  let v2 := w2.value v1 two
  let (shows, lines) := outcome (hold.read name) v1 p v2
  { name, decls := [fillDecl, makeDecl] ++ spot.decls name ++ hold.decls name p
    body := ["int n = 7;"] ++ spot.setup name ++ [w1.write p one] ++ hold.run name p ++ [w2.write p two] ++ shows
    expect := lines }

end CmVerify.Items.Cm.Life09Kept
