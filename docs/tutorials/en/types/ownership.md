---
title: Ownership
parent: Tutorials
---

[日本語](../../ja/types/ownership.html)

# Types - Ownership and Borrowing

**Difficulty:** 🔴 Advanced  
**Time:** 40 minutes

## 📚 What you'll learn

- Ownership System
- Move Semantics
- Destruction Order and Timing
- Borrowing
- References

---

## What is Ownership?

Cm (since v0.11.0) guarantees memory safety without garbage collection using an ownership system.

**Ownership Rules:**
1. Each value has a single variable that is its "owner"
2. When the owner goes out of scope, the value is dropped
3. Ownership can be explicitly transferred using the `move` keyword
4. After moving, the original variable cannot be used

---

## Move Semantics (v0.11.0+)

The `move` keyword explicitly transfers ownership of a value.

### Using the move Keyword

```cm
int main() {
    // Primitive types can also be moved
    int x = 42;
    int y = move x;  // x's ownership transferred to y

    println("{y}");     // OK: y owns the value
    // println("{x}");  // Error: x is moved and cannot be used

    // After move, reassignment is also forbidden
    // x = 50;  // Error: Cannot assign to moved variable

    return 0;
}
```

### Struct Move

```cm
struct Box { int value; }

int main() {
    Box a = {value: 10};
    Box b = move a;  // Explicit move

    println("{b.value}"); // OK: b is the owner
    // println("{a.value}"); // Error: a is moved

    return 0;
}
```

### Copy vs Move

Primitive types are copied by default unless explicitly moved:

```cm
int main() {
    // Default copy behavior
    int x = 10;
    int y = x;        // Copied (both x and y are valid)
    println("{x} {y}"); // OK: both accessible

    // Explicit move
    int a = 20;
    int b = move a;   // Moved
    println("{b}");    // OK
    // println("{a}"); // Error: a is moved

    return 0;
}
```

### Move initialization with a type conversion (v0.18.0)

When the declared type differs from the type of the initializer, initialization with `move` goes through the same implicit conversion as copy initialization.
This covers conversions to interface types, union types, and numeric types.

```cm
interface Counter {
    void bump();
    int get();
}

struct Tally { int n; }

impl Tally for Counter {
    void bump() { self.n += 100; }
    int get() { return self.n; }
}

int main() {
    Tally t = {n: 1};
    Counter c = move t;    // move with a conversion to an interface type
    c.bump();
    println("{c.get()}");  // 101

    int i = 7;
    double d = move i;     // move with a conversion to a numeric type
    println("{d / 2.0}");  // 3.5

    return 0;
}
```

### Implicit-copy diagnostic for structs with destructors (v0.17.2)

Struct assignment is a shallow copy, so copying a struct that has a destructor (`~self()`) by value runs the destructor for both instances and causes a double free.
The compiler detects this pattern and reports a warning (an error under `cm check --strict` / `cm lint --strict`).

```cm
struct Res {
    int* p;
}

impl Res {
    ~self() { /* free self.p */ }
}

struct Holder {
    Res r;
}

int main() {
    Res a;
    Res b = a;      // warning: implicit copy of a struct with a destructor (double free)
    Holder h;
    h.r = a;        // warning: assignment copy into a field as well
    return 0;
}
```

Use `move` when you intend to transfer ownership. It works in initialization, assignment, and return, and the source's destructor no longer runs:

```cm
int main() {
    Res a;
    Res b = move a;   // OK: ownership transfer (a's dtor does not run)
    Res c;
    Holder h;
    h.r = move c;     // OK: move assignment
    return 0;
}

Res make() {
    Res r;
    return move r;    // OK: return by value with return move
}
```

Assigning temporaries whose source does not outlive the copy (constructor calls, method return values) is not diagnosed.
Writing a unit variant of an enum with payloads as a value (`Slot::Empty`) is not diagnosed either, because it creates a new value and there is no source variable to copy from.

Since v0.18.0, the following copies are also reported as a warning (an error under `--strict`).

- Copying an aggregate (a struct, a fixed-size array, or an enum with payloads) that contains a value with a destructor
- Capturing a value with a destructor by value in a closure

A closure never runs the destructor of a captured value, so this does not cause a double free, but the captured value is a shallow copy that shares the original's resources.
Capture a pointer (`Res* p = &a;`) instead of the value.

