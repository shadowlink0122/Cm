---
title: Threads
parent: Advanced
nav_order: 10
---

# Threads (native::thread)

Cm uses the `native::thread` module for multi-threaded programming.

## Basic Usage

### Creating and Joining Threads

```cm
import native::thread::spawn;
import native::thread::join;
import native::thread::sleep_ms;

void* worker(void* arg) {
    println("Worker: started");
    sleep_ms(100);
    println("Worker: done");
    return 42 as void*;
}

int main() {
    // Spawn a thread
    ulong t = spawn(worker as void*);
    
    // Wait for completion and get result
    int result = join(t);
    println("Result: {result}");  // Result: 42
    
    return 0;
}
```

## API Reference

### spawn

```cm
ulong spawn(void* fn);
```

Creates a new thread.

- **Parameter**: `fn` - Function to execute (`void* fn(void*)` type)
- **Returns**: Thread handle

### spawn_with_arg

```cm
ulong spawn_with_arg(void* fn, void* arg);
```

Creates a new thread and passes one argument to it.

- **Parameters**: `fn` - Function to execute (`void* fn(void*)` type), `arg` - Value passed to `fn`
- **Returns**: Thread handle

### join

```cm
int join(ulong handle);
```

Waits for thread completion and retrieves the result.

- **Parameter**: `handle` - Thread handle from `spawn`
- **Returns**: Return value from thread function (int)

### detach

```cm
void detach(ulong handle);
```

Detaches a thread. Detached threads run in the background and are terminated when the main thread exits.

### sleep_ms

```cm
void sleep_ms(int ms);
```

Suspends the current thread for the specified milliseconds.

## Parallel Processing Example

```cm
import native::thread::spawn;
import native::thread::join;
import native::thread::sleep_ms;

void* calc10(void* arg) {
    sleep_ms(50);
    return 10 as void*;
}

void* calc20(void* arg) {
    sleep_ms(50);
    return 20 as void*;
}

int main() {
    // Spawn threads in parallel
    ulong t1 = spawn(calc10 as void*);
    ulong t2 = spawn(calc20 as void*);
    
    // Wait for both to complete
    int r1 = join(t1);
    int r2 = join(t2);
    
    println("Total: {r1 + r2}");  // Total: 30
    
    return 0;
}
```

## Passing Values to a Thread

Besides named functions, a lambda without captures can be passed as `fn` to `spawn` and `spawn_with_arg`.
A lambda that captures outer variables cannot be passed (v0.18.0; a capturing closure cannot be cast to `void*`, so it is a compile error).

```cm
int value = 123;
ulong t = spawn(((void* arg) => {
    println("value={value}");  // captures value
    return 0 as void*;
}) as void*);  // error: Cannot cast a capturing closure to '*void'
```

Pass the values the thread needs through the argument of `spawn_with_arg`.

```cm
import native::thread::spawn_with_arg;
import native::thread::join;

int main() {
    int value = 123;
    ulong t = spawn_with_arg(((void* arg) => {
        int n = arg as int;  // receive the value through the argument
        println("value={n}");  // value=123
        return 0 as void*;
    }) as void*, value as void*);
    join(t);
    return 0;
}
```

A lambda that uses a global variable is also treated as capturing, so write code that uses global variables as a named function (see [Lambda Expressions](lambda.html) for the capture rules).

## join vs detach

| Operation | Behavior |
|-----------|----------|
| `join(t)` | Waits for completion, retrieves result |
| `detach(t)` | Runs in background, result not retrievable |

### detach Caveats

Detached threads are forcefully terminated when the main thread exits:

```cm
void* long_task(void* arg) {
    // Takes 1 second
    sleep_ms(1000);
    println("Done");  // Won't print if main exits first
    return 0 as void*;
}

int main() {
    ulong t = spawn(long_task as void*);
    detach(t);
    
    // Main exits after 100ms
    sleep_ms(100);
    // → long_task is forcefully terminated
    
    return 0;
}
```

## Internal Implementation

`native::thread` directly uses POSIX `pthread`:

- `spawn` → `pthread_create`
- `join` → `pthread_join`
- `detach` → `pthread_detach`
- `sleep_ms` → `usleep`

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [FFI (Foreign Function Interface)](ffi.html) | [Contents](index.html) | Next: [Constants and Constant Expressions (const)](const.html) →
