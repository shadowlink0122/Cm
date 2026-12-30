---
title: Function Pointers
parent: Tutorials
---

[日本語](../../ja/advanced/function-pointers.html)

# Advanced - Function Pointers

**Difficulty:** 🔴 Advanced  
**Time:** 25 minutes

## Declaration

```cm
int add(int a, int b) {
    return a + b;
}

int multiply(int a, int b) {
    return a * b;
}

int main() {
    int*(int, int) op;

    op = add;
    int result1 = op(10, 20);
    
    op = multiply;
    int result2 = op(10, 20);
    
    return 0;
}
```

## Higher-Order Functions

```cm
int apply(int*(int, int) fn, int x, int y) {
    return fn(x, y);
}

int max(int a, int b) {
    return a > b ? a : b;
}

int min(int a, int b) {
    return a < b ? a : b;
}

int main() {
    int max_val = apply(max, 10, 5);
    int min_val = apply(min, 10, 5);
    return 0;
}
```

### Calling a Function Pointer Produced by an Expression

A function pointer that comes from an expression such as a return value cannot be called directly, so assign it to a variable first, then call it.

```cm
int*(int, int) getop() {
    return max;
}

// Portable: bind to a variable, then call
int*(int, int) f = getop();
int r = f(10, 5);
```

Calling it directly without binding, as in `getop()(10, 5)` or `fs[0](10, 5)` (a function-pointer array element), is a compile error, and a diagnostic tells you to bind to a variable first (this is the intended behavior, not a missing feature).
The js/ts targets currently accept this form.
Calling a function pointer returned by a method call in place, as in `ops.pick()(10, 5)`, is handled the same way (v0.18.0).
Calling a lambda expression immediately (`((int x) => x * 2)(21)`) and calling a parenthesized function-pointer field (`(h.f)(10, 5)`) work directly on all targets.

## Void Return Type

```cm
void print_upper(string s) {
    println(s.toUpperCase());
}

void print_lower(string s) {
    println(s.toLowerCase());
}

int main() {
    void*(string) printer;

    printer = print_upper;
    printer("Hello");
    
    printer = print_lower;
    printer("WORLD");
    
    return 0;
}
```

---

**Previous:** [Operator Overloading](operators.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Advanced - Operator Overloading](operators.html) | [Contents](index.html) | Next: [ラムダ式](lambda.html) →
