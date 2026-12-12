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
    int mutable = 10;
    int* ptr = &mutable;  // mutable becomes borrowed
    *ptr = 20;  // Modifying through pointer is OK

    // However, direct operations on mutable are blocked:
    // mutable = 30;  // Error: Cannot modify while borrowed
    // mutable++;     // Error: Cannot increment while borrowed

    return 0;
}
```

### Current Limitations

**Note:** The current implementation has these limitations:

1. **Borrow release timing** - Borrows persist until scope exit (manual release not implemented)
2. **Multiple borrows** - Multiple pointers to the same variable are allowed and all counted
3. **Function argument borrowing** - Borrowing through function calls is not tracked

```cm
void use_pointer(int* p) {
    *p = 100;
}

int main() {
    int x = 50;
    use_pointer(&x);  // Borrowing in function calls not tracked
    x = 60;  // This currently doesn't error (implementation limitation)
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
