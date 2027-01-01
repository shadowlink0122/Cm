import CmVerify.Item

/-!
# CM-CALL-08 の、`_` を含む名前の役割ごとの検査

予約されているのは、`__`（2つ続く `_`）を含む名前だけなので、1つの `_` は、名前のどこに書いてもよい。
宣言の役割ごとに、`_` を書く場所だけを変えた名前を付けて、結果が変わらないことを確かめる。

検査の名前は `underscore_<役割>_<場所>` で、場所は次の5つである。

- `tail`: `Name_`
- `head`: `_Name`
- `both`: `_Name_`
- `middle`: `Na_me`
- `digit`: `Name_1`
-/

namespace CmVerify.Items.Cm.Call08Underscore

def say (s : String) : String := s!"println(\"{s}\");"

/-- 名前の役割（`n` は調べる名前、`t` はほかの宣言の名前に足す字） -/
structure Role where
  name : String
  decls : (n t : String) → List String := fun _ _ => []
  body : (n t : String) → List String
  out : List String
  deriving Inhabited

def structRoles : List Role := [
  { name := "struct_field", decls := fun n _ => [s!"struct {n} \{ int v; long w; }"], body := fun n _ => [s!"{n} b = {n}\{v: 5, w: 6};", "b.v = b.v + 2;", s!"{n} c = b;", "c.w = 9;", say "{b.v} {b.w} {c.v} {c.w}"], out := ["7 6 7 9"] },
  { name := "struct_read", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ int get() \{ return self.v * 2; } int twice() \{ return self.get() + self.get(); } }"], body := fun n _ => [s!"{n} b = {n}\{v: 5};", say "{b.get()} {b.twice()}"], out := ["10 20"] },
  { name := "struct_write", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ void set(int x) \{ self.v = x; } }"], body := fun n _ => [s!"{n} b = {n}\{v: 5};", "b.set(7);", say "{b.v}"], out := ["7"] },
  { name := "struct_write_twice", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ void add(int x) \{ self.v = self.v + x; } void more(int x) \{ self.add(x); self.add(x); } }"], body := fun n _ => [s!"{n} b = {n}\{v: 5};", "b.more(7);", say "{b.v}"], out := ["19"] },
  { name := "struct_write_element", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ void set(int x) \{ self.v = x; } }"], body := fun n _ => [s!"{n}[2] xs;", "xs[1].set(7);", say "{xs[0].v} {xs[1].v}"], out := ["0 7"] },
  { name := "struct_write_slice", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ void set(int x) \{ self.v = x; } }"], body := fun n _ => [s!"{n}[] xs;", s!"xs.push({n}\{v: 1});", s!"xs.push({n}\{v: 2});", "xs[1].set(7);", say "{xs[0].v} {xs[1].v}"], out := ["1 7"] },
  { name := "struct_write_member", decls := fun n t => [s!"struct {n} \{ int v; }", s!"impl {n} \{ void set(int x) \{ self.v = x; } }", s!"struct Owner{t} \{ int k; {n} inner; }"], body := fun _ t => [s!"Owner{t} o;", "o.inner.set(7);", say "{o.k} {o.inner.v}"], out := ["0 7"] },
  { name := "struct_write_global", decls := fun n t => [s!"struct {n} \{ int v; }", s!"impl {n} \{ void set(int x) \{ self.v = x; } }", s!"{n} cell{t} = {n}\{v: 1};"], body := fun _ t => [s!"cell{t}.set(7);", say ("{cell" ++ t ++ ".v}")], out := ["7"] },
  { name := "struct_write_pointer", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ void set(int x) \{ self.v = x; } }"], body := fun n _ => [s!"{n} b = {n}\{v: 5};", s!"{n}* p = &b;", "p->set(7);", say "{b.v}"], out := ["7"] },
  { name := "struct_static", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ static {n} make(int x) \{ return {n}\{v: x * 3}; } static int base() \{ return 4; } }"], body := fun n _ => [s!"{n} b = {n}::make(3);", say ("{b.v} {" ++ n ++ "::base()}")], out := ["9 4"] },
  { name := "struct_constructor", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ self(int x) \{ self.v = x * 2; } }"], body := fun n _ => [s!"{n} b(4);", say "{b.v}"], out := ["8"] },
  { name := "struct_destructor", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} \{ ~self() \{ {say "gone {self.v}"} } }"], body := fun n _ => ["{", s!"    {n} b = {n}\{v: 5};", "    " ++ say "here {b.v}", "}", say "end"], out := ["here 5", "gone 5", "end"] },
  { name := "struct_argument", decls := fun n t => [s!"struct {n} \{ int v; }", s!"int take{t}({n} b) \{ return b.v; }", s!"{n} give{t}(int x) \{ return {n}\{v: x}; }"], body := fun _ t => [say ("{take" ++ t ++ "(give" ++ t ++ "(6))}")], out := ["6"] },
  { name := "struct_operator", decls := fun n _ => [s!"struct {n} \{ int v; }", s!"impl {n} for Add \{ operator {n} +({n} o) \{ return {n}\{v: self.v + o.v}; } }", s!"impl {n} for Eq \{ operator bool ==({n} o) \{ return self.v == o.v; } }"], body := fun n _ => [s!"{n} a = {n}\{v: 5};", s!"{n} b = {n}\{v: 6};", s!"{n} c = a + b;", say "{c.v} {a == b} {a == a}"], out := ["11 false true"] },
  { name := "struct_interface", decls := fun n t => [s!"interface Show{t} \{ int id(); }", s!"struct {n} \{ int v; }", s!"impl {n} for Show{t} \{ int id() \{ return self.v + 1; } }", s!"int ask{t}(Show{t} s) \{ return s.id(); }"], body := fun n t => [s!"{n} b = {n}\{v: 5};", s!"Show{t} s = b;", say ("{s.id()} {ask" ++ t ++ "(b)}")], out := ["6 6"] },
  { name := "struct_interface_write", decls := fun n t => [s!"interface Put{t} \{ void put(int x); int id(); }", s!"struct {n} \{ int v; }", s!"impl {n} for Put{t} \{ void put(int x) \{ self.v = x; } int id() \{ return self.v; } }"], body := fun n t => [s!"{n} b = {n}\{v: 5};", s!"Put{t} s = b;", "s.put(9);", say "{s.id()} {b.v}"], out := ["9 5"] },
  { name := "struct_bound", decls := fun n t => [s!"interface Show{t} \{ int id(); }", s!"struct {n} \{ int v; }", s!"impl {n} for Show{t} \{ int id() \{ return self.v + 1; } }", s!"<T: Show{t}> int ask{t}(T a) \{ return a.id(); }"], body := fun n t => [s!"{n} b = {n}\{v: 5};", say ("{ask" ++ t ++ "(b)}")], out := ["6"] },
  { name := "struct_derived", decls := fun n _ => [s!"struct {n} with Eq \{ int v; string s; }"], body := fun n _ => [s!"{n} a = {n}\{v: 5, s: \"x\"};", s!"{n} b = {n}\{v: 5, s: \"x\"};", s!"{n} c = {n}\{v: 5, s: \"y\"};", say "{a == b} {a == c}"], out := ["true false"] },
  { name := "struct_option", decls := fun n _ => [s!"struct {n} \{ int v; }"], body := fun n _ => [s!"Option<{n}> o = Option::Some({n}\{v: 5});", "match (o) {", "    Option::Some(b) => { " ++ say "{b.v}" ++ " }", "    Option::None => { " ++ say "none" ++ " }", "}"], out := ["5"] },
  { name := "struct_type_argument", decls := fun n t => [s!"struct {n} \{ int v; }", s!"struct Hold{t}<T> \{ T v; int k; }"], body := fun n t => [s!"Hold{t}<{n}> h = Hold{t}<{n}>\{v: {n}\{v: 5}, k: 6};", say "{h.v.v} {h.k}"], out := ["5 6"] } ]

