import CmVerify.Items.Cm.Cond01.Forms

/-!
# CM-COND-01 の `//! platform:`

- `platform_name_<名前>`、`platform_not_<名前>`: 名前の一覧の全ての名前と、その否定
- `platform_list_`、`platform_not_list_`: 2つの名前を `|` で区切った一覧と、その否定
- `platform_line_<行>`: 書く行（先頭の5行まで）
- `platform_target_<名前>`: 同じ名前の `#[target(…)]` を付けた宣言が残るかどうかが、ファイルの条件と同じになる

条件に合わないファイルはコンパイルエラーになり、ビルドできる `--target` の値が全て診断に出る。
-/

namespace CmVerify.Items.Cm.Cond01

/-- 名前の一覧（`docs/tutorials/ja/compiler/common/preprocessor.md`）の、名前と、一致する `--target` の値 -/
def platformNames : List (String × List String) := [
  ("native", ["native"]), ("jit", ["native"]), ("wasm", ["wasm"]), ("js", ["js", "ts"]), ("ts", ["js", "ts"]), ("web", ["web"]), ("sv", ["sv"]), ("verilog", ["sv"]), ("systemverilog", ["sv"]), ("uefi", ["uefi"]),
  ("baremetal", ["baremetal-arm", "baremetal-x86"]), ("bm", ["baremetal-arm", "baremetal-x86"]), ("baremetal-arm", ["baremetal-arm"]), ("baremetal-x86", ["baremetal-x86"]), ("bm-x86", ["baremetal-x86"])]

/-- `--target` に書ける値（同じターゲットの別名を除く） -/
def platformTargets : List String := ["native", "wasm", "js", "ts", "web", "sv", "uefi", "baremetal-arm", "baremetal-x86"]

/-- `names` の一覧（`neg` は、先頭に `!` を付けた形）でビルドできる値 -/
def buildable (neg : Bool) (names : List String) : List String :=
  let listed := names.flatMap fun n => ((platformNames.find? (·.1 == n)).map (·.2)).getD []
  platformTargets.filter fun t => listed.contains t != neg

/-- `before` 行の後ろに `//! platform:` を書いたファイル -/
def platformFile (name directive : String) (neg : Bool) (names : List String) (before : List String := []) (read : Bool := true) : ExecCase :=
  let whole := some ("\n".intercalate (before ++ [directive] ++ inMain ["    " ++ show' "a"]) ++ "\n")
  let ok := buildable neg names
  if !read || ok.contains "native" then { name, whole, expect := [.exact "a" s!"`{directive}` のファイルは、nativeでビルドできる"] }
  else { name, whole, expect := [], ending := .reject ("error: this file targets platform '" :: "(current: native)" :: "hint: " :: ok.map fun t => s!"--target={t}") }

def listText (neg : Bool) (names : List String) : String := s!"//! platform: {if neg then "!" else ""}{"|".intercalate names}"

def platformCases : List ExecCase :=
  let names := platformNames.map (·.1)
  let some' := ["native", "js", "web", "sv", "bm"]
  (names.map fun n => platformFile s!"{if buildable false [n] |>.contains "native" then "platform" else "reject_platform"}_name_{word' n}" (listText false [n]) false [n]) ++
  (names.map fun n => platformFile s!"{if buildable true [n] |>.contains "native" then "platform" else "reject_platform"}_not_{word' n}" (listText true [n]) true [n]) ++
  ([false, true].flatMap fun neg => some'.flatMap fun a => (some'.filter (· != a)).map fun b =>
    platformFile s!"{if buildable neg [a, b] |>.contains "native" then "platform" else "reject_platform"}_{if neg then "not_" else ""}list_{a}_{b}" (listText neg [a, b]) neg [a, b]) ++
  ((List.range 6).map fun i => platformFile s!"{if i < 5 then "reject_platform" else "platform"}_line_{i + 1}" "//! platform: js" false ["js"] ((List.range i).map fun k => if k % 2 == 0 then s!"// 説明の{k}行目" else "") (i < 5)) ++
  [ platformFile "platform_many" "//! platform: js|ts|web|wasm|sv|uefi|native" false ["js", "ts", "web", "wasm", "sv", "uefi", "native"], platformFile "reject_platform_many" "//! platform: js|ts|web|wasm|sv|uefi|bm" false ["js", "ts", "web", "wasm", "sv", "uefi", "bm"],
    { name := "reject_platform_unknown", whole := some ("\n".intercalate (["//! platform: nativ"] ++ inMain ["    " ++ show' "a"]) ++ "\n"), expect := [], ending := .reject ["error: ", "'nativ'"] } ]
where
  word' (n : String) : String := String.join (n.splitOn "-")

end CmVerify.Items.Cm.Cond01
