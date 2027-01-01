---
title: Generics
parent: Tutorials
---

[日本語](../../ja/types/generics.html)

# Types - Generics

**Difficulty:** 🔴 Advanced  
**Time:** 35 minutes

## Generic Functions

```cm
<T> T identity(T value) {
    return value;
}

int main() {
    int i = identity(42);
    double d = identity(3.14);
    string s = identity("Hello");
    return 0;
}
```

## Type Inference

```cm
<T> T max(T a, T b) {
    return a > b ? a : b;
}

int main() {
    int i = max(10, 20);
    double d = max(3.14, 2.71);
    return 0;
}
```

## Generic Structs

```cm
struct Box<T> {
    T value;
}

int main() {
    Box<int> int_box;
    int_box.value = 42;
    
    Box<string> str_box;
    str_box.value = "Hello";
    
    return 0;
}
```

## Multiple Type Parameters

```cm
struct Pair<T, U> {
    T first;
    U second;
}

<T, U> Pair<T, U> make_pair(T first, U second) {
    Pair<T, U> p;
    p.first = first;
    p.second = second;
    return p;
}

int main() {
    Pair<int, string> p = make_pair(1, "one");
    return 0;
}
```

## Type Inference from Pointer and Array Arguments

When a type parameter appears inside a pointer (`T*`) or array (`T[]`) argument, `T` is inferred from the corresponding part of the actual argument type.

```cm
<T> void swap(T* a, T* b) {
    T tmp = *a;
    *a = *b;
    *b = tmp;
}

<T> T first(T[] xs) {
    return xs[0];
}

int main() {
    int a = 1;
    int b = 2;
    swap(&a, &b);           // T=int (inferred from the int* of &a/&b)
    println("{a} {b}");     // 2 1

    int[] xs = [10, 20, 30];
    println("{first(xs)}"); // 10
    return 0;
}
```

## Type Inference from Function Pointer Signatures

When a type parameter appears in the signature of a function pointer argument (its return type or parameter types), it is inferred from the signature of the lambda or named function you pass (v0.18.0).

```cm
import std::io::println;

<T, U> U[] mapv(T[] xs, U*(T) f) {
    U[] out = [];
    for (int i = 0; i < xs.len(); i++) {
        out.push(f(xs[i]));
    }
    return out;
}

int main() {
    int[] xs = [1, 2, 3];
    double[] ds = mapv(xs, (int x) => x * 0.5);  // T=int, U=double (inferred from the lambda's return type)
    println("{ds[0]} {ds[1]} {ds[2]}");          // 0.5 1 1.5
    return 0;
}
```

Explicit type arguments (`mapv<int, double>(xs, f)`) take precedence over inference. A call where a type parameter appearing in an argument position cannot be inferred (for example, passing `null` as the function pointer argument) is a compile error (`Cannot infer type parameter 'U' in call to generic function 'mapv'`).

## Type Parameter Bindings and Argument Conversions

Each type parameter is bound to a single type within one call. Passing arguments whose types cannot be converted to each other for the same type parameter is a compile error (v0.18.0).

```cm
<T> T second(T a, T b) {
    return b;
}

<T> void copy_to(T* dst, T* src) {
    *dst = *src;
}

struct Point { int x; int y; }

int main() {
    double half = 0.5;
    int n = 7;
    double d = second(half, n);         // T=double (n is converted to double)
    println("{d}");                     // 7

    long big = 3000000000;
    long m = second(1, big);            // T=long (decided by the variable big, not by the literal 1)
    println("{m}");                     // 3000000000

    Point p = Point{x: 9, y: 9};
    Point q = second(p, {x: 1, y: 2});  // the anonymous struct literal is inferred with T=Point as its expected type
    println("{q.x} {q.y}");             // 1 2

    // int x = second(1, "two");
    // Error: Conflicting types for type parameter 'T' in call to generic function 'second': 'int' from argument 1, but 'string' from argument 2

    // int a = 1;
    // long b = 2;
    // copy_to(&a, &b);
    // Error: Conflicting types for type parameter 'T' in call to generic function 'copy_to': 'int' from argument 1, but 'long' from argument 2
    return 0;
}
```