def genericRoles : List Role := [
  { name := "generic_field", decls := fun n _ => [s!"struct {n}<T> \{ T v; int k; }"], body := fun n _ => [s!"{n}<long> b = {n}<long>\{v: 5000000000, k: 6};", s!"{n}<utiny> c = {n}<utiny>\{v: 250, k: 7};", say "{b.v} {b.k} {c.v} {c.k}"], out := ["5000000000 6 250 7"] },
  { name := "generic_read", decls := fun n _ => [s!"struct {n}<T> \{ T v; }", s!"impl<T> {n}<T> \{ T get() \{ return self.v; } }"], body := fun n _ => [s!"{n}<int> b = {n}<int>\{v: 5};", s!"{n}<string> c = {n}<string>\{v: \"x\"};", say "{b.get()} {c.get()}"], out := ["5 x"] },
  { name := "generic_write", decls := fun n _ => [s!"struct {n}<T> \{ T v; }", s!"impl<T> {n}<T> \{ void set(T x) \{ self.v = x; } }"], body := fun n _ => [s!"{n}<int> b = {n}<int>\{v: 5};", "b.set(7);", say "{b.v}"], out := ["7"] },
  { name := "generic_constructor", decls := fun n _ => [s!"struct {n}<T> \{ T v; }", s!"impl<T> {n}<T> \{ self(T x) \{ self.v = x; } T get() \{ return self.v; } }"], body := fun n _ => [s!"{n}<int> b(5);", say "{b.get()}"], out := ["5"] },
  { name := "generic_destructor", decls := fun n _ => [s!"struct {n}<T> \{ T v; }", s!"impl<T> {n}<T> \{ ~self() \{ {say "gone {self.v}"} } }"], body := fun n _ => ["{", s!"    {n}<int> b = {n}<int>\{v: 5};", "    " ++ say "here {b.v}", "}", say "end"], out := ["here 5", "gone 5", "end"] },
  { name := "generic_static", decls := fun n _ => [s!"struct {n}<T> \{ T v; }", s!"impl<T> {n}<T> \{ static T pick(T a, T b) \{ return b; } }"], body := fun n _ => [say ("{" ++ n ++ "<int>::pick(3, 4)}")], out := ["4"] },
  { name := "generic_function_result", decls := fun n t => [s!"struct {n}<T> \{ T v; }", s!"<T> {n}<T> wrap{t}(T x) \{ return {n}<T>\{v: x}; }"], body := fun n t => [s!"{n}<int> b = wrap{t}(5);", say "{b.v}"], out := ["5"] },
  { name := "generic_option", decls := fun n _ => [s!"struct {n}<T> \{ T v; }"], body := fun n _ => [s!"Option<{n}<int>> o = Option::Some({n}<int>\{v: 5});", say "{o.unwrap().v}"], out := ["5"] },
  { name := "generic_slice", decls := fun n _ => [s!"struct {n}<T> \{ T v; }", s!"impl<T> {n}<T> \{ T get() \{ return self.v; } }"], body := fun n _ => [s!"{n}<int>[] xs;", s!"xs.push({n}<int>\{v: 5});", say "{xs[0].get()} {xs.len()}"], out := ["5 1"] } ]

