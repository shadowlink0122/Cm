import CmVerify.Items.Cm.Call10.Base

/-!
# CM-CALL-10: コンパイルエラーになる取り込みの検査

- `reject_` — 公開していない名前、無い名前、2つのモジュールの同じ名前、循環する取り込み、無いファイル
- `accept_` — 同じモジュールを、正しい書き方で使うプログラム（拒否する理由が、確かめたい誤りであることを確かめる）

文面を文書が定めている診断は、その文面も照合する（ほかは、`error: ` だけを照合する）。
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify.Gen

/-- 拒否される取り込みと、受理される取り込みの対（`bad` と `good` は、`import` の右側と本体の文） -/
structure Refusal where
  name : String
  files : List (String × List String)
  bad : List String × List String
  good : List String × List String
  want : String
  diags : List String := []

def shopFile : String × List String := ("shop", ["int inner() { return 7; }", "export int code() { return inner() * 2; }", "export int area(int n) { return n * 3; }"])
def computeFiles : List (String × List String) := [("left", ["export int compute() { return 1; }", "export const int LIMIT = 10;"]), ("right", ["export int compute() { return 2; }", "export const int LIMIT = 20;"])]
def safeFile : String × List String := ("safe", ["export struct Safe { private int secret; int open; }",
  "impl Safe {", "    static Safe make(int n) { return Safe{secret: n, open: n + 1}; }", "    int peek() { return self.secret; }", "    private int raw() { return self.secret; }", "}"])

