---
title: Slices
parent: Advanced
---

[日本語](../../ja/advanced/slices.html)

# Slices

**Goal:** learn the growable slice type and its higher-order functions.
**Time:** 20 min
**Level:** 🟡 Intermediate

---

## Overview

The slice type `T[]` is a growable array with mutation operations (push/pop, etc.) and higher-order functions.

---

## Creating Slices

```cm
int main() {
    // Empty slice + push
    int[] xs = [];
    xs.push(10);
    xs.push(20);

    // Literal initialization
    int[] ys = [1, 2, 3];

    // From a fixed-size array (elements are copied)
    int[5] arr = [1, 2, 3, 4, 5];
    int[] zs = arr;

    // Subslices
    int[] mid = arr[1:4];   // [2, 3, 4]
    int[] head = arr[:2];   // [1, 2]
    int[] tail = arr[3:];   // [4, 5]
    return 0;
}
```

### Subslices

A subslice `xs[a:b]` returns a slice holding the elements from index `a` up to but not including `b` (it works on both fixed-size arrays and slices).
Subslices of a slice follow these rules and give the same result on every backend.

- An omitted start means "from the beginning", and an omitted end means "to the end"
- A negative start counts from the end
- The range is clamped to the length of the slice, and an empty range gives an empty slice
- Both `int` and `long` values can be used as indices

```cm
import std::io::println;

int main() {
    int[] zs = [1, 2, 3, 4, 5];

    int[] rest = zs[3:];       // [4, 5] (an omitted end means "to the end")
    int[] all = zs[:];         // [1, 2, 3, 4, 5]
    int[] last2 = zs[-2:];     // [4, 5] (a negative start counts from the end)
    int[] clamped = zs[3:99];  // [4, 5] (the range is clamped to the length)
    int[] none = zs[4:2];      // [] (an empty range gives an empty slice)
    println("{rest.len()} {all.len()} {last2[0]} {clamped.len()} {none.len()}");  // 2 5 4 2 0
    return 0;
}
```

---

## Reading and Writing Elements

```cm
import std::io::println;

int main() {
    int[] xs = [1, 2, 3];
    int a = xs[0];   // read
    xs[1] = 99;      // write
    println("x1={xs[1]}");
    return 0;
}
```

### Default out-of-bounds behavior (unified in v0.18.0)

Out-of-bounds slice access has the same default behavior on every backend.

- Reading an out-of-range or negative index silently returns `0`
- Writing out of range is a harmless no-op; the length and existing elements do not change
- `pop()`/`first()`/`last()` on an empty slice return `0` and leave the length unchanged
- `remove(i)`/`delete(i)` with an out-of-range or negative index does nothing
- To detect out-of-bounds access at runtime, compile with `--sanitize=bounds` (effective at every optimization level)

Slices whose elements are structs, unions, payload-carrying enums or fixed-size arrays follow the same rule: reading an out-of-range or negative index returns the zero value of the element type.

- A struct element becomes a struct with every field at its zero value (`0` for numbers, empty for strings)
- A union element or a payload-carrying enum element becomes the first declared variant with a zero-valued payload
- A fixed-size array element, read as a whole (`int[2] row = cells[i];`), becomes an array with every element at its zero value
- Reading a member (`ps[i].x`) or calling a method on an out-of-range element does not stop the program
- Assigning to a field of an out-of-range element (`ps[i].x = 9;`) and calling a self-mutating method on an out-of-range element do nothing
- `pop()` on an empty slice of structs also returns the zero value of the element type

```cm
import std::io::println;

struct Point {
    int x;
    int y;
}

int main() {
    Point[] ps = [];
    ps.push(Point { x: 1, y: 2 });
    int i = 5;

    Point p = ps[i];                  // out of range: a Point with every field zero
    println("{p.x} {p.y}");           // 0 0
    ps[i].x = 9;                      // an out-of-range write does nothing
    println("{ps.len()} {ps[i].x}");  // 1 0
    return 0;
}
```

The following two cases are outside this rule, and their results differ between backends.
Check the range with `len()` before reading.

- The value obtained from an out-of-range read of a slice of `string`, or from `pop()`/`first()`/`last()` on an empty one (when printed it may be an empty string, `0` or `null`)
- Reading a slice of fixed-size arrays with a second index after an out-of-range first index (`cells[i][j]`)

---

## Slice-Only Methods

In addition to the array methods (see the [Arrays](../basics/arrays.html) method reference), slices provide:

| Method | Returns | Description |
|---|---|---|
| `.push(v)` | `void` | Append an element |
| `.pop()` | `T` | Remove and return the last element |
| `.remove(i)` / `.delete(i)` | `void` | Remove the element at index i |
| `.clear()` | `void` | Remove all elements |
| `.cap()` / `.capacity()` | `int` | Allocated capacity |

```cm
import std::io::println;

int main() {
    int[] xs = [];
    xs.push(10);
    xs.push(20);
    xs.push(30);

    int p = xs.pop();      // 30
    xs.remove(0);          // [20]
    println("len={xs.len()} cap={xs.cap()}");
    xs.clear();            // []
    return 0;
}
```

Any element type works (primitives, string, structs, union types, payload-carrying enums, fixed-size arrays, interfaces, nested slices `T[][]`).
Struct and union elements are stored by value — mutating the source variable after push does not affect the slice.
Payload-carrying enum elements and fixed-size array elements are likewise copied at the time they are stored, so pushing a literal inside a loop gives every element its own value (on every backend).
For interface-valued elements the concrete value is copied when it is converted to the interface type, so mutating a concrete-typed variable after pushing it does not affect the stored element (when you push a variable of the interface type, that variable and the stored element share the same concrete value).
Nested slice elements are likewise stored as a snapshot taken at push time (a deep copy including the data buffer), so growing or mutating the source slice variable afterwards does not affect the stored element (and mutations of the stored element such as `rows[0].push(v)` do not propagate back to the source variable).

