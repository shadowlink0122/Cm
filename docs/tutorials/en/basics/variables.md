---
title: Variables and Types
parent: Tutorials
---

[日本語](../../ja/basics/variables.html)

# Basics - Variables and Types

**Difficulty:** 🟢 Beginner  
**Time:** 20 minutes

## 📚 What you'll learn

- Type system in Cm
- Primitive types
- Variable declaration and initialization
- const/static modifiers
- When global variable initializers are evaluated

---

## Primitive Types

### Integer Types

```cm
// Signed integers
tiny t = 127;         // 8bit: -128 to 127
short s = 32767;      // 16bit: -32768 to 32767
int i = 42;           // 32bit: -2^31 to 2^31-1
long l = 1000000;     // 64bit: -2^63 to 2^63-1

// Unsigned integers
utiny ut = 255;       // 8bit: 0 to 255
ushort us = 65535;    // 16bit: 0 to 65535
uint ui = 100;        // 32bit: 0 to 2^32-1
ulong ul = 2000000;   // 64bit: 0 to 2^64-1

// Digit separator underscores (v0.17.0): usable in every base and fraction part
int million = 1_000_000;
int mask = 0b1010_1010;
long color = 0xFF_FF_FF as long;
double pi_ish = 3.141_592;
```

### Floating Point Types

```cm
float f = 3.14;       // 32bit single precision
double d = 3.14159;   // 64bit double precision

// Added in v0.10.0: Non-negative floating point
ufloat uf = 2.5;      // 32bit non-negative
udouble ud = 10.0;    // 64bit non-negative
```

Assigning a negative literal to `ufloat`/`udouble` produces a warning (an error with `--strict`). Operations that become negative at runtime are not checked, so validate values where a non-negative guarantee is required.

### Other Types

```cm
bool b = true;        // Boolean: true/false
char c = 'A';         // Character
string str = "Hello"; // String
```

---

## Variable Declaration

### Basic Declaration

```cm
int x;           // Declaration only (zero-initialized)
int y = 10;      // Declaration and initialization
```

Variables declared without an initializer are initialized with the zero value of their type (`0` for integers, `0.0` for floating point, `false` for `bool`, `'\0'` for `char`, `""` for `string`, `null` for pointers).
This behavior is consistent across all backends (jit, native, js, wasm) and all optimization levels.
Reading a variable before initializing it is still reported by `cm check` as a warning (an error with `--strict`), so initialize at declaration when a meaningful value is intended.

### Multiple Declarations

```cm
int a, b, c;
int x = 1;
int y = 2;
int z = 3;
```

**Type inference (auto / var):** Use `auto` (or its alias `var`) to infer the type from the initializer. Explicit type annotations remain fully supported.

```cm
auto x = 42;        // inferred as int
var name = "Cm";    // inferred as string (var is an alias of auto)
auto pi = 3.14;     // inferred as double
```

### Reserved Names (v0.17.1)

Names containing `__` (two consecutive underscores) are reserved for the compiler and cannot be used in declarations of variables, functions, types, etc. (the same policy as C/C++).
A single underscore (`_count`, `_helper`) is free to use.

```cm
int x__y = 1;    // ❌ error: identifiers containing '__' are reserved for the compiler
int _count = 5;  // ✅ OK
```

### Redeclaring a Variable with the Same Name (v0.18.0)

Within one function, you cannot declare a variable with the same name as a variable or parameter that is already visible.
Both a redeclaration in the same scope and a declaration in a nested scope are compile errors.

- Nested declarations that are rejected
  - Declarations inside a `{}` block or the body of `if`, `while`, or `switch`
  - The init declaration of a `for` statement and the loop variable of a for-in
  - Bindings of a `match` arm
  - Lambda parameters and declarations inside a lambda body
- Declarations that are accepted
  - The same name in sibling scopes that cannot see each other
  - The same name after the nested scope has ended

```cm
int main() {
    int count = 1;
    {
        int count = 2;  // ❌ error: Variable 'count' is already declared in an enclosing scope
    }

    {
        int tmp = 10;   // ✅ OK
    }
    {
        int tmp = 20;   // ✅ OK: sibling scopes hold separate variables
    }
    int tmp = 30;       // ✅ OK: declared after the nested scopes have ended
    return 0;
}
```

A local variable may share its name with a global variable, but it hides the global, so the compiler emits a warning (shown by `cm run` and `cm compile` as well as `cm check`).
Inside the initializer of the declaration and outside the scope of the declaration, the name refers to the global variable.
Declaring two global variables with the same name at the top level of one file is a compile error.

```cm
int total = 42;

int main() {
    int total = total + 1;  // ⚠️ warning: Variable 'total' has the same name as a global variable and hides it in this scope
    println("{total}");     // 43 (total in the initializer is the global, 42)
    return 0;
}
```

---

## const Modifier (Required in v0.11.0+)