```cm
enum Slot {
    Empty,
    Full(Res)
}

int main() {
    Holder h;
    Holder h2 = h;         // warning: copy of a struct that contains a value with a destructor
    Slot s = Slot::Empty;  // OK: a variant name creates a new value, so there is no source variable
    Slot s2 = s;           // warning: copy from a variable
    Res a;
    const bool*() f = () => { return a.p == null; };  // warning: capture by value in a closure
    return 0;
}
```

### Callee ownership of moved arguments (v0.18.0)

When a value with a destructor is passed to a by-value parameter with `move`, ownership transfers to the callee, and the destructor runs exactly once when the callee exits.

```cm
struct Res { int id; }

impl Res {
    self(int id) { self.id = id; }
    ~self() { println("D{self.id}"); }
}

void consume(Res r) {
    println("consume {r.id}");
}   // r's destructor runs here

int main() {
    Res x(1);
    consume(move x);   // ownership moves into consume
    println("after");  // output order: consume 1 → D1 → after
    return 0;
}
```

- If the callee stores or returns the parameter with `move param`, the destination becomes the owner and no double destruction occurs
- Passing a destructor-bearing value as an argument without `move` is an implicit copy and gets the same warning as let/assignment/return (an error under `--strict`)
- A value passed with `move` to a generic function (such as `<T> void sink(T r)`) is also destroyed once when the callee exits
- However, to avoid double destruction, a value passed with `move` to a generic function is not destroyed (its destructor does not run) in cases such as the following
  - The function body uses the value of the parameter (for example, by calling a method on it)
  - Among the calls with the same type argument, at least one passes a variable without `move`

### Restriction on moves inside loops (v0.18.0)

Moving a variable declared outside a loop from inside the loop body is rejected as a compile error, because the second iteration would use an already-moved variable.

```cm
int main() {
    string msg = "hello";
    while (has_next()) {
        take(move msg);  // error: move of a variable declared outside the loop
    }
    return 0;
}
```

Moving a variable declared inside the loop body every iteration remains valid, since each iteration creates a fresh binding.

### Moving a variable used by a defer (v0.18.0)

The body of a `defer` runs when its block exits, so a variable used by a registered `defer` cannot be moved until that block has exited.

```cm
int main() {
    Res x(1);
    defer println("defer sees {x.id}");
    consume(move x);  // error: move of a variable used by a registered defer
    return 0;
}
```

The variable can be moved after the block that registered the `defer` has exited.
See [Control Flow](../basics/control-flow.html) for details on `defer`.

---

## Destruction Order and Timing (v0.18.0)

A value with a destructor (`~self()`) is destroyed exactly once, when its owner goes out of scope.
The examples in this section use the following `Res` and `make`.

```cm
struct Res { int id; }

impl Res {
    self(int id) { self.id = id; }
    ~self() { println("D{self.id}"); }
    int get() { return self.id; }
}

Res make(int id) {
    Res r(id);
    return move r;
}
```

### Destruction order of aggregates

When a struct, a fixed-size array, or an enum with payloads that contains values with destructors is destroyed, each contained value is also destroyed once.

- A struct destroys its fields in reverse order of declaration
- If the struct itself has a destructor, its body runs first and the fields are destroyed afterwards
- A fixed-size array destroys its elements from the last one
- An enum with payloads destroys only the payload of the variant it currently holds

```cm
struct Pair {
    Res x;
    Res y;
}

impl Pair {
    ~self() { println("Dpair"); }
}

int main() {
    Res a(1);
    Res b(2);
    Pair p = Pair{x: move a, y: move b};
    Res[2] arr = [Res{id: 3}, Res{id: 4}];
    println("body");
    return 0;
}   // output order: body → D4 → D3 → Dpair → D2 → D1
```

Fields of a generic struct (such as `Cell<Res>`) and elements of a dynamic slice (`Res[]`) are not destroyed when their owner is destroyed.

### Destroying the old value on assignment

Assigning to a variable, a field, or a fixed-size array element that holds a value with a destructor destroys the old value after the right-hand side is evaluated and before the new value is written.
A variable or field declared without an initializer holds a zero value, and the zero value is destroyed as a value as well.

```cm
int main() {
    Res a(1);
    Res b(2);
    b = move a;           // destroys the old value (id=2), then writes
    println("b={b.id}");
    Res c;                // zero value (id=0)
    println("end");
    return 0;
}   // output order: D2 → b=1 → end → D0 → D1
```

