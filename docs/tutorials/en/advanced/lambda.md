---
title: Lambda Expressions
parent: Advanced
---

[日本語](../../ja/advanced/lambda.html)

# Lambda Expressions

**Goal:** Learn how to use lambda expressions (anonymous functions) in Cm.  
**Time:** 15 minutes  
**Difficulty:** 🟡 Intermediate

---

## Overview

A lambda expression lets you define a function inline.

---

## Basic Syntax

```cm
int main() {
    // Basic form: (typed parameter list) => { statements } or (typed parameter list) => expression
    int*(int) double_it = (int x) => { return x * 2; };

    // Example: expression form without a block (no explicit return)
    int*(int) triple = (int x) => x * 3;

    println("{double_it(5)}");  // 10
    println("{triple(5)}");     // 15
    return 0;
}
```

---

## Usage

### Assigning to a Variable

```cm
// Assign to a function-pointer variable of type ReturnType*(ParamTypes)
int*(int) double_it = (int x) => { return x * 2; };
const int result = double_it(5);  // 10
```

### Passing to Higher-Order Functions

```cm
int[5] arr = [1, 2, 3, 4, 5];

// Use a lambda with map
int[] doubled = arr.map((int x) => x * 2);   // [2, 4, 6, 8, 10]

// Use a lambda with filter
int[] evens = arr.filter((int x) => x % 2 == 0);   // [2, 4]

// Use a lambda with reduce (fold starting from 0)
int total = arr.reduce((int acc, int x) => acc + x, 0);   // 15
```

---

## Type Inference

Parameter types are not inferred and must always be written explicitly (`(x) => ...` is a syntax error).
The return type of an expression-form lambda, however, is inferred from the expression:

```cm
// The return type is inferred as int from the expression x * 2
int*(int) double_it = (int x) => x * 2;
```

---

## Multiple Parameters

```cm
int*(int, int) add = (int a, int b) => { return a + b; };

println("{add(3, 4)}");  // 7
```

---

## No Return Value

```cm
void*(int) print_it = (int x) => {
    println("Value: {x}");
};

print_it(42);  // "Value: 42"
```

---

## Common Patterns

### Callbacks

```cm
void process(int*(int) callback, int value) {
    println("{callback(value)}");
}

int main() {
    process((int x) => x + 100, 5);  // 105
    return 0;
}
```

### Custom Sort Comparison

```cm
int[4] a = [3, 1, 4, 2];

// Pass a comparison lambda to sortBy for descending order (sort() takes no arguments and is ascending only)
int[] desc = a.sortBy((int x, int y) => y - x);   // [4, 3, 2, 1]
```

---

## Closure captures are value copies (read-only)

When a lambda refers to an outer variable, that variable is **captured by value (copied)**.
Writing to the copy would never affect the original variable, so assignments, compound assignments, and increments/decrements targeting a captured variable are compile errors (writes to struct members or array elements of a captured variable are rejected as well).

```cm
int x = 1;
const void*() f = () => {
    x = 42;  // error: Cannot assign to captured variable 'x' inside a closure
};
```

To mutate an outer variable, capture a pointer and write through it (the copied pointer still points at the original variable, so the write propagates).

```cm
int x = 1;
int* px = &x;
const void*() f = () => { *px = 42; };  // OK: writes through a pointer propagate
f();
println("{x}");  // 42
```

### Which variables are captured (v0.18.0)

Whether a name is captured is decided by whether it refers to an outer variable at the point where the lambda body uses it.

- Using a local variable or parameter of the enclosing function, or a global variable, in the body captures it
- This holds anywhere in the body: inside string interpolation (`"{x}"`), `match`, method-call arguments, slice ranges, and nested lambdas
- The lambda's own parameters and the local variables declared in its body are not captures
- Captured values are copied from the outer variables each time the closure is called, using their values at that moment

```cm
int base = 10;
const int*(int) calc = (int v) => {
    int t = v * 2;            // v and t belong to the lambda itself (not captures)
    println("base={base}");  // base inside string interpolation is captured too
    return t + base;
};
println("{calc(3)}");  // base=10, then 16
base = 20;
println("{calc(3)}");  // base=20, then 26 (the value at call time is used)
```

Within the same function, a lambda parameter or a body-local variable cannot reuse the name of a variable that is already visible outside the lambda (compile error).

```cm
int x = 1;
const int*(int) f = (int x) => x * 2;  // error: Variable 'x' is already declared in an enclosing scope
```

### Capturing a struct with a destructor (v0.18.0)

Capturing a struct that has a destructor by value makes a shallow copy that shares the original's resources, so it is reported as an [implicit copy](../types/ownership.html) warning (an error under `cm check --strict` / `cm lint --strict`).

- The closure never runs the destructor of a captured value (the destructor runs exactly once, when the outer scope that owns the value ends)
- To avoid the warning, capture a pointer to the struct

```cm
struct Res {
    int id;
}

impl Res {
    ~self() {
        println("dtor {self.id}");
    }
}

int main() {
    Res r = Res{id: 1};
    const int*() f = () => r.id + 100;   // warning: implicit copy of 'Res' which has a destructor
    Res* p = &r;
    const int*() g = () => p->id + 100;  // OK: capture a pointer
    println("{f()} {g()}");              // 101 101
    println("end");
    return 0;                            // dtor 1 is printed exactly once here
}
```

