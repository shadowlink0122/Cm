---
title: Operator Overloading
parent: Tutorials
---

[日本語](../../ja/advanced/operators.html)

# Advanced - Operator Overloading

**Difficulty:** 🔴 Advanced  
**Time:** 30 minutes

## Overview

In Cm, you can overload operators for structs using the `operator` keyword. Operators are defined directly inside `impl T { ... }` blocks.

## Supported Operators

### Comparison Operators

| Operator | Signature | Description |
|----------|-----------|-------------|
| `==`, `!=` | `operator bool ==(T other)` | Equality (`!=` auto-derived) |
| `<`, `>`, `<=`, `>=` | `operator bool <(T other)` | Ordering (`>`, `<=`, `>=` auto-derived) |

### Arithmetic Operators

| Operator | Signature | Description |
|----------|-----------|-------------|
| `+` | `operator T +(T other)` | Addition |
| `-` | `operator T -(T other)` | Subtraction |
| `*` | `operator T *(T other)` | Multiplication |
| `/` | `operator T /(T other)` | Division |
| `%` | `operator T %(T other)` | Remainder |

### Bitwise Operators

| Operator | Signature | Description |
|----------|-----------|-------------|
| `&` | `operator T &(T other)` | Bitwise AND |
| `\|` | `operator T \|(T other)` | Bitwise OR |
| `^` | `operator T ^(T other)` | Bitwise XOR |
| `<<` | `operator T <<(T other)` | Left shift |
| `>>` | `operator T >>(T other)` | Right shift |

> **Note:** `!=` is auto-derived from `==`, and `>`, `<=`, `>=` are auto-derived from `<`.

## Basic Usage

Operators are defined inside `impl T { ... }` blocks:

```cm
struct Vec2 {
    int x;
    int y;
}

impl Vec2 {
    operator Vec2 +(Vec2 other) {
        return Vec2{x: self.x + other.x, y: self.y + other.y};
    }

    operator Vec2 -(Vec2 other) {
        return Vec2{x: self.x - other.x, y: self.y - other.y};
    }

    operator Vec2 *(Vec2 other) {
        return Vec2{x: self.x * other.x, y: self.y * other.y};
    }
}

int main() {
    Vec2 a = Vec2{x: 10, y: 20};
    Vec2 b = Vec2{x: 3, y: 7};

    Vec2 sum = a + b;   // Vec2{13, 27}
    Vec2 diff = a - b;  // Vec2{7, 13}
    Vec2 prod = a * b;  // Vec2{30, 140}
    return 0;
}
```

## Comparison Operators

Comparison operators are defined via `impl T for Eq` / `impl T for Ord`:

```cm
struct Point {
    int x;
    int y;
}

impl Point for Eq {
    operator bool ==(Point other) {
        return self.x == other.x && self.y == other.y;
    }
}

impl Point for Ord {
    operator bool <(Point other) {
        if (self.x != other.x) {
            return self.x < other.x;
        }
        return self.y < other.y;
    }
}

int main() {
    Point p1 = Point{x: 1, y: 2};
    Point p2 = Point{x: 3, y: 4};

    if (p1 == p2) { println("equal"); }
    if (p1 < p2) { println("p1 < p2"); }
    return 0;
}
```

> **Note:** `Eq`/`Ord` are built-in interfaces, so `impl T for Eq` syntax works.

## Arithmetic and Bitwise Operator impl with Interface Names

Arithmetic and bitwise operators also have built-in interfaces, so both `impl T` (inherent form) and `impl T for Add` (interface form) work (v0.17.0). The mapping is `+`=Add, `-`=Sub, `*`=Mul, `/`=Div, `%`=Mod, `&`=BitAnd, `|`=BitOr, `^`=BitXor, `<<`=Shl, `>>`=Shr.

```cm
impl Vec2 for Add {
    operator Vec2 +(Vec2 other) {
        return Vec2{x: self.x + other.x, y: self.y + other.y};
    }
}

impl Vec2 for Sub {
    operator Vec2 -(Vec2 other) {
        return Vec2{x: self.x - other.x, y: self.y - other.y};
    }
}
```

Operator usage and automatic compound-assignment support are identical in both forms. Specifying an undeclared interface name (`impl T for Nope`) is a compile error. An `impl` in the interface form must define the operator of that interface (an empty `impl Vec2 for Add {}` is rejected with `Type 'Vec2' does not implement operator '+' required by interface 'Add'`).

Bounded arithmetic inside generic function bodies (`<T: Add> T sum(T a, T b) { return a + b; }`) works for values of structs that define `+`. Primitive types such as `int` do not satisfy the arithmetic and bitwise bounds (`Add` and so on), so the function cannot be called with values of primitive types (`Type 'int' does not satisfy constraint 'Add' for type parameter 'T' in function 'sum'`). The comparison bound `<T: Ord>` and the unary operator bounds `<T: Neg>` / `<T: BitNot>` (described below) also work with primitive types.

