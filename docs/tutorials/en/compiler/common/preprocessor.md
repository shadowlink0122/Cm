---
title: Preprocessor
parent: Compiler
nav_order: 7
---

[日本語](../../../ja/compiler/common/preprocessor.html)

# Compiler - Preprocessor (Conditional Compilation)

**Difficulty:** 🟡 Intermediate  
**Duration:** 15 min

## 📚 What You'll Learn

- Conditional compilation basics (`#ifdef` / `#ifndef` / `#else` / `#end`)
- Built-in constants (architecture, OS, compiler info)
- Practical multi-platform code examples
- Switching by `--target` (`//! platform:` and `#[target(...)]`)

---

## What is Conditional Compilation?

Cm's preprocessor **filters source code before compilation**. You can switch code based on the target architecture or operating system.

```cm
import std::io::println;

int main() {
    #ifdef __x86_64__
        println("Running on x86_64");
    #end

    #ifdef __arm64__
        println("Running on ARM64");
    #end

    return 0;
}
```

---

## Directives

| Directive | Description |
|-----------|-------------|
| `#ifdef SYMBOL` | Include following code if symbol is defined |
| `#ifndef SYMBOL` | Include following code if symbol is NOT defined |
| `#else` | Alternative branch for preceding `#ifdef` / `#ifndef` |
| `#end` | End a conditional block |

> ⚠️ Note: Cm uses `#end`, not `#endif` as in C/C++.

---

## Basic Usage

### ifdef / end

```cm
#ifdef __macos__
    // Code only executed on macOS
    println("macOS detected");
#end
```

### ifdef / else / end

```cm
#ifdef __x86_64__
    println("x86_64 architecture");
#else
    println("Other architecture");
#end
```

### ifndef

```cm
#ifndef __DEBUG__
    // Only in release builds
    println("Release mode");
#end
```

### Nesting

```cm
#ifdef __macos__
    #ifdef __arm64__
        println("Apple Silicon Mac");
    #else
        println("Intel Mac");
    #end
#end
```

---

## Built-in Constants

### Architecture

| Constant | Description |
|----------|-------------|
| `__x86_64__` | x86_64 (64-bit Intel/AMD) |
| `__x86__` | x86 (includes 32-bit compat) |
| `__arm64__` | ARM64 (Apple Silicon, etc.) |
| `__aarch64__` | AArch64 (alias for `__arm64__`) |
| `__i386__` | i386 (32-bit x86) |
| `__riscv__` | RISC-V |

### Operating System

| Constant | Description |
|----------|-------------|
| `__macos__` | macOS |
| `__apple__` | Apple platforms |
| `__linux__` | Linux |
| `__windows__` | Windows |
| `__freebsd__` | FreeBSD |
| `__unix__` | Unix-like (macOS/Linux/FreeBSD) |

### Compiler & Build Info

| Constant | Description |
|----------|-------------|
| `__CM__` | Cm compiler (always defined) |
| `__DEBUG__` | Defined in debug builds |
| `__64BIT__` | 64-bit environment |
| `__32BIT__` | 32-bit environment |

---

## Practical Examples

### Multi-Architecture Inline Assembly

```cm
import std::io::println;

int main() {
    int x = 50;

    #ifdef __x86_64__
        // x86_64: AT&T syntax
        __asm__("addl $$10, ${+r:x}");
    #else
        // ARM64: AArch64 syntax
        __asm__("add ${+r:x}, ${+r:x}, #10");
    #end

    println("Result: {x}");  // 60
    return 0;
}
```

### OS-Specific Code

```cm
int main() {
    #ifdef __macos__
        println("macOS specific code");
    #end

    #ifdef __linux__
        println("Linux specific code");
    #end

    #ifdef __windows__
        println("Windows specific code");
    #end

    return 0;
}
```

### Debug-Only Code

```cm
import std::io::println;

void process_data(int value) {
    #ifdef __DEBUG__
        println("Debug: process_data({value})");
    #end

    // ... main logic ...
}
```

---

## Switching by Target (`//! platform:` and `#[target(...)]`)

The architecture and OS constants of `#ifdef` describe the host environment.
To switch code by the output chosen with `--target`, use these two mechanisms.

- `//! platform:` — declares the targets the whole file is meant for, and building it for another target is an error
- `#[target(...)]` — keeps a declaration (function, struct, and so on) only for the matching targets

### Accepted Names

Both accept every name and alias that `--target` accepts.

| Name | Matching targets |
|-----|------------------|
| `native`, `jit` | Native (including JIT execution by `cm run` and `cm test`) |
| `wasm` | WebAssembly |
| `js`, `ts` | JavaScript and TypeScript |
| `web` | JavaScript for browsers |
| `sv`, `verilog`, `systemverilog` | SystemVerilog |
| `uefi` | UEFI application |
| `baremetal`, `bm` | Every bare-metal target (ARM and x86) |
| `baremetal-arm` | Bare-metal ARM Cortex-M (including `--target=bm`) |
| `baremetal-x86`, `bm-x86` | Bare-metal x86_64 |