Because the destructor also runs for zero values, write destructors so that they are safe to run on a zero value.

### Places moved out of, and match bindings

- Moving a value out of a field or a fixed-size array element with `move` leaves a zero value in that place
- A payload binding in `match` only refers to the matched value and does not own it (the payload is destroyed once when the owner of the matched value is destroyed, not at the end of the arm)

```cm
struct Holder { Res r; }

enum Slot {
    Empty,
    Full(Res)
}

int main() {
    Res a(1);
    Holder h = Holder{r: move a};
    Res got = move h.r;        // a zero value remains in h.r
    println("got {got.id}");

    Res b(2);
    Slot s = Slot::Full(move b);
    match (s) {
        Slot::Full(r) => { println("full {r.id}"); }  // r only refers to the payload of s
        Slot::Empty => { println("empty"); }
    }
    println("after match");
    return 0;
}   // output order: got 1 → full 2 → after match → D2 → D1 → D0
```

### Destruction of temporaries

When a struct with a destructor returned by value from a function is used as a method receiver or for a field read without being bound to a variable, or is discarded as an expression statement, the temporary is destroyed at the following point.

- Normally, at the end of the statement
- A temporary created in the condition of `if` or `while`, or in the scrutinee of `switch`, is destroyed before branching
- A temporary created in the expression of `return` is destroyed after the return value has been determined

```cm
int from_return() {
    return make(3).get();
}

int main() {
    println("v={make(1).get()}");  // v=1 → D1
    if (make(2).get() == 2) {      // D2 → cond
        println("cond");
    }
    println("r={from_return()}");  // D3 → r=3
    return 0;
}
```

If the method called on a temporary returns a string or a pointer, the temporary is not destroyed, because the return value may refer to the temporary's resources.

### Values held by interface-typed variables

When a struct value with a destructor is stored in a variable of an interface type, the value held by the variable is destroyed on reassignment and when the variable goes out of scope.
However, if the interface value may be shared, for example because it is copied to another variable or passed as a function argument, it is not destroyed, to avoid double destruction.

---

## Borrowing (Address-based Borrow Counting)

**Important:** In Cm v0.11.0, taking a variable's address with the `&` operator marks that variable as "borrowed".

### How Borrowing Works

```cm
int main() {
    int x = 100;
    int* px = &x;  // Taking address with & marks x as borrowed

    // Restrictions while borrowed:
    // int y = move x;  // Compile error: Cannot move while borrowed
    // x = 200;         // Compile error: Cannot modify while borrowed
    // x++;             // Compile error: Cannot increment while borrowed

    println("*px = {*px}");  // Access through pointer is OK
    return 0;
}
```

### const Pointers vs Regular Pointers

```cm
int main() {
    // const pointer - cannot modify the target
    const int value = 42;
    const int* cptr = &value;
    // *cptr = 50;  // Error: Cannot modify through const pointer

    // Regular pointer - can modify the target
    int counter = 10;
    int* ptr = &counter;  // counter becomes borrowed
    *ptr = 20;  // Modifying through pointer is OK

    // However, direct operations on counter are blocked:
    // counter = 30;  // Error: Cannot modify while borrowed
    // counter++;     // Error: Cannot increment while borrowed

    return 0;
}
```

### Current Limitations

**Note:** The current implementation has these limitations:

1. **Borrow release timing** - Borrows persist until scope exit (manual release not implemented)
2. **Multiple borrows** - Multiple pointers to the same variable are allowed and all counted
3. **Function argument borrowing** - An address taken to pass as a function argument is also recorded as a borrow, and it is not released when the call returns

```cm
void use_pointer(int* p) {
    *p = 100;
}

int main() {
    int x = 50;
    use_pointer(&x);  // x becomes borrowed even when the address is taken only to pass it as an argument
    // x = 60;        // Compile error: the borrow is not released when the call returns
    println("{x}");   // 100
    return 0;
}
```

---

## Next Steps

✅ Understood Ownership and Move  
✅ Learned how to Borrow  
⏭️ Next, learn about [Lifetimes](lifetimes.html)

---

**Previous:** [Enums](enums.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Types - Constraints](constraints.html) | [Contents](index.html) | Next: [Types - Scope and Validity](lifetimes.html) →
