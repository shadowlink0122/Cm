---
title: UEFI Bare-Metal Development
parent: Compiler
nav_order: 9
---

# UEFI Bare-Metal Development Tutorial

**Target version:** v0.18.0 **Level:** 🔴 Advanced **Prerequisites:** Inline assembly, pointer operations

---

## Overview

With `--target=uefi`, the Cm compiler produces applications that run in a bare-metal (UEFI) environment without an OS. They run in **no_std** mode —no standard library — and talk to hardware directly through UEFI Boot Services.

### What no_std means

Ordinary Cm programs use standard library functions such as `println` and `malloc`, which depend on OS system calls. UEFI applications run before any OS boots, so the standard library is unavailable. Instead you call:

- **Screen output**: UEFI `ConOut->OutputString`
- **Memory management**: `AllocatePool` from UEFI Boot Services
- **Input**: UEFI `ConIn->ReadKeyStroke`

---

### Features Rejected at Compile Time (enforcement hardened in v0.17.0)

The no_std constraint is checked at compile time and violations are errors:

- **Direct calls to OS-dependent functions**: `println`, `malloc`, file I/O, pthread, etc.
- **Taking the address of a forbidden function**: indirect calls through `&putchar`-style function pointers cannot bypass the restrictions
- **Language features that allocate on the heap**: string concatenation (`a + b`), number-to-string conversion, interpolation formatting, dynamic slice operations, and array higher-order methods

Floating point is available on UEFI (the x86_64 ABI enables SSE) but rejected with a dedicated diagnostic on `--target=baremetal-x86` (SSE disabled).

### Lifetime of Interface Values (v0.18.0)

