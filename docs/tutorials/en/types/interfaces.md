---
title: Interfaces
parent: Tutorials
---

[日本語](../../ja/types/interfaces.html)

# Types - Interfaces

**Difficulty:** 🔴 Advanced  
**Time:** 30 minutes

## 📚 What you'll learn

- Interface definition
- Interface implementation (impl)
- Dynamic dispatch and abstraction
- Private methods

---

## What is an Interface?

An interface defines the signature (name, arguments, return type) of methods that a struct must have. This allows different structs to be treated uniformly.

```cm
interface Drawable {
    void draw();
}

interface Printable {
    void print();
}
```

---

## Implementing Interfaces

Use the `impl StructName for InterfaceName` syntax to implement methods.

```cm
struct Circle {
    int radius;
}

impl Circle for Drawable {
    void draw() {
        println("Drawing a circle with radius {self.radius}");
    }
}

struct Square {
    int side;
}

impl Square for Drawable {
    void draw() {
        println("Drawing a square with side {self.side}");
    }
}
```

### About `self`

Inside an interface implementation, `self` is treated as a pointer to the target struct (e.g., `*Circle`). Therefore, you can access and modify fields using `self.field`.

---

## Using Interfaces

### Method Calls

You can call the methods on an instance of a struct that implements the interface.

```cm
int main() {
    Circle c;
    c.radius = 10;
    c.draw();  // Calls Circle's draw
    
    Square s;
    s.side = 5;
    s.draw();  // Calls Square's draw
    
    return 0;
}
```

### Interface Values

A value of a struct that implements an interface can be assigned to a variable of the interface type (and a pointer to such a struct can be assigned to a pointer to the interface). Method calls through the interface type are dispatched at run time to the implementation of the original struct (dynamic dispatch).

```cm
interface Counter {
    void inc();
    int get();
}

struct Tally {
    int n;
}

impl Tally for Counter {
    void inc() { self.n = self.n + 1; }
    int get() { return self.n; }
}

int main() {
    Tally t = Tally{n: 0};

    Counter a = t;             // conversion from a value: wraps a copy of t
    Counter b = a;             // copy of an interface value: shares the same data as a
    a.inc();
    b.inc();
    println("{a.get()} {b.get()} {t.n}");  // 2 2 0

    Counter* p = &t;           // conversion from a pointer: points to t itself
    (*p).inc();
    println("{t.n}");          // 1

    Counter c = t as Counter;  // explicit conversion with as (same result as the implicit one)
    println("{c.get()}");      // 1
    return 0;
}
```

- Converting from a struct value copies the value and then wraps the copy. Changes made through the interface value are not reflected in the original variable.
- Converting from a pointer to a struct (`Counter* p = &t;`) points to the original storage. Changes made through `p` are reflected in the original variable.
- Copying an interface value (`Counter b = a;`) shares the underlying data. Changes made through either one are visible from both.
- An explicit conversion with `as` (`t as Counter`) is also available (v0.18.0). It accepts a value of a struct that implements the interface, a pointer to such a struct, and a value of a type parameter bounded by the interface.
- UEFI and bare metal have no heap, so the copy made by a conversion from a value is valid only inside the function. Uses that take it out of the function (returning it, storing it into a global variable, and so on) are compile errors (see "Lifetime of Interface Values" in the [UEFI bare-metal tutorial](../compiler/native/uefi.html)).

---

## Implementing Multiple Interfaces

A single struct can implement multiple interfaces.

```cm
impl Circle for Printable {
    void print() {
        println("Circle(radius={self.radius})");
    }
}

int main() {
    Circle c;
    c.radius = 10;
    c.draw();
    c.print();
    return 0;
}
```

---

## Private Methods

You can define auxiliary methods that can only be used within impl blocks of the same struct (struct-level visibility, like C++ private; callable from other interface implementations of the same struct). These are not part of the interface signature but are useful for organizing common logic.

