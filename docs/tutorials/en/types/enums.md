---
title: Enums
parent: Tutorials
---

[日本語](../../ja/types/enums.html)

# Types - Enums

**Difficulty:** 🟡 Intermediate  
**Time:** 20 minutes

## 📚 What you'll learn

- Defining Enums
- Accessing members
- Explicit integer values
- Using with switch/match

---

## Defining Enums

An Enum (enumeration) is a way to define a set of named constants.

```cm
enum Status {
    Ok,
    Error,
    Pending
}

int main() {
    Status s = Status::Ok;
    
    if (s == Status::Ok) {
        println("Success!");
    }
    return 0;
}
```

### Values and Auto-increment

Members are assigned integer values automatically starting from 0. You can also provide explicit values.

```cm
enum Color {
    Red = 1,
    Green = 2,
    Blue = 4
}

enum Direction {
    North,      // 0
    East,       // 1
    South = 10,
    West        // 11 (10 + 1)
}

int main() {
    println("North: {Direction::North as int}"); // 0
    println("South: {Direction::South as int}"); // 10
    return 0;
}
```

---

## Enums with Associated Data (Tagged Unions)

**Since v0.13.0**

Cm supports enums where each variant can hold associated data (Tagged Unions).

> **Important:** Each variant can hold **only one field**. Use structs to wrap multiple values.

### Basic Definition

```cm
enum Message {
    Quit,                  // No data
    Write(string),         // Single value
    Code(int)              // Single value
}

int main() {
    Message m1 = Message::Quit;
    Message m2 = Message::Write("Hello");
    Message m3 = Message::Code(404);
    return 0;
}
```

### ⚠️ Multiple fields? Use a struct

```cm
// ❌ Invalid: variants cannot hold multiple fields
// enum Shape {
//     Rectangle(int, int),  // Compile error
// }

// ✅ Correct: wrap in a struct
struct Rect { int w; int h; }
struct Color { int r; int g; int b; }

enum Shape {
    Circle(int),         // radius
    Rectangle(Rect),     // struct for multiple values
    Colored(Color),      // RGB via struct
    Point                // no data
}
```

### Destructuring with match

Extract associated data using the `match` expression.

```cm
struct Rect { int w; int h; }

enum Shape {
    Circle(int),
    Rectangle(Rect),
    Point
}

void describe_shape(Shape s) {
    match (s) {
        Shape::Circle(r) => println("Circle with radius {r}"),
        Shape::Rectangle(rect) => println("Rectangle {rect.w}x{rect.h}"),
        Shape::Point => println("A point"),
    }
}

int main() {
    Shape c = Shape::Circle(5);
    describe_shape(c);  // Circle with radius 5

    Rect r = Rect { w: 10, h: 20 };
    Shape rect = Shape::Rectangle(r);
    describe_shape(rect);  // Rectangle 10x20
    return 0;
}
```

### Writing Unit Variants as Values

A variant without data in an enum with associated data (such as `Opt::None`; a "unit variant" below) is a value of that enum type.
You can write it directly wherever a value is expected, without binding it to a variable first: function arguments, array literal elements, ternary branches, `auto` initialization, and so on (v0.18.0).

```cm
enum Opt {
    None,
    Some(int)
}

int unwrap_or(Opt o, int fallback) {
    return match (o) {
        Opt::Some(v) => v,
        Opt::None => fallback,
    };
}

int main() {
    // Function argument
    println("{unwrap_or(Opt::None, 7)}");    // 7

    // Array literal element
    Opt[] xs = [Opt::Some(1), Opt::None];
    println("{unwrap_or(xs[1], -1)}");       // -1

    // Ternary branch
    bool has = false;
    Opt t = has ? Opt::Some(9) : Opt::None;
    println("{unwrap_or(t, 0)}");            // 0

    // auto initialization (inferred as Opt)
    auto n = Opt::None;
    println("{n == Opt::None}");             // true
    return 0;
}
```

The following are compile errors (v0.18.0).

