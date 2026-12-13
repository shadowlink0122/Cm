---
title: Scope and Validity (Not Implemented)
parent: Tutorials
---

[日本語](../../ja/types/lifetimes.html)

# Types - Scope and Validity

**Difficulty:** 🔴 Advanced **Time:** 10 minutes

## Current Implementation Status

**Important:** As of Cm v0.11.0, lifetime parameters (`'a`, `'static`, etc.) are **NOT implemented**.

## Scope Rules

A local variable is destroyed at the end of the block in which it is declared.
Code that lets its address escape to a place that outlives the variable is rejected with a compile error.

### Storing into a pointer in an outer scope

The address of a variable declared in an inner block cannot be stored into a pointer declared in an outer scope.

```cm
int main() {
    int* r;
    {
        int x = 5;
        r = &x;  // error: x is destroyed at the end of this block
    }
    return 0;
}
```

This code is rejected with the error `Cannot store reference to 'x' in 'r': 'x' may be dropped while 'r' is still alive`.
The addresses of struct fields (`r = &inner.x;`) and fixed-size array elements (`r = &arr[1];`) are rejected by the same rule.

### Returning the address of a local variable

The address of a local variable or a by-value parameter cannot be returned.
The addresses of struct fields and fixed-size array elements are treated the same way, because they point into the storage of the local variable.

```cm
struct Point { int x; int y; }

int* local_addr() {
    int local = 42;
    return &local;   // error: address of a local variable
}

int* field_addr() {
    Point p = {x: 1, y: 2};
    return &p.x;     // error: address of a field of a local struct
}

int* elem_addr() {
    int[3] arr = [1, 2, 3];
    return &arr[0];  // error: address of an element of a local array
}
```

The error message has the form `Cannot return reference to local variable 'local': variable will be dropped when function returns`, and for a field or an element it shows the name of the underlying variable (`p` or `arr`).

The following addresses point to storage outside the function and can be returned.

- The address of a global variable or a `static` variable
- The address of a field of `self` in a method (`&self.x`)
- The address of a place accessed through a pointer (`&p->x`)

**Note:** Returning the address through another pointer variable (`int* q = &local; return q;`) is not detected.

## Basic Borrowing Rules

Currently implemented borrow checking:

1. **Cannot move while borrowed** - Variables with active pointers cannot be moved
2. **Cannot modify while borrowed** - Assignment to borrowed variables is prohibited

```cm
int main() {
    int x = 100;
    const int* px = &x;  // Borrow x

    // int y = move x;  // Error: Cannot move while borrowed
    // x = 200;         // Error: Cannot modify while borrowed

    return 0;
}
```

## Future Implementation

The following features are planned but currently **NOT implemented**:
- Lifetime parameters (`'a`, `'static`, etc.)
- Lifetime annotations
- Advanced borrow checker

---

**Previous:** [Ownership](ownership.html)

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Types - Ownership and Borrowing](ownership.html) | [Contents](index.html) | Next: [Advanced Features](../advanced/index.html) →
