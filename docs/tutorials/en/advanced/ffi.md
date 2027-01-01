---
title: FFI
parent: Advanced
---

[日本語](../../ja/advanced/ffi.html)

# FFI (Foreign Function Interface)

**Goal:** learn how to call C libraries and OS APIs from Cm.
**Time:** 25 min
**Level:** 🔴 Advanced

---

## Overview

The FFI (Foreign Function Interface) lets you call C libraries and OS APIs directly from Cm.

---

## The use declaration

### Using libc

```cm
use libc {
    void* malloc(int size);
    void free(void* ptr);
    void* memcpy(void* dst, void* src, int n);
    void* memset(void* ptr, int value, int n);
}

int main() {
    // Allocate 1024 bytes with malloc
    void* ptr = malloc(1024);

    if (ptr != null) {
        // Fill the memory with zeros
        memset(ptr, 0, 1024);

        // Free it when done
        free(ptr);
    }

    return 0;
}
```

### Variadic functions

A C function whose prototype contains `...` (such as `open` or `printf`) must also be declared with `...` after its fixed parameters in Cm.

```cm
use libc {
    int open(string path, int flags, ...);
    long write(int fd, string buf, long count);
    int close(int fd);
}

int main() {
    // O_WRONLY | O_CREAT | O_TRUNC (0x601 on macOS, 0x241 on Linux)
    const int fd = open("out.txt", 0x601, 0x1A4);   // 0x1A4 = 0644 (rw-r--r--)
    if (fd < 0) {
        return 1;
    }
    write(fd, "hello\n", 6);
    close(fd);
    return 0;
}
```

- If you declare such a function with fixed parameters only (without `...`), the variadic arguments are not passed correctly on arm64 macOS, and the function reads indeterminate values.
- For example, declaring `int dprintf(int fd, string format, int value);` and calling `dprintf(1, "value=%d\n", 42)` prints an indeterminate value instead of `42`.
- `...` can only be written in a `use` block declaration (writing it in an `extern "C"` declaration is a syntax error).
- The compiler treats `open` as a variadic function following its C prototype, so `mode` is passed correctly regardless of how it is declared (v0.18.0 and later).

---

## The std::mem module

Wrappers for safer memory handling:

```cm
import std::mem::{alloc, dealloc};

int main() {
    // Allocate memory through the allocator (room for 10 ints)
    int* arr = alloc(10 * sizeof(int));

    // Use it
    for (int i = 0; i < 10; i++) {
        arr[i] = i * i;
    }

    // Free it
    dealloc(arr);

    return 0;
}
```

---

## Custom external functions

### Declaration

```cm
// Declare C functions
extern "C" {
    double sin(double x);
    double cos(double x);
}

int main() {
    double angle = 3.14159 / 4.0;
    println("sin(pi/4) = {sin(angle)}");
    return 0;
}
```

### A Cm function cannot share a name with an external function

Defining a Cm function with a body under the same name as an external function (declared with `extern "C"` or in a `use` block) is a compile error (v0.18.0 and later; previously no diagnostic was issued, and which one was called varied by backend and optimization level).

```cm
extern "C" {
    double sin(double x);
}

// Compile error: a function cannot share a name with an external function
double sin(double x) {
    return 1.25;
}
```

```
error: function 'sin' is defined with a body but is also declared as an external function (extern or FFI use block, possibly in an imported module); an external function cannot be redefined, so rename the Cm function
```

- The error is the same whichever comes first, the declaration or the definition.
- Renaming the Cm function (for example to `my_sin`) resolves it.
- Declaring the same external function more than once is not an error.

### Passing integers narrower than int

When you pass integers narrower than `int` (`tiny`, `short`, `utiny`, `ushort`, `char`, `bool`) to or from an `extern "C"` function, declare the C side with a type of the same width and signedness.

| Cm type | C type |
|---|---|
| `tiny` | `signed char` (`int8_t`) |
| `short` | `short` (`int16_t`) |
| `utiny` | `unsigned char` (`uint8_t`) |
| `ushort` | `unsigned short` (`uint16_t`) |
| `char` | `unsigned char` (Cm's `char` is unsigned) |
| `bool` | `bool` |

```c
// narrow.c
int c_sum(signed char a, short b, unsigned char c, unsigned short d) {
    return a + b + c + d;
}
```

```cm
extern "C" {
    int c_sum(tiny a, short b, utiny c, ushort d);
}

int main() {
    tiny a = -100;
    short b = -30000;
    utiny c = 200;
    ushort d = 60000;
    println("c_sum = {c_sum(a, b, c, d)}");  // c_sum = 30100
    return 0;
}
```

- Since v0.18.0, Cm extends these values as the C calling convention requires before passing them (`tiny` and `short` are sign-extended, the others are zero-extended).
- A Cm function that returns one of these types extends the value in the same way before returning it, so functions you `export` or pass to C as function pointers also return correct values when called from C.
- Previously the values were passed without extension, so on arm64 macOS, x86_64, bare-metal ARM and other targets a C function could receive a wrong value, such as `35536` for `-30000`.
- Values received from C are extended again on the Cm side before use, so they are correct regardless of the C compiler or calling convention.
- The signedness of C's `char` differs between targets, so when you pass negative values, use `signed char` on the C side and `tiny` on the Cm side.

---

## Support by target

| Feature | LLVM | WASM |
|------|------|------|
| libc | ✅ | ✅ (through WASI) |
| System calls | ✅ | ❌ |
| Pointers | ✅ | ✅ |

---

## Using the FFI safely

### Writing a wrapper

```cm
// A safe wrapper
struct SafeBuffer {
    void* ptr;
    int size;
}

SafeBuffer create_buffer(int size) {
    void* p = malloc(size);
    return SafeBuffer { ptr: p, size: size };
}

void destroy_buffer(SafeBuffer* buf) {
    if (buf->ptr != null) {
        free(buf->ptr);
        buf->ptr = null as void*;
    }
}
```

## Passing structs

```cm
struct Point {
    int x;
    int y;
}

extern "C" {
    void process_point(Point p);
}
```

> **Important update in v0.11.0**: C ABI compatibility was fixed. Small structs are now passed by value in registers or on the stack, following the standard C ABI, instead of by pointer. This makes interoperating with existing C libraries safer and more reliable.

---

## Next Steps

- [Pointers](../basics/pointers.html) - the basics of pointer operations
- [WASM Backend](../compiler/wasm/index.html) - WASI FFI

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Slices](slices.html) | [Contents](index.html) | Next: [Threads (native::thread)](thread.html) →