- Passing a unit variant where an `int` is expected
  - `int k = Opt::None;` fails with `Type mismatch in variable declaration 'k': expected 'int', got 'Opt'`.
  - Members of an enum that has no data-carrying variant at all (such as `enum Status { Ok, Error }`) can still be used as `int`.
- Writing the bare name of a data-carrying variant as a value
  - `Opt o = Opt::Some;` fails with `Enum variant 'Opt::Some' has a payload and cannot be used without arguments (construct it as 'Opt::Some(...)')`.
  - Construct the value with an argument, as in `Opt::Some(1)`.
  - The bare name is allowed only in `==` / `!=` against a value of the same enum (it compares the tag only; see "Equality" below).

For a generic enum (the built-in `Option<T>`, or a user-defined `enum Maybe<T>`), the variant name alone does not determine the type arguments of a unit variant.

- Where the type is known — a variable declaration with a written type (`Option<int> o = Option::None;`), a function argument, or `return` — you can write it directly in the same way.
- Where the type is not known, as in `auto x = Option::None;`, it is inferred as `int` without a compile error and cannot be used as an enum value (declare the variable with its type instead).

### Equality (==)

Comparing two payload-carrying enums with `==` / `!=` performs a structural comparison of both the tag and the payload (no `Eq` implementation required; semantics unified across all backends in v0.18.0).

```cm
enum Opt {
    None,
    Some(int)
}

int main() {
    Opt a = Opt::Some(5);
    Opt b = Opt::Some(6);
    println("{a == b}");          // false (same tag, different payload)
    println("{a == Opt::Some}");  // true (comparing against a variant name checks the tag only)
    return 0;
}
```

The payload is compared by content, according to the type of each variant.

- A `string` payload is compared by its text (separately built strings are equal when their contents match).
- A struct payload is compared field by field, and a dynamic slice payload with numeric elements (such as `int[]`) is compared by length and elements.

```cm
enum Msg {
    Quit,
    Text(string)
}

int main() {
    string part = "ab";
    Msg a = Msg::Text("abc");
    Msg b = Msg::Text(part + "c");
    println("{a == b}");  // true (separately built strings with the same content)
    println("{a != b}");  // false
    return 0;
}
```

---

## Enum Methods (inherent impl)

Like structs, enums can have methods defined in an `impl` block (v0.17.0). Both plain enums and enums with associated data are supported, and `match (self)` is the idiomatic way to branch on variants.

```cm
enum Color { Red, Green, Blue }

impl Color {
    string name() {
        return match (self) {
            Color::Red => "red",
            Color::Green => "green",
            Color::Blue => "blue",
        };
    }
    bool is_warm() { return self == Color::Red; }
}

enum Shape { Circle(int), Square(int) }

impl Shape {
    int area10() {
        return match (self) {
            Shape::Circle(r) => r * r * 3,
            Shape::Square(s) => s * s,
        };
    }
}

int main() {
    Color c = Color::Green;
    println("{c.name()} {c.is_warm()}");   // green false
    Shape s = Shape::Square(4);
    println("{s.area10()}");               // 16
    return 0;
}
```

For plain enums, `self` is passed by value (int representation), so reassigning `self` inside a method only affects the copy and is not visible to the caller.

---

## Nested Type Declarations (enum/struct inside an enum)

You can declare another enum/struct type inside an enum body.
A nested type is an independent type that belongs to the outer enum's namespace, and its values are referenced with the qualified chain `Outer::Inner::MEM`.
Nested type declarations are not variants, so they do not affect the outer enum's value assignment.

```cm
enum Category {
    enum Sub {
        MEM = 10,
        REG,
    },
    A = 5,
    B,
}

enum Msg {
    struct Payload {
        int code;
    },
    Data(Msg::Payload),
    Quit,
}

int main() {
    println("{Category::A as int}");         // 5 (nested declarations consume no value slot)
    println("{Category::Sub::MEM as int}");  // 10

    Category::Sub s = Category::Sub::REG;
    match (s) {
        Category::Sub::MEM => { println("mem"); }
        Category::Sub::REG => { println("reg"); }
    }

    Msg::Payload p;
    p.code = 7;
    Msg m = Msg::Data(p);
    return 0;
}
```