def refusals : List Refusal := [
  -- 公開していない関数
  { name := "hidden_select", files := [shopFile], bad := (["./shop::{inner}"], [say "{inner()}"]), good := (["./shop::{code}"], [say "{code()}"]), want := "14", diags := ["function 'inner' selected by import is not exported from"] },
  { name := "hidden_single", files := [shopFile], bad := (["./shop::inner"], [say "{inner()}"]), good := (["./shop::code"], [say "{code()}"]), want := "14", diags := ["function 'inner' selected by import is not exported from"] },
  { name := "hidden_star", files := [shopFile], bad := (["./shop::*"], [say "{inner()}"]), good := (["./shop::*"], [say "{code()}"]), want := "14" },
  { name := "hidden_plain", files := [shopFile], bad := (["./shop"], [say "{inner()}"]), good := (["./shop"], [say "{code()}"]), want := "14" },
  { name := "hidden_whole", files := [shopFile], bad := (["./shop"], [say "{shop::inner()}"]), good := (["./shop"], [say "{shop::code()}"]), want := "14" },
  { name := "hidden_alias", files := [shopFile], bad := (["./shop as s"], [say "{s::inner()}"]), good := (["./shop as s"], [say "{s::code()}"]), want := "14" },
  { name := "hidden_value", files := [shopFile], bad := (["./shop::*"], ["int*() f = inner;", say "{f()}"]), good := (["./shop::*"], ["int*() f = code;", say "{f()}"]), want := "14" },
  -- 取り込んでいない名前と、無い名前
  { name := "unselected", files := [shopFile], bad := (["./shop::{area}"], [say "{area(2)} {code()}"]), good := (["./shop::{area}"], [say "{area(2)}"]), want := "6" },
  { name := "missing", files := [shopFile], bad := (["./shop::{nothing}"], [say "1"]), good := (["./shop::{code}"], [say "1"]), want := "1" },
  { name := "missing_renamed", files := [shopFile], bad := (["./shop::{nothing as other}"], [say "1"]), good := (["./shop::{code as other}"], [say "1"]), want := "1" },
  { name := "missing_member", files := [shopFile], bad := (["./shop"], [say "{shop::nothing()}"]), good := (["./shop"], [say "{shop::code()}"]), want := "14" },
  -- 別名を付けた後の、元の名前
  { name := "alias_original", files := [shopFile], bad := (["./shop as s"], [say "{shop::code()}"]), good := (["./shop as s"], [say "{s::code()}"]), want := "14" },
  { name := "alias_plain", files := [shopFile], bad := (["./shop as s"], [say "{code()}"]), good := (["./shop as s"], [say "{s::code()}"]), want := "14" },
  { name := "renamed_original", files := [shopFile], bad := (["./shop::{code as shop_code}"], [say "{code()}"]), good := (["./shop::{code as shop_code}"], [say "{shop_code()}"]), want := "14" },
  -- 2つのモジュールの同じ名前
  { name := "same_select", files := computeFiles, bad := (["./left::{compute}", "./right::{compute}"], [say "{compute()}"]), good := (["./left::{compute}", "./right::{compute as compute_b}"], [say "{compute()} {compute_b()}"]), want := "1 2"
    diags := ["symbol 'compute' is imported from both", "is ambiguous"] },
  { name := "same_select_constant", files := computeFiles, bad := (["./left::{LIMIT}", "./right::{LIMIT}"], [say "{LIMIT}"]), good := (["./left::{LIMIT}", "./right::{compute}"], [say "{LIMIT} {compute()}"]), want := "10 2"
    diags := ["symbol 'LIMIT' is imported from both", "is ambiguous"] },
  { name := "same_star", files := computeFiles, bad := (["./left::*", "./right::*"], [say "{compute()}"]), good := (["./left as l", "./right as r"], [say "{l::compute()} {r::compute()}"]), want := "1 2" },
  { name := "same_plain", files := computeFiles, bad := (["./left", "./right"], [say "{compute()}"]), good := (["./left as l", "./right"], [say "{l::compute()} {right::compute()}"]), want := "1 2" },
  { name := "same_star_constant", files := computeFiles.map fun (p, ls) => (p, ls.drop 1), bad := (["./left::*", "./right::*"], [say "{LIMIT}"]), good := (["./left as l", "./right as r"], [say "{l::LIMIT} {r::LIMIT}"]), want := "10 20" },
  -- 循環する取り込みと、無いファイル
  { name := "cycle", files := [("one", ["import ./two;", "export int first() { return 1; }"]), ("two", ["import ./one;", "export int second() { return 2; }"]), ("three", ["export int third() { return 3; }"])]
    bad := (["./one"], [say "{one::first()}"]), good := (["./three"], [say "{three::third()}"]), want := "3" },
  { name := "cycle_self", files := [("one", ["import ./one;", "export int first() { return 1; }"]), ("three", ["export int third() { return 3; }"])]
    bad := (["./one"], [say "{one::first()}"]), good := (["./three"], [say "{three::third()}"]), want := "3" },
  { name := "no_file", files := [shopFile], bad := (["./nowhere"], [say "1"]), good := (["./shop"], [say "1"]), want := "1" },
  { name := "no_parent", files := [("sub/shop", shopFile.2)], bad := (["./shop"], [say "1"]), good := (["./sub/shop"], [say "1"]), want := "1" },
  -- 取り込んだ構造体の、公開していないメンバー
  { name := "private_field", files := [safeFile], bad := (["./safe::*"], ["Safe s = Safe::make(5);", "int r = s.secret;", say "{r}"]), good := (["./safe::*"], ["Safe s = Safe::make(5);", "int r = s.peek();", say "{r} {s.open}"]), want := "5 6" },
  { name := "private_method", files := [safeFile], bad := (["./safe::*"], ["Safe s = Safe::make(5);", "int r = s.raw();", say "{r}"]), good := (["./safe::{Safe}"], ["Safe s = Safe::make(5);", "int r = s.peek();", say "{r} {s.open}"]), want := "5 6" } ]

def errorCases : List Program := refusals.flatMap fun r => [
  { name := "reject_" ++ r.name, files := r.files, imports := r.bad.1, body := r.bad.2, expect := [], ending := .reject ("error: " :: r.diags) },
  { name := "accept_" ++ r.name, files := r.files, imports := r.good.1, body := r.good.2, expect := [r.want] } ]

end CmVerify.Items.Cm.Call10
