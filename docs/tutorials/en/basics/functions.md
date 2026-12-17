---
title: Functions
parent: Tutorials
---

[日本語](../../ja/basics/functions.html)

# Basics - Functions

**Difficulty:** 🟢 Beginner  
**Time:** 20 minutes

## 📚 What you'll learn

- Function definition and calling
- Return values and parameters
- Function overloading
- Default arguments
- Basics of method calls

---

## Basic Function Definition

Functions are defined in the format `ReturnType FunctionName(Parameters) { ... }`.

```cm
int add(const int a, const int b) {  // Parameters won't change, use const
    return a + b;
}

void greet(const string name) {  // name won't be modified
    println("Hello, {name}!");
}

int main() {
    const int sum = add(10, 20);  // Result is immutable
    greet("Alice");
    return 0;
}
```

### Void Functions

If a function does not return a value, specify `void` as the return type.

```cm
void print_hello() {
    println("Hello");
}
```

### Missing return (v0.18.0)

A function with a return value produces a warning when it has a path that reaches the end without a `return`.
The warning is shown by `cm run` and `cm compile` as well as `cm check` (it is an error under `cm check --strict`).

```cm
int sign(int x) {
    if (x > 0) {
        return 1;
    }
    // no return on the x <= 0 path
}
// warning: non-void function 'sign' has a path that falls off the end without returning a value

int main() {
    println("{sign(-1)}");  // 0
    return 0;
}
```

On a path without a `return`, the function returns the zero value of its return type (`0` for `int`, `false` for `bool`, `""` for `string`).
This is the same zero value as a variable declared without an initializer (see [Variables and Types](variables.html)) and is consistent across all backends.
Write a `return` on every path so that the function never returns an unintended value.
A missing return in an `impl` method is not warned about, but the return value is the zero value in the same way.

---

## Parameters (Arguments)

### Pass by Value

In Cm, arguments are passed by value by default.

```cm
void increment(int n) {
    n++;  // Modifies local copy
}

int main() {
    int x = 10;
    increment(x);
    println("{x}");  // 10 (Unchanged)
    return 0;
}
```

### Pass by Pointer

Use pointers to modify the original value.

```cm
void increment(int* n) {
    (*n)++;
}

int main() {
    int x = 10;
    increment(&x);
    println("{x}");  // 11 (Changed)
    return 0;
}
```

### Fixed-Size Array Arguments

A fixed-size array argument (such as `int[3]`) is also passed by value, and the whole array is copied.
Modifying an element in the callee does not change the caller's array (consistent across all backends; js/ts were unified to pass by value in v0.18.0).
To modify the caller's array, take a pointer parameter (`int*`).

```cm
void fill_copy(int[3] xs) {
    xs[0] = 777;  // Modifies the copy (the caller is unaffected)
}

void fill_ptr(int* xs) {
    xs[0] = 777;  // Modifies the caller's array through the pointer
}

int main() {
    int[3] a = [1, 2, 3];
    fill_copy(a);
    println("{a[0]}");  // 1 (Unchanged)
    fill_ptr(a);
    println("{a[0]}");  // 777 (Changed)
    return 0;
}
```

---

## Function Overloading (not supported)

**Free-function overloading is currently not supported.** Defining two functions with the same name and different signatures is a compile error:

```cm
int process(int x) { return x; }
double process(double x) { return x; }
// error: function 'process' is already defined with a different signature
```

Use distinct names per type (e.g. `max_int` / `max_double`).

Note that **constructor overloading** IS supported via the `overload self(...)` syntax (see [Structs](../types/structs.html)). Free-function overloading may be considered in a future version.

---

## Default Arguments

You can set default values for parameters. If omitted during the call, the default value is used.
A default value expression can be a literal, a function call, or a global variable, but it cannot reference other parameters of the same function (default arguments are evaluated at the call site before parameters are bound, so `int f(int a, int b = a)` is a compile error; v0.17.0).

```cm
void log(string message, int level = 1) {
    println("[Level {level}] {message}");
}

int main() {
    log("System started");      // [Level 1] System started
    log("Disk full", 3);        // [Level 3] Disk full
    return 0;
}
```

---

## Method Calls

Functions associated with structs (methods) are called using the `.` operator. Internally, they receive a `self` pointer as the first argument.

```cm
struct Counter {
    int value;
}

impl Counter {
    void increment() {
        self.value++;
    }
}

int main() {
    Counter c;
    c.value = 0;
    c.increment();  // Called as a method
    return 0;
}
```

Details are explained in [Structs](../types/structs.html) and [Interfaces](../types/interfaces.html).

---

## Common Mistakes

### ❌ Defining free functions with the same name

Since free-function overloading is not supported, defining multiple functions with the same name is a compile error.

```cm
int foo(int x) { return x; }
// double foo(double x) { return x; }
// error: function 'foo' is already defined with a different signature
//        (free-function overloading is not supported; use a different name)
```

Use distinct names per type (e.g. `foo_int` / `foo_double`). Constructors can be overloaded with `overload self(...)` (see [Structs](../types/structs.html)).

### ❌ Defining a function twice with the same signature

Defining a function twice with the same signature is also a compile error (v0.18.0; previously no diagnostic was emitted and the first definition was used).

```cm
int answer() { return 1; }
// int answer() { return 2; }
// error: function 'answer' is already defined (duplicate definition; remove one of them or rename it)
```

Remove one of the definitions or give it a different name.

---

## Practice Problems

### Problem 1: Factorial Function
Create a recursive function `factorial(int n)` that calculates the factorial of a given integer.

<details>
<summary>Example Answer</summary>

```cm
int factorial(int n) {
    if (n <= 1) {
        return 1;
    }
    return n * factorial(n - 1);
}

int main() {
    println("5! = {factorial(5)}");
    return 0;
}
```
</details>

---

## Next Steps

✅ Can define and call functions  
✅ Understand that free-function overloading is not supported  
✅ Can use default arguments  
⏭️ Next, learn about [Arrays](arrays.html)

## Related Links

- [Structs](../types/structs.html) - Method definition
- [Interfaces](../types/interfaces.html) - Polymorphism
- [Function Pointers](../advanced/function-pointers.html) - Higher-order functions

---

**Previous:** [Control Flow](control-flow.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Basics - Control Flow](control-flow.html) | [Contents](index.html) | Next: [Basics - Arrays](arrays.html) →