def interfaceRoles : List Role :=
  let p := fun (n t : String) => [s!"interface {n} \{ int id(); }", s!"struct Part{t} \{ int x; }", s!"impl Part{t} for {n} \{ int id() \{ return self.x + 100; } }"]
  [ { name := "interface_value", decls := p, body := fun n t => [s!"Part{t} p = Part{t}\{x: 7};", s!"{n} s = p;", say "{s.id()}"], out := ["107"] },
    { name := "interface_argument", decls := fun n t => p n t ++ [s!"int ask{t}({n} s) \{ return s.id(); }"], body := fun _ t => [s!"Part{t} p = Part{t}\{x: 7};", say ("{ask" ++ t ++ "(p)}")], out := ["107"] },
    { name := "interface_pointer", decls := p, body := fun n t => [s!"Part{t} p = Part{t}\{x: 7};", s!"{n}* q = &p;", say "{q->id()}"], out := ["107"] },
    { name := "interface_array", decls := p, body := fun n t => [s!"Part{t} p = Part{t}\{x: 7};", s!"{n}[2] xs = [p, p];", say "{xs[1].id()}"], out := ["107"] },
    { name := "interface_bound", decls := fun n t => p n t ++ [s!"<T: {n}> int ask{t}(T a) \{ return a.id(); }"], body := fun _ t => [s!"Part{t} p = Part{t}\{x: 7};", say ("{ask" ++ t ++ "(p)}")], out := ["107"] },
    { name := "interface_direct", decls := p, body := fun _ t => [s!"Part{t} p = Part{t}\{x: 7};", say "{p.id()}"], out := ["107"] } ]