The same restrictions as structs apply (no combination with generics).

---

## Union Type Arrays as Tuples

Cm has union types defined with `typedef`. Using an array of union types, you can return multiple values of different types — like a tuple.

### Defining Union Types

```cm
typedef Value = int | long;
typedef Number = int | double;
typedef Data = int | string;
```

### Returning Multiple Values

```cm
import std::io::println;

typedef Value = int | long;

// Return quotient and remainder (pair-like)
Value[2] divide_with_remainder(int a, int b) {
    Value[2] pair;
    pair[0] = (a / b) as Value;
    pair[1] = (a % b) as Value;
    return pair;
}

// Return coordinates (3-element tuple-like)
Value[3] get_point() {
    Value[3] point;
    point[0] = 10 as Value;
    point[1] = 20 as Value;
    point[2] = 30 as Value;
    return point;
}

int main() {
    Value[2] dr = divide_with_remainder(17, 5);
    int quotient = dr[0] as int;
    int remainder = dr[1] as int;
    println("17 / 5 = {quotient} remainder {remainder}");

    Value[3] pt = get_point();
    int x = pt[0] as int;
    int y = pt[1] as int;
    int z = pt[2] as int;
    println("Point: ({x}, {y}, {z})");
    return 0;
}
```

> **Note:** Union type values use `as` casts for assignment and extraction. This is a separate mechanism from Tagged Union (enum) `match`.

---

## Result/Option (Built-in Error Handling Types)

**Built-in since v0.16.0**

Error handling uses `Result<T, E>` and optional values use `Option<T>`. Since v0.16.0 they are **built-in types** just like in Rust — no enum definition needed (a user-defined enum with the same name takes precedence).

### Result Type

Represents success or failure with a value or error.

```cm
import std::io::println;

Result<int, string> safe_divide(int a, int b) {
    if (b == 0) {
        return Result::Err("Division by zero");
    }
    return Result::Ok(a / b);
}

int main() {
    Result<int, string> r = safe_divide(10, 2);
    match (r) {
        Result::Ok(v) => { println("Result: {v}"); }
        Result::Err(e) => { println("Error: {e}"); }
    }
    return 0;
}
```

### Option Type

Represents the presence or absence of a value.

```cm
import std::io::println;

Option<int> find_value(int[] arr, int target) {
    for (int i = 0; i < arr.len(); i++) {
        if (arr[i] == target) {
            return Option::Some(i);
        }
    }
    return Option::None;
}

int main() {
    int[] data = [1, 2, 3, 4, 5];
    Option<int> idx = find_value(data, 3);
    match (idx) {
        Option::Some(i) => { println("Found at index {i}"); }
        Option::None => { println("Not found"); }
    }
    return 0;
}
```

### Methods (Rust-aligned)

