---
title: Structs
parent: Tutorials
---

[日本語](../../ja/types/structs.html)

# Types - Structs

**Difficulty:** 🟡 Intermediate  
**Time:** 30 minutes

## 📚 What you'll learn

- Struct definition and usage
- Field access
- Constructors
- Nested structs
- Struct arrays

---

## Defining Structs

### Basic Definition

```cm
struct Point {
    int x;
    int y;
}

struct Rectangle {
    int width;
    int height;
    string color;
}

struct Person {
    string name;
    int age;
    double height;
}
```

### Type Size

The size of a struct is the sum of the sizes of all its fields (plus padding).

```cm
struct Point {
    int x;    // 4 bytes
    int y;    // 4 bytes
}
// Total: 8 bytes
```

---

## Initialization

### Field Initialization

```cm
Point p1;
p1.x = 10;
p1.y = 20;

println("Point: ({p1.x}, {p1.y})");
```

### Default Values

When a struct is declared without an initializer and has no constructor, each field starts at the zero value of its type (`0`, `false`, and so on).

```cm
struct Config {
    int timeout;
    bool debug;
}

int main() {
    Config cfg;
    cfg.timeout = 30;
    cfg.debug = false;
    return 0;
}
```

### Struct Literals (Named Initialization)

Listing `field: value` pairs inside braces initializes the fields as part of the declaration.
You can write the type name (`Point{x: 1, y: 2}`) or omit it (`{x: 1, y: 2}`).

```cm
struct Point {
    int x;
    int y;
}

struct Line {
    Point start;
    Point end;
}

int sum(Point p) {
    return p.x + p.y;
}

int main() {
    Point a = Point{x: 1, y: 2};  // literal with the type name
    Point b = {x: 3, y: 4};       // type name omitted (taken from the declared type)
    auto c = Point{y: 6, x: 5};   // fields can be listed in any order

    // Nested literals
    Line l = Line{start: {x: 0, y: 0}, end: {x: 10, y: 20}};

    println("{a.x} {a.y}");          // 1 2
    println("{b.x} {b.y}");          // 3 4
    println("{c.x} {c.y}");          // 5 6
    println("{l.end.x} {l.end.y}");  // 10 20
    println("{sum({x: 1, y: 2})}");  // 3 (also works as a function argument)
    return 0;
}
```

A literal without the type name can be used where the struct type is known: a declared variable type, a function argument, `return`, or an assignment.

The following are compile errors (v0.18.0).

- A field name that is not in the definition (`Point{x: 1, z: 2}`) fails with `Unknown field 'z' in struct 'Point'`.
- Specifying the same field twice (`Point{x: 1, x: 2, y: 3}`) fails with `Field 'x' is specified more than once in the literal of struct 'Point'`.
- An anonymous literal whose type cannot be determined (`auto p = {x: 1, y: 2};`) fails with `Cannot infer the struct type of an anonymous struct literal (write the type name as in 'Name{...}', or declare the type of the variable)`.
  - An anonymous literal written as a method call argument (`acc.sum({x: 1, y: 2})`) fails with the same error, because the type is not propagated to the argument.
  - For method arguments, write the type name, as in `acc.sum(Point{x: 1, y: 2})`.
- Positional initialization without field names (`Point{1, 2}`) is a syntax error: `Expected field name in struct literal (named initialization required)`.

---

## Constructors

### Default Constructor

```cm
struct Point {
    int x;
    int y;
}

impl Point {
    self() {
        self.x = 0;
        self.y = 0;
    }
}

int main() {
    Point origin;  // Initialized to (0, 0)
    println("({origin.x}, {origin.y})");
    return 0;
}
```

### Constructor with Arguments

```cm
impl Point {
    overload self(int x, int y) {
        self.x = x;
        self.y = y;
    }
}

int main() {
    Point p1;           // Default: (0, 0)
    Point p2(10, 20);   // With args: (10, 20)
    return 0;
}
```

### Multiple Constructors