def parameterRoles : List Role := [
  { name := "parameter_plain", decls := fun n t => [s!"<{n}> {n} same{t}({n} a) \{ return a; }"], body := fun _ t => [say ("{same" ++ t ++ "(5)} {same" ++ t ++ "(1.5)}")], out := ["5 1.5"] },
  { name := "parameter_bound", decls := fun n t => [s!"interface Show{t} \{ int id(); }", s!"struct Part{t} \{ int x; }", s!"impl Part{t} for Show{t} \{ int id() \{ return self.x; } }", s!"<{n}: Show{t}> int ask{t}({n} a) \{ return a.id(); }"], body := fun _ t => [s!"Part{t} p = Part{t}\{x: 7};", say ("{ask" ++ t ++ "(p)}")], out := ["7"] },
  { name := "parameter_struct", decls := fun n t => [s!"struct Cell{t}<{n}> \{ {n} v; }", s!"impl<{n}> Cell{t}<{n}> \{ {n} get() \{ return self.v; } void set({n} x) \{ self.v = x; } }"], body := fun _ t => [s!"Cell{t}<int> c = Cell{t}<int>\{v: 5};", "c.set(7);", say "{c.get()}"], out := ["7"] },
  { name := "parameter_two", decls := fun n t => [s!"<{n}, U> U second{t}({n} a, U b) \{ return b; }"], body := fun _ t => [say ("{second" ++ t ++ "(5, 1.5)} {second" ++ t ++ "(1.5, 5)}")], out := ["1.5 5"] },
  { name := "parameter_slice", decls := fun n t => [s!"<{n}> {n} last{t}({n}[] xs) \{ return xs[xs.len() - 1]; }"], body := fun _ t => ["int[] xs = [3, 4];", say ("{last" ++ t ++ "(xs)}")], out := ["4"] },
  { name := "parameter_enum", decls := fun n t => [s!"enum Slot{t}<{n}> \{ Empty, Full({n}) }"], body := fun _ t => [s!"Slot{t}<int> s = Slot{t}::Full(5);", "match (s) {", s!"    Slot{t}::Full(v) => \{ " ++ say "{v}" ++ " }", s!"    Slot{t}::Empty => \{ " ++ say "empty" ++ " }", "}"], out := ["5"] } ]

def enumRoles : List Role := [
  { name := "enum_value", decls := fun n _ => [s!"enum {n} \{ Red, Blue }"], body := fun n _ => [s!"{n} c = {n}::Blue;", say ("{c as int} {c == " ++ n ++ "::Blue} {c == " ++ n ++ "::Red}")], out := ["1 true false"] },
  { name := "enum_payload", decls := fun n _ => [s!"enum {n} \{ Empty, Full(int) }"], body := fun n _ => [s!"{n} s = {n}::Full(5);", "match (s) {", s!"    {n}::Full(v) => \{ " ++ say "{v}" ++ " }", s!"    {n}::Empty => \{ " ++ say "empty" ++ " }", "}"], out := ["5"] },
  { name := "enum_generic", decls := fun n _ => [s!"enum {n}<T> \{ Empty, Full(T) }"], body := fun n _ => [s!"{n}<long> s = {n}::Full(5000000000);", "match (s) {", s!"    {n}::Full(v) => \{ " ++ say "{v}" ++ " }", s!"    {n}::Empty => \{ " ++ say "empty" ++ " }", "}"], out := ["5000000000"] },
  { name := "enum_variant", decls := fun n t => [s!"enum Hue{t} \{ Red, {n}, Blue(int) }"], body := fun n t => [s!"Hue{t} c = Hue{t}::{n};", "match (c) {", s!"    Hue{t}::{n} => \{ " ++ say "named" ++ " }", "    _ => { " ++ say "other" ++ " }", "}"], out := ["named"] },
  { name := "enum_variant_payload", decls := fun n t => [s!"enum Hue{t} \{ Red, {n}(int) }"], body := fun n t => [s!"Hue{t} c = Hue{t}::{n}(8);", "match (c) {", s!"    Hue{t}::{n}(v) => \{ " ++ say "{v}" ++ " }", "    _ => { " ++ say "other" ++ " }", "}"], out := ["8"] } ]