Discriminate and extract without writing match. `unwrap()` panics with "panic: <message>" on Err/None (like Rust's panic!).

```cm
Result<int, string> r = safe_divide(10, 2);
bool ok = r.is_ok();
bool err = r.is_err();
int v = r.unwrap();               // panics on Err
int v2 = r.unwrap_or(-1);
int v3 = r.expect("must divide"); // panics with the message on Err
// string e = r.unwrap_err();     // panics on Ok

Option<int> o = find_value([1, 2, 3], 2);
bool s = o.is_some();
bool n = o.is_none();
int i = o.unwrap_or(0);
```

### The ? Operator (Error Propagation)

`expr?` yields the payload on Ok/Some, and **early-returns from the current function** on Err/None. `?` on a Result requires the enclosing function to return Result; `?` on an Option requires it to return Option.

```cm
Result<int, string> calc(int a, int b) {
    int q = safe_divide(a, b)?;   // propagates Err to the caller
    int q2 = safe_divide(q, 2)?;
    return Result::Ok(q2 * 10);
}
```

An early return via `?` runs the same exit cleanup as a normal `return` (deferred statements in reverse order, then destructor calls) (v0.18.0).


### must_use (Static Check for Unused Results)

Discarding a Result value as a bare statement produces a `[must_use]` compile-time warning (like Rust's unused_must_use). Always handle it with match, is_ok(), etc.

```cm
safe_divide(1, 0);   // warning: unused Result value [must_use]
```

### Runtime Errors and Their Safe APIs

Operations that panic (abnormal termination at runtime) have safe counterparts that can be handled with Result/Option. As in Rust, panics are unrecoverable (cannot be caught), so use the safe API when you need to recover.

| Panicking operation | Safe handling |
|------|------|
| `a / b`, `a % b` (zero divisor) | `std::math::checked_div(a, b)` / `checked_mod(a, b)` → `Option<int>` |
| `arr[i]` (out of bounds: fixed array = undefined value, slice = 0) | `arr.get(i)` → `Option<T>` |
| `v as T` (wrong union variant) | check with `v is T` first, or use match type patterns |
| `r.unwrap()` / `o.unwrap()` | `unwrap_or(default)`, `is_ok()`/`is_some()`, match |
| File I/O failures | `std::fs` Result API (`read_to_string`, etc.) |
| `panic(msg)` / `assert` | intentionally unrecoverable (no handling) |

---

## Control Flow Integration

### Using with switch

Cm's `switch` statement works well with Enums. Use the `case(Enum::Member)` syntax.

```cm
enum Status { Ok, Error, Pending }

void handle_status(Status s) {
    switch (s) {
        case(Status::Ok) {
            println("All good.");
        }
        case(Status::Error) {
            println("Something went wrong.");
        }
        else {
            println("Still waiting...");
        }
    }
}

int main() {
    handle_status(Status::Ok);
    return 0;
}
```

### Using with match (Recommended)

The `match` expression is safer as the compiler checks if all variants are covered.

```cm
enum Status { Ok, Error, Pending }

void handle_status_safe(Status s) {
    match (s) {
        Status::Ok => println("OK"),
        Status::Error => println("Error"),
        Status::Pending => println("Pending"),
    }
}

int main() {
    handle_status_safe(Status::Pending);
    return 0;
}
```

---

## Common Mistakes

### ❌ Forgetting the Scope Operator

You must use `EnumName::MemberName` to access members.

```cm
enum Status { Ok }

int main() {
    // Status s = Ok;  // Error: Ok not found
    Status s = Status::Ok; // Correct
    return 0;
}
```

### ❌ Assignment Between Different Enums

Enums with different names are distinct types and cannot be directly assigned to each other.

```cm
enum A { X }
enum B { X }

int main() {
    A val_a = A::X;
    // B val_b = val_a; // Error: Type mismatch
    return 0;
}
```

---

## Practice Problems

### Problem 1: Day Enum
Create an Enum `Day` representing Monday to Sunday. Implement a function `is_weekend` that returns true if the day is Saturday or Sunday.

<details>
<summary>Example Answer</summary>

```cm
enum Day {
    Monday, Tuesday, Wednesday, Thursday, Friday, Saturday, Sunday
}

bool is_weekend(Day d) {
    return match (d) {
        Day::Saturday | Day::Sunday => true,
        _ => false,
    };
}

int main() {
    Day today = Day::Saturday;
    if (is_weekend(today)) {
        println("It's weekend!");
    }
    return 0;
}
```
</details>

---

## Next Steps

✅ Understood Enum definition and usage  
✅ Learned how to use switch/match with Enums  
⏭️ Next, learn about [typedef Aliases](typedef.html)

## Related Links

- [Control Flow](../basics/control-flow.html)
- [match Expression](../advanced/match.html)
- [Structs](structs.html)

---

**Previous:** [Structs](structs.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Types - Structs](structs.html) | [Contents](index.html) | Next: [Types - typedef](typedef.html) →