```cm
interface Calculator {
    int calculate(int x);
}

struct MyCalc {
    int base;
}

impl MyCalc for Calculator {
    // Only callable from impl blocks of the same struct (struct-level visibility, like C++ private)
    private int helper(int n) {
        return n * 2;
    }
    
    int calculate(int x) {
        // Call private method via self
        return self.helper(x) + self.base;
    }
}
```

---

## Common Mistakes

### ❌ Signature Mismatch

It is a compile error if the return type, the number of parameters, or a parameter type of the implementing method differs from the interface definition.

```cm
interface Foo {
    void bar(int x);
}

struct S {}

impl S for Foo {
    // void bar(string s) { }
    // Error: Method 'bar' of type 'S' does not match the signature declared in interface 'Foo': expected 'void bar(int)', found 'void bar(string)'
    void bar(int x) { }  // OK
}
```

The types must match exactly. A combination of implicitly convertible types, such as implementing a method that returns `int` with `long`, is also treated as a mismatch.

### ❌ Missing Implementation

You must implement all methods declared in the interface. It is a compile error if even one is missing.

```cm
interface Foo {
    void bar(int x);
    int baz();
}

struct S {}

impl S for Foo {
    void bar(int x) { }
}
// Error: Type 'S' does not implement method 'baz' required by interface 'Foo'
```

Defining extra methods that are not in the interface (such as `private` helper methods) in the `impl` block is fine.

### ❌ Comparing Interface Values

Comparing interface values with `==`, `!=`, `<`, and so on is a compile error (v0.18.0). `==` and `!=` on values that contain interface values (arrays, slices, `Option`, and so on) are errors as well. When you need a comparison, compare values obtained through the interface's methods (`Counter` and `Tally` are the definitions from the "Interface Values" section).

```cm
int main() {
    Tally t = Tally{n: 3};
    Counter a = t;
    Counter b = t;

    // if (a == b) { println("same"); }
    // Error: Cannot compare values of interface type 'Counter' with '==': interface values have no built-in equality or ordering (compare values obtained through the interface's methods instead)

    if (a.get() == b.get()) {  // OK: compare values obtained through methods
        println("same count");
    }
    return 0;
}
```

### ❌ Converting an Interface Value Back to Its Original Type

Converting an interface value back to the original struct type with `as` (a downcast) is not supported and is a compile error. Obtain the values you need through the interface's methods.

```cm
int main() {
    Tally t = Tally{n: 3};
    Counter k = t;

    // Tally back = k as Tally;
    // Error: Cannot cast 'Counter' to 'Tally' with 'as': downcasting an interface value (or a pointer to one) to a concrete type, or converting it to another type, is not supported (call the interface's methods instead)

    int n = k.get();  // OK: obtain the value you need through a method
    println("{n}");   // 3
    return 0;
}
```

---

## Practice Problems

### Problem 1: Abstracting Area
Create a `Shape` interface with an `area()` method. Then implement it for `Rectangle` and `Circle` structs.

<details>
<summary>Example Answer</summary>

```cm
interface Shape {
    double area();
}

struct Rectangle {
    double w;
    double h;
}

impl Rectangle for Shape {
    double area() { return self.w * self.h; }
}

struct Circle {
    double radius;
}

impl Circle for Shape {
    double area() { return 3.14159 * self.radius * self.radius; }
}
```
</details>

---

## Next Steps

✅ Can define interfaces  
✅ Can implement interfaces  
✅ Understand usage of self pointer  
⏭️ Next, learn about [Type Constraints](constraints.html)

## Related Links

- [Structs](structs.html) - Inherent Impl
- [Type Constraints](constraints.html) - Constraints using interfaces
- [Generics](generics.html) - Handling abstract types

---

**Previous:** [Generics](generics.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Types - Generics](generics.html) | [Contents](index.html) | Next: [Types - Constraints](constraints.html) →