def functionRoles : List Role := [
  { name := "function_call", decls := fun n _ => [s!"int {n}(int x) \{ return x + 1; }"], body := fun n _ => [say ("{" ++ n ++ "(5)}")], out := ["6"] },
  { name := "function_recursive", decls := fun n _ => [s!"int {n}(int x) \{ if (x == 0) \{ return 0; } return x + {n}(x - 1); }"], body := fun n _ => [say ("{" ++ n ++ "(4)}")], out := ["10"] },
  { name := "function_pointer", decls := fun n t => [s!"typedef Change{t} = int*(int);", s!"int {n}(int x) \{ return x + 1; }"], body := fun n t => [s!"Change{t} f = {n};", say "{f(5)}"], out := ["6"] },
  { name := "function_generic", decls := fun n _ => [s!"<T> T {n}(T a, T b) \{ return b; }"], body := fun n _ => [say ("{" ++ n ++ "(3, 4)} {" ++ n ++ "(1.5, 2.5)}")], out := ["4 2.5"] },
  { name := "function_default", decls := fun n _ => [s!"int {n}(int x, int y = 7) \{ return x * 10 + y; }"], body := fun n _ => [say ("{" ++ n ++ "(3)} {" ++ n ++ "(3, 4)}")], out := ["37 34"] },
  { name := "method_read", decls := fun n t => [s!"struct Box{t} \{ int v; }", s!"impl Box{t} \{ int {n}() \{ return self.v; } }"], body := fun n t => [s!"Box{t} b = Box{t}\{v: 5};", say ("{b." ++ n ++ "()}")], out := ["5"] },
  { name := "method_write", decls := fun n t => [s!"struct Box{t} \{ int v; }", s!"impl Box{t} \{ void {n}(int x) \{ self.v = x; } }"], body := fun n t => [s!"Box{t} b = Box{t}\{v: 5};", s!"b.{n}(7);", say "{b.v}"], out := ["7"] },
  { name := "method_static", decls := fun n t => [s!"struct Box{t} \{ int v; }", s!"impl Box{t} \{ static int {n}(int x) \{ return x * 2; } }"], body := fun n t => [say ("{Box" ++ t ++ "::" ++ n ++ "(5)}")], out := ["10"] },
  { name := "method_generic", decls := fun n t => [s!"struct Box{t}<T> \{ T v; }", s!"impl<T> Box{t}<T> \{ T {n}() \{ return self.v; } }"], body := fun n t => [s!"Box{t}<int> b = Box{t}<int>\{v: 5};", s!"Box{t}<string> c = Box{t}<string>\{v: \"x\"};", say ("{b." ++ n ++ "()} {c." ++ n ++ "()}")], out := ["5 x"] },
  { name := "method_interface", decls := fun n t => [s!"interface Show{t} \{ int {n}(); }", s!"struct Part{t} \{ int x; }", s!"impl Part{t} for Show{t} \{ int {n}() \{ return self.x; } }"], body := fun n t => [s!"Part{t} p = Part{t}\{x: 7};", s!"Show{t} s = p;", say ("{s." ++ n ++ "()} {p." ++ n ++ "()}")], out := ["7 7"] },
  { name := "method_bound", decls := fun n t => [s!"interface Show{t} \{ int {n}(); }", s!"struct Part{t} \{ int x; }", s!"impl Part{t} for Show{t} \{ int {n}() \{ return self.x; } }", s!"<T: Show{t}> int ask{t}(T a) \{ return a.{n}(); }"], body := fun _ t => [s!"Part{t} p = Part{t}\{x: 7};", say ("{ask" ++ t ++ "(p)}")], out := ["7"] } ]

