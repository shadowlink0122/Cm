import CmVerify.Item

/-!
# CM-LIFE-09 への追加: 確保と解放の関数の差し替え

`docs/architecture/memory/allocator.md` は、次のように定めている。

- `std::mem::set_allocator_fns` で登録した3つの関数を、`std::mem::alloc` だけでなく、スライス、文字列、`Vector` などの内部の確保と解放も通る
- 3つのどれかが `null` なら、何も変えない
- `std::mem::reset_allocator` で、初めの動作へ戻る

登録する関数は、領域の前に16バイトの見出しを付けて、自分が確保した領域かどうかを、解放と再確保のときに確かめる。

| 名前の始まり | 形 |
|---|---|
| `hooks_use_` | 差し替えている間の処理（確保の回数が0でないこと、自分が確保していない領域を渡されないこと、処理の結果） |
| `hooks_exact` | `alloc` と `dealloc` の回数と大きさ |
| `hooks_null_` | `null` を含む登録（3つの関数の、全ての組） |
| `hooks_reset` | 元へ戻した後の処理 |
-/

namespace CmVerify.Items.Cm.Life09Hooks

def imports : List String := ["std::mem::{ set_allocator_fns, reset_allocator, alloc, dealloc }"]

/-- 見出しの印（使っている領域と、解放した領域） -/
def live : Nat := 81985529216486895

def decls : List String := [
  "use libc { void* malloc(long size); void free(void* p); void* memcpy(void* dst, void* src, long size); }",
  "int hook_made = 0;", "int hook_freed = 0;", "int hook_foreign = 0;", "long hook_last = 0;",
  s!"void* hook_alloc(long size) \{ hook_made = hook_made + 1; hook_last = size; long* p = malloc(size + 16) as long*; p[0] = {live}; p[1] = size; return &p[2] as void*; }",
  s!"void hook_free(void* q) \{ if (q == null) \{ return; } hook_freed = hook_freed + 1; long* p = (q as long - 16) as long*; if (p[0] != {live}) \{ hook_foreign = hook_foreign + 1; return; } p[0] = 7; free(p as void*); }",
  s!"void* hook_realloc(void* q, long size) \{ void* next = hook_alloc(size); if (q == null) \{ return next; } long* p = (q as long - 16) as long*; if (p[0] != {live}) \{ hook_foreign = hook_foreign + 1; return next; } long old = p[1]; memcpy(next, q, old < size ? old : size); p[0] = 7; free(p as void*); return next; }",
  "void hook_on() { hook_made = 0; hook_freed = 0; hook_foreign = 0; set_allocator_fns(hook_alloc as void*, hook_free as void*, hook_realloc as void*); }" ]

/-- 差し替えている間の処理（名前、import、足す宣言、`hooks_work_<名前>` の本体、戻り値） -/
def works : List (String × List String × List String × List String × String) := [
  ("slice_push", [], [], ["int[] xs = [];", "for (int i = 0; i < 100; i++) { xs.push(i); }", "return \"{xs.len()} {xs[99]}\";"], "100 99"),
  ("slice_literal", [], [], ["int[] xs = [n, 2, 3];", "int[] ys = [n, n];", "ys.push(4);", "return \"{xs.len()} {ys.len()} {ys[0]} {ys[2]}\";"], "3 3 5 4"),
  ("nested", [], [], ["int[][] xs = [];", "for (int i = 0; i < 20; i++) { int[] row = [i, i + 1]; xs.push(row); }", "xs[3].push(9);", "return \"{xs.len()} {xs[19][1]} {xs[3].len()}\";"], "20 20 3"),
  ("struct_slice", [], ["struct HookRow { string name; int[] cells; }"], ["HookRow[] xs = [];", "for (int i = 0; i < 10; i++) { int[] cells = [i]; xs.push(HookRow{name: \"n{i}\", cells: cells}); }", "return \"{xs.len()} {xs[9].name} {xs[9].cells[0]}\";"], "10 n9 9"),
  ("string_append", [], [], ["string s = \"a\";", "for (int i = 0; i < 50; i++) { s += \"bc\"; }", "return \"{s.len()}\";"], "101"),
  ("interpolation", [], [], ["string s = \"v{n}\";", "string t = \"<\" + s + \">\" + \"{s}{n}\";", "return t;"], "<v5>v55"),
  ("string_methods", [], [], ["string s = \"a,b{n}\";", "string t = s.toUpperCase().replace(\"B\", \"zz\");", "return t.substring(1, 5) + t.repeat(2) + \" x \".trim();"], ",zz5A,zz5A,zz5x"),
  ("higher_order", [], [], ["int[] xs = [n, 2, 3];", "int[] ys = xs.map((int x) => x * 2).filter((int x) => x > 4);", "return \"{ys.len()} {ys[0]} {ys.reverse()[0]}\";"], "2 10 6"),
  ("sort", [], [], ["int[] xs = [n, 2, 3];", "int[] ys = xs.sort();", "return \"{ys[0]} {ys[2]} {xs[0:2].len()}\";"], "2 5 2"),
  ("code_points", [], [], ["string s = \"aé{n}\";", "uint[] cs = s.chars();", "return \"{cs.len()} {cs[1]}\";"], "3 233"),
  ("bytes", ["std::strings::from_bytes"], [], ["utiny[] raw = [104, 105];", "raw.push(33);", "return from_bytes(raw);"], "hi!"),
  ("vector", ["std::collections::vector::Vector"], [], ["Vector<int> v();", "for (int i = 0; i < 40; i++) { v.push(i); }", "return \"{v.len()} {*v.get(39)}\";"], "40 39"),
  ("vector_nested", ["std::collections::vector::Vector"], [], ["Vector<Vector<int>> vv();", "for (int i = 0; i < 6; i++) { Vector<int> v(); v.push(i); vv.push(move v); }", "return \"{vv.len()}\";"], "6"),
  ("struct_result", [], ["struct HookPair { string a; string b; }", "HookPair hook_pair(int n) { return HookPair{a: \"p{n}\", b: \"q{n}\"}; }"], ["HookPair p = hook_pair(n);", "HookPair q = p;", "return q.a + q.b;"], "p5q5"),
  ("options", [], ["Option<string> hook_find(int n) { if (n > 3) { return Option::Some(\"got{n}\"); } return Option::None; }"], ["string s = hook_find(n).unwrap_or(\"none\");", "return s + hook_find(1).unwrap_or(\"none\");"], "got5none"),
  ("closures", [], [], ["int k = n * 2;", "int[] xs = [1, 2, 3];", "int[] ys = xs.map((int x) => x * k);", "return \"{ys[2]}\";"], "30") ]