```cm
struct Rectangle {
    int width;
    int height;
}

impl Rectangle {
    // Default: 1x1
    self() {
        self.width = 1;
        self.height = 1;
    }
    
    // Square
    overload self(int size) {
        self.width = size;
        self.height = size;
    }
    
    // Rectangle
    overload self(int w, int h) {
        self.width = w;
        self.height = h;
    }
}

int main() {
    Rectangle r1;        // 1x1
    Rectangle r2(5);     // 5x5
    Rectangle r3(3, 4);  // 3x4
    return 0;
}
```

Multiple constructors are distinguished by the number of parameters.
Constructors that take the same number of parameters and differ only in their types (such as `overload self(long n)` together with `overload self(string s)`) are not supported yet (#422).
On the targets that generate code with LLVM (`jit`, `native`, `wasm`, `baremetal-*` and `uefi`), compilation stops with the error `functions named 'Value__ctor_1' have different parameter or return types: ...`, and on `js` the result is wrong or the program fails at run time.
To build a value differently for each type, use static methods with distinct names.

```cm
struct Value {
    long number;
    string text;
}

impl Value {
    self() {
        self.number = 0;
        self.text = "";
    }

    overload self(long n) {
        self.number = n;
        self.text = "";
    }

    // overload self(string s) { ... }  // not allowed: same number of parameters as self(long n)

    // Build the value with a static method that has its own name
    static Value from_text(string s) {
        return Value{number: 0, text: s};
    }
}

int main() {
    Value a(5);
    Value b = Value::from_text("hello");
    println("{a.number} {b.text}");  // 5 hello
    return 0;
}
```

---

## Implementing Methods

### Inherent Impl

You can define methods directly on a struct without an interface. `self` is treated as a pointer to the struct, allowing modification of fields.

```cm
struct Point {
    int x;
    int y;
}

impl Point {
    // Constructor
    self(int x, int y) {
        self.x = x;
        self.y = y;
    }

    // Method (self becomes *Point automatically)
    void translate(int dx, int dy) {
        // self.x is equivalent to (*self).x (Auto-dereference)
        self.x += dx;
        self.y += dy;
    }

    void print() {
        println("Point({self.x}, {self.y})");
    }
}

int main() {
    Point p(10, 20);
    p.print();      // Point(10, 20)
    
    p.translate(5, 5);   // Modifies state
    p.print();      // Point(15, 25)
    
    return 0;
}
```

### Interface Implementation

Use interfaces when you want to share behavior.

```cm
interface Printable {
    void print();
}

impl Point for Printable {
    void print() {
        println("Point({self.x}, {self.y})");
    }
}
```

---

## Nested Structs

### Struct Fields

```cm
struct Point {
    int x;
    int y;
}

struct Line {
    Point start;
    Point end;
}

int main() {
    Line line;
    line.start.x = 0;
    line.start.y = 0;
    line.end.x = 100;
    line.end.y = 100;
    
    return 0;
}
```

### Nested Type Declarations (struct/enum inside a struct)

You can declare another struct/enum type inside a struct body.
A nested type is an independent type that belongs to the outer type's namespace, and it is referenced from outside with the qualified path `Outer::Inner`.

```cm
struct Outer {
    struct Inner {
        int mem;
    };
    enum Mode {
        FAST,
        SLOW,
    }
    Inner inner;
    Mode mode;
}

int main() {
    Outer o;
    o.inner.mem = 42;            // access through a member chain
    o.mode = Outer::Mode::FAST;  // nested enum values use a qualified chain

    Outer::Inner i;              // use the qualified path outside the struct
    i.mem = 99;
    return 0;
}
```

Nesting depth is arbitrary, so multi-segment paths such as `Outer::Mid::Inner` work as well.
You can also define methods on a nested type with `impl Outer::Inner { ... }`.

### C/C++-Style Single Declarations (declarators)

As in C/C++, you can declare variables or fields together with the type definition.
Anonymous structs/enums require a declarator.

```cm
// Top level: the declarator becomes a zero-initialized global variable
struct {
    struct {
        int mem;
    } str;
} STR;

// Inside a struct body: declarators become fields (comma-separated lists allowed)
struct Outer {
    struct Inner {
        int mem;
    } a, b;
    enum { FAST, SLOW } mode;
};

int main() {
    STR.str.mem = 42;   // anonymous nesting is accessible through member chains
    println(STR.str.mem);

    Outer o;
    o.a.mem = 1;
    o.b.mem = 2;
    return 0;
}
```

**Limitations:**

- Nested type declarations are not allowed inside a generic struct/enum
- Generic parameters are not supported on nested type declarations, and declarators cannot be attached to generic type declarations
- Initializers on declarators (`struct X {} g = ...;`) are not supported (write `X g = ...;` as a separate statement)

---

## Arrays of Structs

```cm
struct Point {
    int x;
    int y;
}

int main() {
    Point[3] points;
    
    points[0].x = 0;
    points[0].y = 0;
    
    points[1].x = 10;
    points[1].y = 20;
    
    // Loop
    for (int i = 0; i < 3; i++) {
        println("Point[{i}]: ({points[i].x}, {points[i].y})");
    }
    
    return 0;
}
```

---

## Copying Structs

### Copy semantics (unified in v0.18.0)

A plain struct copy (`Bag b = a;`) is a shallow copy, and slice fields share their header (the original and the copy see the same data).
For an independent duplicate, use `clone()` from `#[derive(Clone)]` (slice fields are copied one level deep, so changes to the clone do not propagate back).
Both semantics are identical on every backend.

### Pass by Value

```cm
void modify(Point p) {
    p.x = 100;  // Modifies local copy
}

int main() {
    Point p1(10, 20);
    modify(p1);
    println("{p1.x}");  // 10 (Unchanged)
    return 0;
}
```

### Pass by Pointer

```cm
void modify(Point* p) {
    (*p).x = 100;  // Modifies original object
}

int main() {
    Point p1(10, 20);
    modify(&p1);
    println("{p1.x}");  // 100 (Changed)
    return 0;
}
```

---

## Common Mistakes

### ❌ Incorrect Field Names

```cm
struct Point {
    int x;
    int y;
}

Point p;
// p.z = 10;  // Error: Field z does not exist
```

### ❌ Using Uninitialized Fields

```cm
Point p;
// println("{p.x}");  // Warning: Potentially uninitialized
```

### ❌ Direct Comparison

Comparing structs with `==` / `!=` requires an `Eq` implementation. Comparing without one is a compile error (diagnostics tightened in v0.18.0).

```cm
Point p1(10, 20);
Point p2(10, 20);
// if (p1 == p2) { }  // Error: implement Eq (with Eq) for 'Point'
// Solution: struct Point with Eq { ... } / #[derive(Eq)] / implement operator==
```

---

## Practice Problems

### Problem 1: Circle Struct
Create a struct representing a circle and implement a method to calculate its area.

<details>
<summary>Example Answer</summary>

```cm
struct Circle {
    double x;
    double y;
    double radius;
}

interface Shape {
    double area();
}

impl Circle for Shape {
    double area() {
        const double PI = 3.14159;
        return PI * self.radius * self.radius;
    }
}

int main() {
    Circle c;
    c.radius = 5.0;
    
    println("Area: {c.area():.2}");
    return 0;
}
```
</details>

---

## Next Steps

✅ Can define and initialize structs  
✅ Can implement constructors  
✅ Can use nested structs  
⏭️ Next, learn about [Enums](enums.html)

## Related Links

- [Interfaces](interfaces.html) - Method definition
- [Generics](generics.html) - Generic structs
- [Auto Implementation](../advanced/with-keyword.html) - Automatic trait implementation

---

**Previous:** [Functions](../basics/functions.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Type System](index.html) | [Contents](index.html) | Next: [Types - Enums](enums.html) →