**Important Change (v0.11.0):** The `const` keyword is now **mandatory** for all immutable variables. Variables without `const` are mutable by default.

```cm
// v0.11.0+: Must explicitly use const for immutables
const int MAX_SIZE = 100;
const double PI = 3.14159;
const string GREETING = "Hello";

// MAX_SIZE = 200;  // Error: const cannot be modified
```

### const vs Mutable Variables

```cm
// Mutable variable (default)
int counter = 10;
counter = 20;      // OK: can reassign

// Immutable variable (must use const)
const int constant = 10;
// constant = 20; // Error: Cannot modify const

// The compiler will warn if a variable could be const
int value = 42;
// If 'value' is never modified, compiler suggests: "Consider making 'value' const"
```

---

## static Variables

Static variables maintain state within a function.

```cm
void counter() {
    static int count = 0;
    count++;
    println("Count: {count}");
}

int main() {
    counter();  // "Count: 1"
    counter();  // "Count: 2"
    counter();  // "Count: 3"
    return 0;
}
```

### Features of static Variables

1. **Initialized once** - Initialized only the first time execution reaches them
2. **Value persistence** - Value persists across function calls
3. **Function scope** - Not accessible outside the function

---

## Initializing Global Variables (v0.18.0)

The initializer of a variable declared outside any function (a global variable) is evaluated at a point that depends on what it contains.

- An initializer made only of constants is evaluated at compile time and becomes the initial value in the program's data (like static initialization in C)
  - Literals and references to `const` values
  - Operators and comparisons on integers (including `isize` and `usize`) and floating-point numbers (including `ufloat` and `udouble`)
  - Ternaries with a constant condition (including ones that choose an array, a struct, or a pointer)
  - Conversions with `as` (including pointers converted from integers and string literals)
  - Array literals and struct literals (including generic structs)
  - `null` and the address of another global variable (`&g_counter`)
- An initializer that is only known at run time, such as a function call, is evaluated once, in declaration order, before the body of `main`
  - Calling `main` again from the program does not evaluate the initializers again
  - Because initializers made only of constants already have their values, a value that a run-time initializer writes to a variable declared later is not overwritten
- The following initializers are evaluated at run time even when they only combine constants
  - String concatenation and comparison, and comparisons between pointers
  - Integer division by zero, and floating-point operations whose result is NaN
  - Values of structs that have a generic struct in their fields
  - Some operations that mix integers of different types, such as `int` or `uint` with `isize` or `usize` (division, remainder, and shifts, and expressions that operate on such a result again)

```cm
struct Point {
    int x;
    int y;
}

int next_id() {
    return 100;
}

int g_counter = 0;
Point g_origin = Point { x: 1, y: 2 };  // evaluated at compile time
int* g_counter_ptr = &g_counter;        // evaluated at compile time (an address)
int g_id = next_id();                   // evaluated once before the body of main

int main() {
    println("{g_origin.x} {g_id}");  // 1 100
    return 0;
}
```

On the UEFI and bare-metal targets, initializers that are only known at run time are evaluated before the body of the entry function (`efi_main` for UEFI, `main` for bare metal).
A bare-metal program without an entry function (a kernel whose boot code calls `kmain` or similar) has no place to evaluate them, so such initializers are a compile error.
In that case, use an initializer made only of constants, or assign the value at the start of your entry function.