---

## Higher-Order Functions

`map` / `filter` / `reduce` / `find` / `findIndex` / `some` / `every` / `forEach` / `sort` / `sortBy` / `reverse` / `first` / `last` are available (shared with fixed-size arrays).

```cm
import std::io::println;

bool is_even(int x) {
    return x % 2 == 0;
}

int main() {
    int[] nums = [1, 2, 3, 4, 5];

    int[] doubled = nums.map((int x) => { return x * 2; });    // [2, 4, 6, 8, 10]
    int[] evens = nums.filter(is_even);                        // [2, 4]
    int total = nums.reduce((int acc, int x) => { return acc + x; }, 0);  // 15
    int found = nums.find(is_even);                            // 2
    bool has_even = nums.some(is_even);                        // true
    bool all_even = nums.every(is_even);                       // false
    println("total={total} found={found}");
    return 0;
}
```

### Method Chaining

Higher-order functions can be chained (lambda parameters require type annotations, and the `reduce` argument order is `reduce(function, initial)`):

```cm
int[10] numbers = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

int total = numbers
    .filter((int x) => { return x % 2 == 0; })  // [2, 4, 6, 8, 10]
    .map((int x) => { return x * x; })          // [4, 16, 36, 64, 100]
    .reduce((int acc, int x) => { return acc + x; }, 0);
// 220
```

Method calls with function arguments (such as `{xs.some(fn)}`) also work directly inside string interpolation.

### Higher-Order Functions on Empty Slices

Calling higher-order functions on an empty slice is safe, and chaining them gives the same result on every backend.

- `map` / `filter` return an empty slice (the returned slice accepts `push` as usual)
- `reduce` returns the initial value unchanged

```cm
import std::io::println;

int main() {
    int[] empty = [];

    int[] doubled = empty.map((int x) => { return x * 2; });
    int total = empty
        .filter((int x) => { return x > 0; })
        .map((int x) => { return x * x; })
        .reduce((int acc, int x) => { return acc + x; }, 100);
    println("len={doubled.len()} total={total}");  // len=0 total=100

    doubled.push(7);  // the empty result accepts push as usual
    println("len={doubled.len()}");                // len=1
    return 0;
}
```

---

## Comparing Slices

`==` / `!=` between slices of numbers or `string` compare the length and the contents of each element.
Two empty slices are equal on every backend however they were produced (an empty literal, the result of a higher-order function, a slice emptied with `pop()`, and so on).

```cm
import std::io::println;

int main() {
    int[] a = [1, 2, 3];
    int[] b = [1, 2, 3];
    int[] c = [1, 2];
    println("{a == b} {a == c} {a != c}");  // true false true

    // Empty slices are equal however they were produced
    int[] lit = [];
    int[] filtered = a.filter((int x) => { return x > 10; });
    int[] popped = [1];
    popped.pop();
    println("{lit == filtered} {lit == popped}");  // true true
    return 0;
}
```

---

## Slices of Structs

```cm
struct Person {
    string name;
    int age;
}

Person[] people = [
    Person { name: "Alice", age: 30 },
    Person { name: "Bob", age: 25 },
    Person { name: "Carol", age: 35 }
];

// Collect names of people aged 30 or older
string[] names = people
    .filter((Person p) => { return p.age >= 30; })
    .map((Person p) => { return p.name; });
// ["Alice", "Carol"]
```

> Backend note: higher-order methods on scalar elements (tiny/short/int/long/float/double and their unsigned variants) work on all backends. Higher-order methods on struct slices (filter/map/...) and their `first()`/`last()` are js/ts-only (they map to JS arrays); on native/jit/wasm they are a compile error (they used to misbehave without any diagnostic). On native/jit struct slices support the basic operations (push/pop/len/indexing/for-in/passing as argument or return value/updating an element field). `first()`/`last()` on slices of `string` or pointers return the first/last element value on every backend. Use `--target=ts` for growable struct data such as web development.

---

## Slices of Union Types

A union element type lets values of different types coexist in one slice.
Since the actual type of each element is not statically known, extract with `as` (extracting as the wrong type stops with a runtime error).

```cm
import std::io::println;

typedef Value = int | string;

int main() {
    Value[] vals = [];
    vals.push(42 as Value);
    vals.push("hello" as Value);

    int n = vals[0] as int;
    string s = vals[1] as string;
    println("n={n} s={s}");
    return 0;
}
```

---

## Passing Fixed-Size Arrays to Slice Parameters

Fixed-size arrays can be passed directly to slice-typed (`T[]`) parameters. The array contents are copied into a heap slice at the call site, so `push` or element assignments in the callee do not affect the caller's array.

```cm
int sum(int[] xs) {
    int s = 0;
    for (int i = 0; i < xs.len(); i++) {
        s = s + xs[i];
    }
    return s;
}

int main() {
    int[3] fixed = [1, 2, 3];
    println("{sum(fixed)}");
    // 6 (a copy is passed; mutations inside sum do not change fixed)
    return 0;
}
```

## Next Steps

- [Arrays](../basics/arrays.html) - array basics and the method reference
- [Lambdas](lambda.html)

---

**Last Updated:** 2026-07-12

---

<!-- nav -->
← Prev: [Advanced - Strings](strings.html) | [Contents](index.html) | Next: [FFI (Foreign Function Interface)](ffi.html) →