UEFI and bare metal (`--target=baremetal-x86` and `--target=baremetal-arm`) have no heap, so converting a struct value to an interface copies the value into an area reserved for that conversion site (in the function's stack frame).
The copy is independent of the original value, so changing the original variable after the conversion is not visible through the interface value (the same as on hosts).

The copy area becomes invalid when the function returns, so the following uses are rejected at compile time with a located error.

- Returning a value that holds an interface value converted inside the function (a struct, an array, an enum, or a union)
- Storing an interface value converted inside the function into a global variable or through a pointer that points outside the function (a pointer parameter, a pointer read from a global variable, or an indexed pointer `p[i]`)
- Passing a value with a shorter lifetime to a function or method that stores its argument into a global variable or a field of `self` (the error points at the call)
- Converting again in the next iteration of a loop while a value converted in the previous iteration is still kept in a variable or an array

Methods and constructors that store their argument into a field of `self` can be used as they are when they are called on a local object of the caller (both the value and the destination are in the caller's stack frame).
`export` functions are judged the same way at each call site when they are called from within the program.
However, storing an argument inside an implementation of an interface method or a function whose address is taken is an error, because the callers cannot be determined.

A loop that stores the converted value into an outer variable only in the iteration that finds it, and then leaves with `break` or `return`, is not an error (it never reaches the next conversion while holding the previous value).
A loop that records the find in a flag variable and ends through its condition (`while (!done && i < n)`) cannot be told apart from a loop that converts again, so it is an error; leave the loop with `break` instead.
In a large function with a great many loops that convert values, the loop check falls back to a simpler, conservative check, and even a loop left with `break` may be an error (splitting the function avoids it).
A conversion in the initializer of a `static` variable inside a function is also allowed, because it is copied into static storage like a conversion in a global initializer.

```cm
interface Shape {
    long area();
}

struct Sq { long s; }

impl Sq for Shape {
    long area() { return self.s * self.s; }
}

Shape g_shape = Sq{s: 1};  // OK: a conversion in a global initializer is copied into static storage

long first_big() {
    Shape found = g_shape;
    for (long i = 1; i <= 5; i++) {
        Sq q = Sq{s: i};
        Shape t = q;
        if (t.area() > 10) {
            found = t;
            break;             // OK: leaving in the iteration that finds it never reaches the next conversion
        }
    }
    return found.area();
}

long area_of(Shape s) {    // OK: a value passed as an argument stays valid during the call
    return s.area();
}

Shape make(long n) {
    Sq q = Sq{s: n};
    return q;              // error: the copy area becomes invalid when the function returns
}

struct Console { Shape dev; }

impl Console {
    void attach(Shape d) {
        self.dev = d;
    }
}

Console g_console = Console{dev: Sq{s: 1}};

int main() {
    Sq q = Sq{s: 3};
    Console local = Console{dev: g_shape};
    local.attach(q);       // OK: stored into a local object of the caller
    g_console.attach(q);   // error: the global object would keep pointing at the copy in this function
    return 0;
}
```

To take a value out of the function, return the concrete struct value and convert it in the caller, or convert it in the initializer of a global variable's declaration.
You can also keep the object in a global variable and make an interface pointer from its address in the function that uses it (`Shape* p = &g_sq;`); changes through the pointer reach the original object.
Assigning an interface pointer into a global variable or one of its fields to carry it around does not currently work correctly because of a known bug (#881).

## Environment setup

### Required tools

| Tool | Purpose | Install |
|------|---------|---------|
| **QEMU** | x86_64 emulator | `brew install qemu` |
| **OVMF** | UEFI firmware | auto-downloaded (Makefile) |
| **lld-link** | PE/COFF linker | ships with LLVM 17 |
| **Cm** | compiler | `make build` |

### Directory layout

```
tests/uefi/
├── Makefile              # build/run automation
├── hello_world.cm        # entry point
├── libs/
│   ├── efi_core.cm       # SystemTable access helpers
│   └── efi_text.cm       # text output (ASM implementation)
└── esp/                  # EFI System Partition (generated)
    └── EFI/BOOT/
        └── BOOTX64.EFI   # generated EFI binary
```

---

## Hello World

### Entry point

The entry point of a UEFI application is `efi_main`. Unlike an OS `main`, it is called directly by the UEFI firmware.

```cm
// hello_world.cm - UEFI Hello World
import ./libs/efi_core;
import ./libs/efi_text;

ulong efi_main(void* image_handle, void* system_table) {
    // Clear the screen
    efi_clear_screen(system_table);

    // Print a message
    string msg = "Hello World from Cm!";
    efi_println(system_table, msg as void*);

    // Halt (keep the screen)
    while (true) {
        __asm__("hlt");
    }

    return 0;
}
```

**Key points:**

- **`efi_main(void* image_handle, void* system_table)`**: the standard UEFI entry point; `system_table` gives access to all UEFI services
- **`string` cast to `void*`**: Cm strings have their own internal representation, so pass them as pointers with `as void*`
- **`__asm__("hlt")`**: halts the CPU while keeping the display

### Accessing UEFI services

The UEFI `SystemTable` is a table of pointers to each service:

```cm
// libs/efi_core.cm - SystemTable access helpers

/// Get ConOut (offset 0x40) from the SystemTable
export void* efi_get_con_out(void* system_table) {
    ulong* st = system_table as ulong*;
    ulong con_out_addr = *(st + 8);  // 8 * 8 = offset 0x40
    return con_out_addr as void*;
}

/// Get BootServices (offset 0x60) from the SystemTable
export void* efi_get_boot_services(void* system_table) {
    ulong* st = system_table as ulong*;
    ulong bs_addr = *(st + 12);  // 12 * 8 = offset 0x60
    return bs_addr as void*;
}
```

### Text output (ASM implementation)

UEFI's `OutputString` requires UCS-2 encoding, so the ASCII→UCS-2 conversion is done in inline assembly (see the Japanese page for the full listing; the pattern pushes arguments with `pushq`/`popq`, builds a UCS-2 buffer on the stack, and calls `OutputString` with the Win64 ABI).

---

## Build and run

### Using the Makefile (recommended)

```bash
cd tests/uefi

# Build & run
make clean && make && make run

# Individual steps
make compile    # .cm → .o
make link       # .o → .EFI
make setup-esp  # create the ESP layout
make run        # launch QEMU
```

### Manual build

```bash
# 1. Compile (UEFI PE/COFF object file)
cm compile --target=uefi -o hello.o hello_world.cm

# 2. Link (EFI application)
lld-link /subsystem:efi_application /entry:efi_main /out:BOOTX64.EFI hello.o

# 3. Create the ESP layout
mkdir -p esp/EFI/BOOT
cp BOOTX64.EFI esp/EFI/BOOT/BOOTX64.EFI

# 4. Launch QEMU
qemu-system-x86_64 \
    -drive if=pflash,format=raw,readonly=on,file=OVMF.fd \
    -drive format=raw,file=fat:rw:esp \
    -net none -nographic -serial mon:stdio
```

---

## Caveats

### Win64 ABI (Microsoft x64 calling convention)

UEFI uses the **Win64 ABI** on x86_64. Arguments go in `RCX`, `RDX`, `R8`, `R9`, and a 32-byte shadow space is required.

```
arg1: RCX
arg2: RDX
arg3: R8
arg4: R9
return: RAX
shadow space: RSP-32 (reserve before the call)
```

### The pushq/popq pattern

When moving values into hard-coded registers in inline ASM, always use `pushq`/`popq` — otherwise you may clash with LLVM's register allocation.

```cm
// ❌ Dangerous: LLVM may be using the same register
__asm__("movq ${r:val}, %rcx");

// ✅ Safe: avoid conflicts with pushq/popq
__asm__(`
    pushq ${r:val};
    popq %rcx;
`);
```

`pushq` writes below the stack pointer, but functions for UEFI (Win64 ABI) and `--target=baremetal-x86` never keep locals in the area below the stack pointer (the red zone), so locals are not corrupted (see [Bare-Metal Development](baremetal.html)).

### Automatic clobber detection

Since v0.14.0 the compiler detects hard-coded registers inside inline ASM and adds them to LLVM's clobber list automatically.
This keeps values that are live across the ASM (such as arguments) out of those registers, so they are not overwritten.

- It also applies to `__asm__` without operands
- 32-, 16- and 8-bit names such as `%ecx`, `%r8d`, `%r9w`, `%dl` and `%sil` are detected as their 64-bit register
- Registers that an instruction writes implicitly (`cpuid`, `rdmsr`, `callq` and so on) are not detected, so save them yourself, for example with `pushq`/`popq`

Since v0.18.0, inline ASM with operands is also treated as clobbering the condition flags (EFLAGS).
A comparison computed before an `__asm__` is never reused by a branch after it.

### Functions whose body is only `__asm__`

A function that returns no value (`void`) and whose body is only `__asm__` containing `ret` or `iretq` is emitted without a prologue.
Each operand is replaced with the Win64 argument register of the parameter that the variable name refers to (`rcx`, `rdx`, `r8`, `r9` from the first parameter).

```cm
// val becomes rdx and dst becomes rcx (the order of the operands does not matter)
export void store(ulong* dst, ulong val) {
    __asm__("movq ${r:val}, (${r:dst}); ret");
}
```

- A 32-bit parameter is written as `%ecx`, `%edx` and so on
- The fifth and later parameters are passed on the stack, so writing them as operands is a compile error
- Variables that are not parameters (locals and globals) cannot be operands either
- Only the `r`, `=r`, `+r` and `g` constraints can be used (others such as `m` are a compile error)
- A function that only mentions `ret` in a label name or a comment is emitted as an ordinary function

Operand names must be variable names: a name that does not exist is a compile error, and fields, elements and expressions must be assigned to a local variable first.
In an ordinary function with a prologue as well, a pointer parameter written as an operand passes the pointer value (the address), not the value it points to.
The `self` of a method in an impl for a primitive type (such as `impl long for I`) is a value, not a pointer, so its value is passed.
Operand names follow the scoping rules of ordinary identifiers.

- Inside a namespace, constants and variables of the same namespace can be written without qualification
- Inside a lambda, variables of the enclosing function are captured as with ordinary identifiers
  - A capture is a copy, so writing to it with `=` or `+` is a compile error
  - Constants of the enclosing function cannot be used as immediates
  - A global variable used only in the instruction text is not captured and can be written directly
  - A global variable that the lambda body also reads in an expression is captured, so writing to it with `=` or `+` is a compile error, as with an assignment
- Inside a generic function, constants that depend on a type parameter (such as `__sizeof__(T)`) cannot be used as immediates, so pass them in a register operand such as `${r:SZ}`

See [Inline assembly](../../../ja/advanced/inline-asm.html) (Japanese) for the full rules.

---

### Initializing global variables (v0.18.0)

Global variables can be used in UEFI applications as well.

- An initializer made only of constants (array and struct literals, casts such as `0xB8000 as ushort*`, operations on `usize` or `ufloat`, `&other_global`) becomes the initial value in the data of the EFI image
  - See "Initializing Global Variables (v0.18.0)" in [Variables and Types](../../basics/variables.html) for the expressions that qualify and the ones evaluated at run time even when they only combine constants
- An initializer that is only known at run time, such as a function call, is evaluated once, in declaration order, before the body of `efi_main`

```cm
struct Cfg {
    ulong base;
    ulong irq;
}

ulong seed() {
    return 4242;
}

Cfg g_cfg = Cfg { base: 0x3F8, irq: 4 };  // data in the EFI image
ushort* g_vga = 0xB8000 as ushort*;       // data in the EFI image
ulong g_seed = seed();                    // evaluated before the body of efi_main

ulong efi_main(void* image_handle, void* system_table) {
    return g_cfg.base + g_seed;
}
```

Up to v0.17, these initializers only ran at the start of `main`, so in a UEFI application, which starts at `efi_main`, they silently stayed `0` or `null`.

---

## Related links

- [Inline assembly](../../../ja/advanced/inline-asm.html) — details of `__asm__`
- [Release notes v0.14.0](../../../../releases/v0.14.0.html) — UEFI support changes
- [UEFI specification](https://uefi.org/specs/UEFI/2.10/) — official spec

---

<!-- nav -->
← Prev: [Compiler - LLVM Backend](index.html) | [Contents](index.html) | Next: [Bare-Metal Development Tutorial](baremetal.html) →