- Implicit conversions happen only where the parameter type is the type parameter itself (`T a`). The rules are the same as for arguments of ordinary functions, and a narrowing conversion such as `double` to `int` produces a warning (an error with `--strict`).
- Where the type parameter appears inside another type, such as `T*`, `T[]`, `Box<T>`, or a function pointer signature, values cannot be converted, so the types must match.
- Numeric literals and `null` determine a binding only when no other argument does.
- Anonymous struct literals (`{x: 1, y: 2}`), and array literals made only of literals (`[1, 2]`) passed in a `T[]` position, are inferred with the binding decided by the other arguments as their expected type.
- A mismatch between explicit type arguments and the actual arguments is also an error (`second<int>(1, "two")` reports `Conflicting types for type parameter 'T' in call to generic function 'second': explicitly specified as 'int', but 'string' from argument 2`).

## Generic Collections and RAII

Generic collections (like `Vector<T>`) have `self()` constructors and `~self()` destructors.

```cm
import std::collections::vector::*;

struct TrackedObject {
    int id;
}

impl TrackedObject {
    ~self() {
        println("~TrackedObject({self.id})");
    }
}

int main() {
    {
        Vector<TrackedObject> objects();  // Constructor call
        objects.push(TrackedObject { id: 100 });
        objects.push(TrackedObject { id: 200 });
        // On scope exit:
        // 1. ~Vector() is called
        // 2. ~TrackedObject() is called for each element
    }
    return 0;
}
```

**Output:**
```
~TrackedObject(100)
~TrackedObject(200)
```

A declaration without an initializer (`Vector<int> v;`) also calls the zero-argument constructor `self()` implicitly (v0.18.0). The result is the same as the parenthesized form (`Vector<int> v();`).

```cm
import std::collections::vector::*;

int main() {
    Vector<int> v;    // the zero-argument constructor is called implicitly
    v.push(10);
    v.push(20);

    Vector<int> w();  // the parenthesized form gives the same result
    w.push(10);
    w.push(20);

    println("{v.len()} {w.len()}");  // 2 2
    return 0;
}
```

---

**Previous:** [typedef](typedef.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Types - typedef](typedef.html) | [Contents](index.html) | Next: [Types - Interfaces](interfaces.html) →

## Constructing Generic Structs with Literals

Type arguments are inferred from the declared type, so struct literals can be written without them (v0.17.0).

```cm
struct Box<T> { T v; }
struct Pair<A, B> { A first; B second; }

Box<int> b = Box{v: 7};                            // bare-name literal (inferred)
Pair<int, string> p = {first: 7, second: "seven"}; // anonymous literal (inferred)

Box<int> b2 = Box<int>{v: 7};                       // explicit type arguments
```

Explicit type arguments in literals (`Box<int>{v: 7}`) are also allowed (v0.17.0); the actual type arguments are still determined by inference from the field values. Field-by-field assignment (`Box<int> b; b.v = 7;`) also keeps working.

## Structs with Nested Specializations as Type Arguments

A generic specialization can be passed as a type argument of another generic. Inner literal types are also inferred from the declared type.

```cm
struct Box<T> { T v; }
struct Pair<A, B> { A first; B second; }

Pair<Box<int>, Box<string>> nested = Pair { first: Box { v: 42 }, second: Box { v: "deep" } };
println("{nested.first.v} {nested.second.v}");  // 42 deep

Box<Pair<int, string>> outer = Box { v: Pair { first: 5, second: "inner" } };
println("{outer.v.first} {outer.v.second}");    // 5 inner
```

The closing `>>` of nested type arguments can also be written as-is in expressions (v0.18.0; previously a space like `Box<Box<int> >` was required).
This works in type-qualified struct literals, static method calls, and generic function calls.

```cm
Box<Box<int>> bb = Box<Box<int>>{v: Box<int>{v: 7}};  // OK: >> without a space
Box<Box<int>> made = Box<Box<int>>::new(Box<int>{v: 7});  // OK: nested type-argument substitution in static calls also resolves correctly
```

Inside a generic function body you can also write nested static method calls that contain type parameters, such as `Box<Box<T>>::new(...)` (v0.18.0).

```cm
struct Box<T> { T v; }

impl<T> Box<T> {
    static Box<T> new(T v) { return Box<T>{v: v}; }
}

<T> Box<Box<T>> wrap_twice(T x) {
    Box<T> inner = Box<T>::new(x);
    return Box<Box<T>>::new(inner);  // nested static method call containing a type parameter
}

int main() {
    Box<Box<int>> bi = wrap_twice(42);
    Box<Box<string>> bs = wrap_twice("deep");
    println("{bi.v.v} {bs.v.v}");  // 42 deep
    return 0;
}
```