- An operation that mixes integers of different types becomes an initializer made only of constants when you convert the operands to the same type with `as`
- An initializer that refers to intermediate values named with `const` is also an initializer made only of constants
  - However, `const` values and scalar initializers outside arrays and structs are currently computed with 64-bit integers, so an operation that exceeds the `int` range or an unsigned division may give a value different from the run-time result (#461)

```cm
struct Region {
    usize start;
    usize size;
}

const usize PAGE = 4096;
const usize HEAP_SIZE = PAGE * 16;  // name an intermediate value with const

Region g_heap = Region { start: PAGE, size: HEAP_SIZE };  // initial value in the data
usize[2] g_half = [((1 as usize) - PAGE) / 2, PAGE];      // operands converted with as: also initial data

export void kmain() {
    g_heap.start = g_heap.start + g_half[1];
}
```

---

## Type Conversion

### Implicit Conversion

Value-preserving widening conversions (`int→long`, `short→int`, `int→double`, `float→double`, ...) happen implicitly.

```cm
int i = 10;
double d = i;    // int -> double (OK: widening)
long l = i;      // int -> long (OK: widening)
```

Narrowing conversions that may lose information (`double→int`, `long→int`, `int→short`, ...) and sign-changing conversions (`int→uint`, ...) produce a warning (an error under `check/lint --strict`).
The diagnostic applies uniformly to variable declarations, assignments, and returns, as well as function arguments, array literal elements, and struct field initializers.
Literals that fit the declared type (`short s = 5;`, `float f = 2.5;`) and `uint`/`usize`→`int` (for the `len()`/`sizeof` result idiom) are exempt.

```cm
double pi = 3.14;
// int x = pi;   // double -> int: narrowing warning (suggests adding 'as')
```

### Explicit Conversion (Cast)

Use `as` to state the narrowing intent explicitly.

```cm
double pi = 3.14159;
int truncated = pi as int;  // 3
```

Conversions to and from `bool` follow these rules, with the same result on every backend and at every optimization level (v0.18.0).

- `as bool` is a comparison with `0` (`x != 0`), so every value other than `0` becomes `true`
- Converting `bool` to a number yields `0` for `false` and `1` for `true`

```cm
int n = 256;
bool nonzero = n as bool;           // true (same as n != 0)
bool from_half = 0.5 as bool;       // true (same as 0.5 != 0.0)
int one = nonzero as int;           // 1
int also_one = (5 as bool) as int;  // 1
```

---

## Type Sizes

| Type | Size | Range |
|----|--------|------|
| `tiny` | 8bit | -128 to 127 |
| `utiny` | 8bit | 0 to 255 |
| `short` | 16bit | -32768 to 32767 |
| `ushort` | 16bit | 0 to 65535 |
| `int` | 32bit | -2^31 to 2^31-1 |
| `uint` | 32bit | 0 to 2^32-1 |
| `long` | 64bit | -2^63 to 2^63-1 |
| `ulong` | 64bit | 0 to 2^64-1 |
| `float` | 32bit | IEEE 754 Single |
| `double` | 64bit | IEEE 754 Double |
| `ufloat` | 32bit | Non-negative Single |
| `udouble` | 64bit | Non-negative Double |
| `bool` | 8bit | true/false |
| `char` | 8bit | ASCII Character (unsigned, range 0..255; conversion to integers is zero-extension, comparison is unsigned) |

`__sizeof__(Type)` returns the size of a type in bytes, and `__alignof__(Type)` returns its alignment.
For [enums](../types/enums.html) and [typedef unions](../types/typedef.html) without type parameters, the size and alignment follow these rules and are the same on every backend (v0.18.0).

- An enum without payloads is 4 bytes, the same as `int`
- An enum with payloads and a typedef union consist of a 4-byte tag followed by a payload area whose size is the largest payload rounded up to at least 8 bytes
- The alignment is 4 in both cases

```cm
struct Pair { long a; long b; }

enum Color { Red, Green, Blue }
enum Shape { Circle(int), Rect(long) }
enum Slot { Empty, Full(Pair) }
typedef IntOrChar = int | char;

int main() {
    println("{__sizeof__(Color)}");      // 4
    println("{__sizeof__(Shape)}");      // 12 (tag 4 + payload 8)
    println("{__sizeof__(Slot)}");       // 20 (tag 4 + payload 16)
    println("{__sizeof__(IntOrChar)}");  // 12 (tag 4 + payload rounded up to 8)
    println("{__alignof__(Shape)}");     // 4
    return 0;
}
```

---

## Common Mistakes

### ❌ Using Variables Before Initialization

```cm
int x;
println("{x}");  // 0 (zero-initialized); cm check warns, --strict errors
```

Uninitialized variables are zero-initialized, so they never contain garbage values, but reading before initialization is still diagnosed by `cm check`. Initialize explicitly at declaration when a meaningful value is intended.

### ❌ Type Mismatch

```cm
int x = "Hello";  // Error: Type mismatch
```

### ❌ Modifying const

```cm
const int MAX = 100;
MAX = 200;  // Error: Cannot modify const variable
```

---

## Practice Problems

### Problem 1: Choosing Types
Choose the best type for the following values:

1. Age (0-150)
2. World Population (approx. 8 billion)
3. Pi
4. Login Flag (Success/Failure)

<details>
<summary>Example Answer</summary>

```cm
utiny age = 25;           // 0-255 covers it
ulong population = 8000000000;  // Large number
double pi = 3.14159;      // High precision
bool login_success = true;  // Boolean
```
</details>

### Problem 2: Counter
Implement a `counter()` function that increments a count each time it is called.

<details>
<summary>Example Answer</summary>

```cm
void counter() {
    static int count = 0;
    count++;
    println("Count: {count}");
}

int main() {
    counter();  // 1
    counter();  // 2
    counter();  // 3
    return 0;
}
```
</details>

---

## Next Steps

✅ Understood primitive types  
✅ Can declare and initialize variables  
✅ Know how to use const/static  
⏭️ Next, learn about [Operators](operators.html)

## Related Links

- [Structs](../types/structs.html)
- [typedef](../types/typedef.html)
- [Generics](../types/generics.html)

---

**Previous:** [Hello, World!](hello-world.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Basics - Hello, World!](hello-world.html) | [Contents](index.html) | Next: [Basics - Operators](operators.html) →