def valueRoles : List Role := [
  { name := "field", decls := fun n t => [s!"struct Box{t} \{ int a; int {n}; int z; }"], body := fun n t => [s!"Box{t} b = Box{t}\{a: 1, {n}: 2, z: 3};", s!"b.{n} = b.{n} + 5;", say ("{b.a} {b." ++ n ++ "} {b.z}")], out := ["1 7 3"] },
  { name := "field_generic", decls := fun n t => [s!"struct Box{t}<T> \{ T {n}; }", s!"impl<T> Box{t}<T> \{ T get() \{ return self.{n}; } }"], body := fun n t => [s!"Box{t}<int> b = Box{t}<int>\{{n}: 2};", say ("{b.get()} {b." ++ n ++ "}")], out := ["2 2"] },
  { name := "local", body := fun n _ => [s!"int {n} = 5;", s!"{n} = {n} + 2;", s!"{n}++;", s!"int* p = &{n};", say "{*p}"], out := ["8"] },
  { name := "local_slice", body := fun n _ => [s!"int[] {n} = [1, 2];", s!"{n}.push(3);", s!"{n}[0] = 9;", say ("{" ++ n ++ ".len()} {" ++ n ++ "[0]} {" ++ n ++ "[2]}")], out := ["3 9 3"] },
  { name := "argument", decls := fun n t => [s!"int plus{t}(int {n}, int b) \{ {n} = {n} + 1; return {n} * 10 + b; }"], body := fun _ t => [say ("{plus" ++ t ++ "(3, 4)}")], out := ["44"] },
  { name := "global", decls := fun n _ => [s!"int {n} = 5;"], body := fun n _ => [s!"{n} = {n} + 2;", say ("{" ++ n ++ "}")], out := ["7"] },
  { name := "static_local", decls := fun n t => [s!"int next{t}() \{ static int {n} = 5; {n}++; return {n}; }"], body := fun _ t => [s!"next{t}();", say ("{next" ++ t ++ "()}")], out := ["7"] },
  { name := "constant", decls := fun n _ => [s!"const int {n} = 3;"], body := fun n _ => [s!"int[{n}] xs;", say ("{xs.len()} {" ++ n ++ "}")], out := ["3 3"] },
  { name := "constant_macro", decls := fun n _ => [s!"macro int {n} = 4;"], body := fun n _ => [say ("{" ++ n ++ "}")], out := ["4"] },
  { name := "loop_index", body := fun n _ => ["int sum = 0;", s!"for (int {n} = 0; {n} < 4; {n}++) \{ sum = sum + {n}; }", say "{sum}"], out := ["6"] },
  { name := "for_in", body := fun n _ => ["int[] xs = [3, 4];", "int sum = 0;", s!"for ({n} in xs) \{ sum = sum * 10 + {n}; }", say "{sum}"], out := ["34"] },
  { name := "binding", body := fun n _ => ["Option<int> o = Option::Some(5);", "match (o) {", s!"    Option::Some({n}) => \{ " ++ say ("{" ++ n ++ "}") ++ " }", "    Option::None => { " ++ say "none" ++ " }", "}"], out := ["5"] },
  { name := "lambda", body := fun n _ => [s!"auto {n} = (int x) => x + 1;", say ("{" ++ n ++ "(5)}")], out := ["6"] },
  { name := "lambda_argument", body := fun n _ => [s!"auto f = (int {n}) => {n} + 1;", say "{f(5)}"], out := ["6"] },
  { name := "lambda_capture", body := fun n _ => [s!"int {n} = 7;", s!"auto f = (int x) => x + {n};", say "{f(5)}"], out := ["12"] },
  { name := "alias_struct", decls := fun n t => [s!"struct Box{t} \{ int v; }", s!"impl Box{t} \{ void set(int x) \{ self.v = x; } }", s!"typedef {n} = Box{t};"], body := fun n _ => [s!"{n} b;", "b.set(7);", say "{b.v}"], out := ["7"] },
  { name := "alias_generic", decls := fun n t => [s!"struct Cell{t}<T> \{ T v; }", s!"impl<T> Cell{t}<T> \{ T get() \{ return self.v; } }", s!"typedef {n} = Cell{t}<int>;"], body := fun n t => [s!"{n} b = Cell{t}<int>\{v: 5};", say "{b.get()}"], out := ["5"] },
  { name := "alias_function", decls := fun n t => [s!"int inc{t}(int x) \{ return x + 1; }", s!"typedef {n} = int*(int);"], body := fun n t => [s!"{n} f = inc{t};", say "{f(5)}"], out := ["6"] },
  { name := "namespace", decls := fun n _ => [s!"namespace {n} \{ int near(int x) \{ return x + 1; } const int LIMIT = 9; }"], body := fun n _ => [say ("{" ++ n ++ "::near(5)}")], out := ["6"] },
  { name := "namespace_function", decls := fun n t => [s!"namespace depot{t} \{ int {n}(int x) \{ return x + 1; } }"], body := fun n t => [say ("{depot" ++ t ++ "::" ++ n ++ "(5)}")], out := ["6"] } ]

def roles : List Role := structRoles ++ genericRoles ++ interfaceRoles ++ parameterRoles ++ enumRoles ++ functionRoles ++ valueRoles

/-- `_` を書く場所（名前と、もとの名前 `Name<番号>` から作る名前） -/
def shapes : List (String × (Nat → String)) := [("tail", fun k => s!"Name{k}_"), ("head", fun k => s!"_Name{k}"), ("both", fun k => s!"_Name{k}_"), ("middle", fun k => s!"Na_me{k}"), ("digit", fun k => s!"Name{k}_1")]

def roleCases : List ExecCase := roles.zipIdx.flatMap fun (r, i) => shapes.zipIdx.map fun ((s, f), j) =>
  let k := i * shapes.length + j; let t := s!"{k}x"
  { name := s!"underscore_{r.name}_{s}", decls := r.decls (f k) t, body := r.body (f k) t, expect := r.out.map fun l => .exact l s!"`{f k}` を、`_` の無い名前と同じように扱う" }

end CmVerify.Items.Cm.Call08Underscore
