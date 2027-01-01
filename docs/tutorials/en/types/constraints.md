---
title: Constraints
parent: Tutorials
---

[日本語](../../ja/types/constraints.html)

# Types - Constraints

**Difficulty:** 🔴 Advanced  
**Time:** 30 minutes

## Basic Constraints

```cm
interface Comparable<T> {
    operator bool <(T other);
}

<T: Comparable> T min(T a, T b) {
    return a < b ? a : b;
}
```

## AND Bounds

```cm
<T: Eq + Ord> T clamp(T value, T min_val, T max_val) {
    if (value < min_val) { return min_val; }
    if (value > max_val) { return max_val; }
    return value;
}
```

## OR Bounds

```cm
<T: Numeric | Stringable> void display(T value) {
    println("{value}");
}
```

## where Clause

```cm
<T, U> Pair<T, U> make_pair(T first, U second)
where T: Clone, U: Clone {
    Pair<T, U> p;
    p.first = first.clone();
    p.second = second.clone();
    return p;
}
```

## Built-in Interfaces

```cm
// Eq - Equality comparison
interface Eq<T> {
    operator bool ==(T other);
}

// Ord - Order comparison
interface Ord<T> {
    operator bool <(T other);
}

// Clone - Cloning
interface Clone {
    Self clone();
}
```

There are also built-in bounds for unary operators (v0.18.0). They are names that can only be used as bounds and cannot be implemented for a struct with `impl`.

| Bound | Operator it enables | Types that satisfy it |
|-------|---------------------|-----------------------|
| `Neg` | Unary `-x` | Numeric types (integer and floating-point types) |
| `BitNot` | Unary `~x` | Integer types |

```cm
<T: Neg> T negate(T x) {
    return -x;
}

<T: BitNot> T invert(T x) {
    return ~x;
}

int main() {
    println("{negate(5)} {negate(2.5)}");  // -5 -2.5
    println("{invert(5)}");                // -6
    return 0;
}
```

See [Operator Overloading](../advanced/operators.html) for the diagnostics reported when the bound is not declared.

---

**Previous:** [Interfaces](interfaces.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Types - Interfaces](interfaces.html) | [Contents](index.html) | Next: [Types - Ownership and Borrowing](ownership.html) →