## Comparison operator impls on generic structs

Generic structs can implement the comparison operators (`Eq`/`Ord`) with `impl S<T> for Eq` / `impl S<T> for Ord`. The operator is monomorphized per specialization, and `>`, `<=`, `>=` are derived automatically from the `<` implementation.

```cm
struct Vec2<T> {
    T x;
    T y;
}

impl Vec2<T> for Ord {
    operator bool <(Vec2<T> other) {
        if (self.x < other.x) { return true; }
        if (self.x > other.x) { return false; }
        return self.y < other.y;
    }
}

impl Vec2<T> for Eq {
    operator bool ==(Vec2<T> other) {
        return self.x == other.x && self.y == other.y;
    }
}

int main() {
    Vec2<int> a = Vec2<int>{x: 1, y: 2};
    Vec2<int> b = Vec2<int>{x: 1, y: 3};
    println("{a < b} {a == b}");  // true false
    return 0;
}
```

Arithmetic operator impls on generic structs (e.g. `Add`) are not supported yet because the body's `self.x + other.x` (where `x` is the type parameter `T`) has no numeric bound under the current type checker (only the comparison operators are supported).

## Unary operators on values of a type parameter

To use the unary `-` / `~` on a value of a type parameter inside a generic function body, declare the bound `<T: Neg>` / `<T: BitNot>` (v0.18.0).

```cm
<T: Neg> T negate(T x) {
    return -x;
}

<T: BitNot> T invert(T x) {
    return ~x;
}

int main() {
    println("{negate(5)} {negate(2.5)}");      // -5 -2.5
    println("{invert(5)}");                    // -6

    int imin = -2147483648;
    uint five = 5;
    println("{negate(imin)}");                 // -2147483648
    println("{negate(five)} {invert(five)}");  // 4294967291 4294967290
    return 0;
}
```

- `Neg` is satisfied by numeric types (integer and floating-point types), and `BitNot` by integer types.
- Using the operator without declaring the bound is a compile error (`type parameter 'T' uses operator '-' but no declared bound provides it (declare <T: Neg>)`). When another bound already exists, join them with `+`, as in `<T: Ord + Neg>`.
- Calling the function with a value of a type that does not satisfy the bound is a compile error at the call site (`Type 'string' does not satisfy constraint 'Neg' for type parameter 'T' in function 'negate'`).
- `Neg` and `BitNot` are built-in names that can only be used as bounds. They cannot be implemented for a struct (as in `impl V for Neg`), and structs do not satisfy these bounds.
- Integer unary minus and bitwise NOT wrap in two's complement at the width of the operand type. Negating the minimum value of `int` yields the same value, and for the `uint` value `5`, `-` gives `4294967291` and `~` gives `4294967290`.

## Bitwise Operators

```cm
struct Bits {
    int value;
}

impl Bits {
    operator Bits &(Bits other) {
        return Bits{value: self.value & other.value};
    }

    operator Bits |(Bits other) {
        return Bits{value: self.value | other.value};
    }

    operator Bits ^(Bits other) {
        return Bits{value: self.value ^ other.value};
    }

    operator Bits <<(Bits other) {
        return Bits{value: self.value << other.value};
    }

    operator Bits >>(Bits other) {
        return Bits{value: self.value >> other.value};
    }
}
```

## Compound Assignment Operators

Once a binary operator is defined, the corresponding compound assignment operators (`+=`, `-=`, `*=`, `/=`, `%=`, `&=`, `|=`, `^=`, `<<=`, `>>=`) are automatically available.

```cm
int main() {
    Vec2 v = Vec2{x: 10, y: 20};
    v += Vec2{x: 5, y: 3};   // equivalent to v = v + Vec2{5, 3}
    v -= Vec2{x: 2, y: 1};   // equivalent to v = v - Vec2{2, 1}
    v *= Vec2{x: 3, y: 2};   // equivalent to v = v * Vec2{3, 2}
    return 0;
}
```

## with (Auto-Implementation) vs Explicit

```cm
// All field comparisons are auto-generated
struct Point with Eq, Ord {
    int x;
    int y;
}
```

> 📖 See [with Auto-Implementation](with-keyword.html) for details.

---

**Previous:** [with Auto-Implementation](with-keyword.html)  

---

**Last Updated:** 2026-02-10

---

<!-- nav -->
← Prev: [Advanced - with Keyword (Auto Implementation)](with-keyword.html) | [Contents](index.html) | Next: [Advanced - Function Pointers](function-pointers.html) →