A captured variable also cannot be moved with `move` inside the closure (a compile error regardless of its type, because the outer scope still owns the value and the closure may be called more than once).

```cm
int n = 3;
const int*() f = () => {
    int m = move n;  // error: Cannot move captured variable 'n' inside a closure
    return m;
};
```

---

## Capturing closure bindings are fixed at declaration

A lambda that captures outer variables (a capturing closure) can be bound to a variable **only by its declaration initializer**.
Reassigning a variable that holds a capturing closure, or assigning a capturing closure to an already-declared variable, is a compile error (the closure binding is fixed at declaration, so allowing reassignment would keep calling the closure bound before the reassignment).

```cm
int two = 2;
int three = 3;
int*(int) f = (int x) => { return x * two; };  // OK: bound by the declaration initializer
f = (int x) => { return x * three; };  // error: Cannot reassign variable 'f' that holds a capturing closure
```

Declare a new variable when you need a different closure.
Note that lambdas without captures are plain function pointers and can be reassigned freely.

A variable that holds a capturing closure also cannot be **captured by another lambda** (closures lose their captured environment when captured as values).

```cm
int base = 7;
const int*(int) g = (int x) => { return x + base; };
const int*(int) h = (int x) => { return g(x); };  // error: Cannot capture the capturing closure 'g' in another lambda
```

When lambdas are nested and only the inner lambda uses a variable that holds a capturing closure (`g` in the example above), the same error is reported.
When the inner lambda only uses an ordinary variable of the enclosing function, the outer lambda transitively captures that variable as well, so the code works correctly (v0.18.0).

```cm
int a = 5;
const int*() outer = () => {
    const int*() inner = () => a + 1;  // only the inner lambda uses a
    return inner();
};
println("{outer()}");  // 6
```

Use capturing closures in one of the following forms.

- Calling them directly through the declared variable
- Passing them directly to builtin higher-order methods such as `map`/`filter`
- Calling a lambda expression immediately (v0.18.0; the `((int x) => x + n)(1)` form)
- Calling them directly through a variable copied by a declaration initializer (v0.18.0; the target of `auto g = f;` is treated as the same closure as the source)

```cm
int n = 7;
int v = ((int x) => x + n)(1);  // immediate call
const int*(int) f = (int x) => x + n;
auto g = f;                     // copy by a declaration initializer
println("{v} {g(1)}");          // 8 8
int[3] arr = [1, 2, 3];
int[] added = arr.map(g);       // [8, 9, 10]
```

A capturing closure also **cannot be returned from a function** (v0.18.0; returning it by value would lose its capture environment, so the type checker rejects it).

```cm
int*(int) make_adder(int n) {
    return (int x) => { return x + n; };  // error: Cannot return a capturing closure
}
```

An expression-form lambda whose value is a capturing closure (`() => (int x) => x + n`) is rejected with the same error.
Returning a non-capturing lambda remains allowed.

Besides `return`, every other way of moving a capturing closure elsewhere as a value is a compile error, because the capture environment would be lost (v0.18.0).

- Passing it as an argument to a function, method, constructor, or generic function
- Storing it in a struct field or an array element (assignment, struct literal, array literal, or `push` to a slice)
- Storing it in an enum payload (including `Option` and `Result`) or a union
- Using it as a branch value of a conditional operator or a `match` expression (including calls through such an expression, as in `(c ? f : g)(x)`)
- Binding it to a global or `static` variable
- Casting it with `as` (`f as void*` or `f as int*(int)`)

A closure variable prefixed with `&` (`&f`) and a variable that received the closure through `move` follow the same rules, so they cannot be taken out through these routes or `return` either.

```cm
int apply(int*(int) fn, int v) {
    return fn(v);
}

int main() {
    int k = 5;
    bool c = true;
    const int*(int) f = (int x) => x + k;
    const int*(int) g = (int x) => x - k;
    int a = apply(&f, 1);       // error: Cannot pass a capturing closure to function parameter 1 of 'apply'
    int b = (c ? f : g)(10);    // error: Cannot use a capturing closure as a branch of a conditional or match expression
    void* p = f as void*;       // error: Cannot cast a capturing closure to '*void'
    int d = c ? f(10) : g(10);  // OK: call each closure directly in its branch
    return 0;
}
```

A lambda without captures is a plain function pointer, so it can be passed as an argument, stored in a struct field, returned, and cast.

## Local variables in statement bodies (v0.18.0)

A statement-form lambda body can declare and use local variables.
The return type is inferred from the first value-bearing `return` in execution order.

```cm
int*(int) f = (int x) => {
    int d = x * 2;
    return d;  // OK: a body-local variable can be returned
};
```

---

## Next Steps

- [Function Pointers](function-pointers.html) - More about functions
- [Slices](slices.html) - More about higher-order functions

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Advanced - Function Pointers](function-pointers.html) | [Contents](index.html) | Next: [Advanced - String Operations](strings.html) →