- `jit` and `baremetal` can only be written in conditions; they are not valid `--target` values
- `--target=bm` is a shorthand that selects `baremetal-arm`, but `bm` written in a condition matches every bare-metal target, the same as `baremetal`
- In `#[target(...)]`, write names containing a hyphen as strings, such as `"bm-x86"`

### //! platform:

Write it within the first five lines of the file.

```cm
//! platform: baremetal-x86

int main() {
    return 0;
}
```

- Separating names with `|`, as in `js|web`, allows building for any of them
- A leading `!`, as in `!js|sv`, allows building for every target except the listed ones
- The directive is checked against the given `--target` regardless of the command (without `--target`, the target is `js` with `--emit-js` and `native` otherwise)
- For a file with this directive, passing a name that is not a valid `--target` value (such as `jit` or `baremetal`) to `--target` is an `unknown target` error
- `cm test` runs a file whose directive lists an SV name (`sv` or its aliases) in SV simulation, and other files on the JIT (a negated form such as `!js|sv` runs on the JIT)
- Building for a target that does not match reports the `--target` values that can build the file

```
error: this file targets platform 'baremetal-x86' (current: baremetal-arm)
  file: kernel.cm
hint: this file can be built with --target=baremetal-x86
```

### #[target(...)]

Right after parsing, declarations that do not match the current target are removed.
Because they are removed before type checking, declarations that call APIs of other targets do not cause errors.

```cm
import std::io::println;

#[target(native)]
string backend() {
    return "native";
}

#[target(js)]
string backend() {
    return "js";
}

int main() {
    println(backend());
    return 0;
}
```

```bash
cm run program.cm
cm run --target=js program.cm
cm compile --target=ts program.cm -o program.ts
```

- `cm run program.cm` selects the `#[target(native)]` version and prints `native`
- `cm run --target=js` converts the program to JavaScript and runs it with Node.js, so it selects the `#[target(js)]` version and prints `js`
- The output of `cm compile --target=ts` also contains the `#[target(js)]` version

The rules for `#[target(...)]` conditions are as follows.

- Arguments of one attribute are combined with OR (`#[target(js, wasm)]` means js or wasm), and multiple attributes are combined with AND
- A leading `!` negates a name (`#[target(!sv)]`), and `active` always matches
- `js` and `ts` also match `web` (they do not in `//! platform:`)
- Bare-metal names match every bare-metal target without distinguishing ARM and x86 (`//! platform:` distinguishes them as in the table above)

The current target is the output of the code that is actually generated and run.

- `cm compile` uses the output chosen with `--target` (without `--target`, the target is `js` with `--emit-js` and `native` otherwise)
- `cm run` and `cm test` use the environment that runs the program
  - `--target=js`, `ts`, and `web` convert the program to JavaScript and run it with Node.js, so the target is `js` (even with `--target=web`, browser-only `#[target(web)]` declarations are not selected)
  - Without `--target`, and with `--target=uefi` or a bare-metal name, the program runs on the host JIT, so the target is `native`
  - `--target=wasm` and `sv` cannot be run, so they are rejected before declarations are filtered (build with `cm compile`; use `cm test` for SV simulation)

For bare-metal and UEFI targets, `__BAREMETAL__` and `__NO_STD__` are also defined for `#ifdef` (UEFI additionally defines `__UEFI__` and `__EFI__`).

---

## How It Works

The preprocessor operates **before the lexer** at the source code level:

```
Source Code → ImportPreprocessor → ConditionalPreprocessor → Lexer → Parser
```

- Directive lines are **replaced with blank lines**, preserving line numbers
- Error messages correctly reference original source file line numbers

---

## Important Notes

- `#ifdef` / `#end` must always be **paired**. Missing `#end` causes errors
- Directives should be at the **beginning of a line** (leading whitespace is OK)
- Built-in constants are detected from the **host compiler's environment**

---

## Next Steps

✅ Understood conditional compilation basics  
✅ Know how to use built-in constants  
✅ Learned multi-platform coding patterns  
✅ Learned how to switch code by target with `//! platform:` and `#[target(...)]`  
⏭️ Next, learn about [Optimization](optimization.html)

---

**Previous:** [Wasm](../wasm/index.html)  

## Related Topics

- [must keyword](../../advanced/must.html) - Preventing dead code elimination
- [Macros](../../advanced/macros.html) - Compile-time constants

---

**Last Updated:** 2026-12-16

---

<!-- nav -->
← Prev: [Compiler - Usage](usage.html) | [Contents](../index.html) | Next: [Linter (cm lint)](linter.html) →