def workCases : List ExecCase :=
  works.map fun (n, more, ds, body, value) =>
    { name := s!"hooks_use_{n}", imports := imports ++ more, decls := decls ++ ds ++ [s!"string hooks_work_{n}(int n) \{ {" ".intercalate body} }"]
      body := ["hook_on();", s!"string got = hooks_work_{n}(5);", "int made = hook_made;", "reset_allocator();", "println(\"{got}\");", "println(\"{made > 0} {hook_foreign}\");", s!"string again = hooks_work_{n}(5);", "println(\"{again == got} {hook_made == made}\");"]
      expect := [.exact value "差し替えている間の結果", .exact "true 0" "確保の関数が呼ばれたかどうかと、自分が確保していない領域を渡された回数", .exact "true true" "元へ戻した後の結果と、確保の関数が呼ばれないこと"] }

def exactCase : ExecCase :=
  { name := "hooks_exact", imports, decls
    body := ["hook_on();", "void* a = alloc(16);", "long first = hook_last;", "void* b = alloc(70000);", "long second = hook_last;", "int made = hook_made;", "dealloc(a);", "dealloc(b);", "int freed = hook_freed;", "reset_allocator();", "println(\"{first} {second}\");", "println(\"{made} {freed} {hook_foreign}\");"]
    expect := [.exact "16 70000" "渡された大きさ", .exact "2 2 0" "確保と解放の回数と、自分が確保していない領域を渡された回数"] }

/-- どれを `null` にするか（3つの関数の順） -/
def nulls : List (Bool × Bool × Bool) := [(true, false, false), (false, true, false), (false, false, true), (true, true, false), (true, false, true), (false, true, true), (true, true, true)]

def nullCases : List ExecCase :=
  nulls.map fun (a, f, r) =>
    let pick := fun (none : Bool) (fn : String) => if none then "0 as void*" else s!"hook_{fn} as void*"
    let tag := String.ofList ([a, f, r].map fun b => if b then '0' else '1')
    { name := s!"hooks_null_{tag}", imports, decls
      body := ["hook_made = 0;", "hook_freed = 0;", "hook_foreign = 0;", s!"set_allocator_fns({pick a "alloc"}, {pick f "free"}, {pick r "realloc"});", "void* p = alloc(16);", "dealloc(p);", "int[] xs = [];", "for (int i = 0; i < 20; i++) { xs.push(i); }", "string s = \"{xs[19]}\" + \"!\";",
        "int made = hook_made;", "int freed = hook_freed;", "reset_allocator();", "println(\"{made} {freed} {xs.len()} {s}\");"]
      expect := [.exact "0 0 20 19!" "登録した関数が呼ばれた回数と、処理の結果"] }

def resetCase : ExecCase :=
  { name := "hooks_reset", imports, decls
    body := ["hook_on();", "reset_allocator();", "void* p = alloc(16);", "dealloc(p);", "int[] xs = [1];", "xs.push(2);", "int quiet = hook_made + hook_freed;", "hook_on();", "void* q = alloc(8);", "dealloc(q);", "int used = hook_made + hook_freed;", "reset_allocator();", "reset_allocator();", "println(\"{quiet} {used} {xs.len()}\");"]
    expect := [.exact "0 2 2" "元へ戻した後の回数、もう一度登録した後の回数、スライスの長さ"] }

def cases : List ExecCase := workCases ++ [exactCase] ++ nullCases ++ [resetCase]

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "hooks", cases }]

def item : Item := { id := "CM-LIFE-09", minCases := 25, exec := batches }

#guard item.minCases == cases.length

end CmVerify.Items.Cm.Life09Hooks
