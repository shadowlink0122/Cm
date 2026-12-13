---
title: match Expression
parent: Tutorials
---

[日本語](../../ja/advanced/match.html)

# Advanced - match Expression

**Difficulty:** 🔴 Advanced  
**Time:** 35 minutes

## 📚 What you'll learn

- Basic syntax of `match`
- Pattern matching
- Pattern guards
- Exhaustiveness checking
- Matching with Enums

---

## Basic match

### Literal Patterns

```cm
int value = 2;

match (value) {
    0 => println("zero"),
    1 => println("one"),
    2 => println("two"),
    3 => println("three"),
    _ => println("other"),
}
```

**Syntax:**
- `match (expression) { Pattern => Body, ... }`
- `_` is a wildcard (matches anything)
- Patterns are separated by `,`
- Arms are evaluated from top to bottom, and only the first matching arm runs

### Block Body

```cm
match (value) {
    0 => {
        println("This is zero");
        println("Nothing here");
    },
    1 => {
        println("This is one");
        println("First number");
    },
    _ => {
        println("Other number");
    },
}
```

### Returning a Value (Expression Form)

A match whose arms are all expression bodies (`Pattern => expr`) can be used as a value-producing expression.

```cm
string name = match (value) {
    0 => "zero",
    1 => "one",
    2 => "two",
    _ => "other",
};
```

A function call written directly as the scrutinee is evaluated exactly once.

```cm
int x = match (getv(21)) {
    Result::Ok(v) => v,
    Result::Err(e) => -1,
};
```

Note: an expression-form match nested inside an arm's expression body cannot use a function call as its scrutinee (use a block-form arm and bind the call result to a variable first).

Anonymous struct literals can be used as arm values (the type name is filled in from the expected type of the whole match). A `{` right after `=>` is parsed as a struct literal expression when it has the `{fieldName:` shape, and as a block body otherwise.

```cm
struct Point { int x; int y; }

Point p = match (k) {
    1 => {x: 1, y: 2},
    _ => {x: 3, y: 4},
};
```

---

## Enum Patterns

### Basic Usage

```cm
enum Status {
    Ok = 0,
    Error = 1,
    Pending = 2
}

void handle_status(int s) {
    match (s) {
        Status::Ok => println("Success!"),
        Status::Error => println("Failed!"),
        Status::Pending => println("Waiting..."),
    }
}

int main() {
    int status = Status::Ok;
    handle_status(status);
    return 0;
}
```

### Enum with Wildcard

```cm
enum Color {
    Red = 0,
    Green = 1,
    Blue = 2,
    Yellow = 3,
    Cyan = 4
}

void classify_color(int c) {
    match (c) {
        Color::Red => println("Primary: Red"),
        Color::Green => println("Primary: Green"),
        Color::Blue => println("Primary: Blue"),
        _ => println("Secondary color"),
    }
}
```

---

## Pattern Guards

### Basic Guards

```cm
int classify(int n) {
    match (n) {
        v if v < 0 => println("Negative"),
        v if v == 0 => println("Zero"),
        _ => println("Positive"),
    }
    return 0;
}
```

**Syntax:** `Pattern if Condition => Body`

### Evaluation Order and Bindings

The arms of a match are evaluated by the following rules (the same in statement form and expression form; v0.18.0).

- Arms are evaluated from top to bottom, and only the first matching arm is selected.
- When the pattern matches but the guard is false, the arm is not selected and evaluation moves on to the next arm.
- Names bound by the pattern (variable bindings and enum payload bindings) can be used in both the guard and the arm body.
- Guarded arms do not count toward exhaustiveness, so an arm without a guard (such as `_`) is required (see "Exhaustiveness Checking" below).

```cm
int clamp(Option<int> o) {
    return match (o) {
        Option::Some(v) if v > 100 => 100,  // a false guard falls through to the next arm
        Option::Some(v) => v,
        Option::None => 0,
    };
}

int main() {
    println("{clamp(Option::Some(250))}");  // 100
    println("{clamp(Option::Some(42))}");   // 42
    println("{clamp(Option::None)}");       // 0
    return 0;
}
```

### Complex Conditions

```cm
int analyze(int n) {
    match (n) {
        x if x % 2 == 0 && x > 0 => println("Positive even"),
        x if x % 2 == 0 && x < 0 => println("Negative even"),
        x if x % 2 != 0 && x > 0 => println("Positive odd"),
        x if x % 2 != 0 && x < 0 => println("Negative odd"),
        _ => println("Zero"),
    }
    return 0;
}
```

### Range Checks

```cm
void check_score(int score) {
    match (score) {
        s if s >= 90 => println("Grade: A"),
        s if s >= 80 => println("Grade: B"),
        s if s >= 70 => println("Grade: C"),
        s if s >= 60 => println("Grade: D"),
        _ => println("Grade: F"),
    }
}
```

---

### Numeric Literal and Range Patterns

Negative numeric literals can be written directly in patterns (supported in v0.17.0). Range patterns use `...` (three dots) and include both ends.

```cm
string classify(int x) {
    match (x) {
        -1 => { return "minus one"; }
        -10...-5 => { return "low range"; }
        0 => { return "zero"; }
        1...5 => { return "small"; }
        _ => { return "other"; }
    }
}
```

An exhaustive match whose arms all `return` (with `_` or full enum variant coverage) is recognized as terminating by the return-coverage analysis, so no dummy return is needed after the match.

## Variable Binding Patterns

### Reusing Variables

```cm
int describe(int n) {
    match (n) {
        x if x % 2 == 0 => println("{x} is even"),
        x => println("{x} is odd"),
    }
    return 0;
}
```

Binding names follow these rules (v0.18.0).

- A binding cannot reuse the name of a variable or parameter that is already visible in the same function.
  - Naming the binding `n` in the example above is a compile error: `Variable 'n' is already declared in an enclosing scope (a variable cannot be redeclared in a nested scope of the same function; use a different name)`.
- Different arms can use the same binding name.

### Calculations

```cm
void fizzbuzz(int n) {
    match (n) {
        x if x % 15 == 0 => println("FizzBuzz"),
        x if x % 3 == 0 => println("Fizz"),
        x if x % 5 == 0 => println("Buzz"),
        x => println("{x}"),
    }
}

int main() {
    for (int i = 1; i <= 15; i++) {
        fizzbuzz(i);
    }
    return 0;
}
```

### Bindings and Ownership

Pattern bindings (variable bindings and enum payload bindings) only refer to the matched value; they do not take ownership of it (v0.18.0).
When a binding refers to a value with a destructor, the value is not destroyed at the end of the arm; it is destroyed exactly once, when the owner of the matched value goes out of scope.
See [Ownership](../types/ownership.html) for details.

---

## Exhaustiveness Checking

### Enum Exhaustiveness

```cm
enum TrafficLight {
    Red = 0,
    Yellow = 1,
    Green = 2
}

void handle_light(int light) {
    match (light) {
        TrafficLight::Red => println("Stop"),
        TrafficLight::Yellow => println("Caution"),
        TrafficLight::Green => println("Go"),
        // Covers all cases
    }
}
```

### Exhaustiveness Error

```cm
// Compile Error: Not all cases are covered
/*
void incomplete(int light) {
    match (light) {
        TrafficLight::Red => println("Stop"),
        TrafficLight::Yellow => println("Caution"),
        // TrafficLight::Green is missing!
    }
}
*/
```

### Solving with Wildcard

```cm
void with_default(int light) {
    match (light) {
        TrafficLight::Red => println("Stop"),
        TrafficLight::Yellow => println("Caution"),
        _ => println("Go or other"),
        // Wildcard covers the rest
    }
}
```

### Guarded Arms and Exhaustiveness

A guarded arm misses the values for which its guard is false, so it does not count toward exhaustiveness (v0.18.0).
A match that covers its values only with guarded arms is a compile error: `Non-exhaustive match: arms with a guard do not count toward exhaustiveness because the guard may be false (add an arm without a guard, such as '_')`.

```cm
// Compile Error: guarded arms alone are not exhaustive
/*
void check(int v) {
    match (v) {
        1 => println("one"),
        _ if v > 100 => println("big"),
        // No arm without a guard!
    }
}
*/

// Add an arm without a guard
void check(int v) {
    match (v) {
        1 => println("one"),
        _ if v > 100 => println("big"),
        _ => println("other"),
    }
}
```

---

## match vs switch

### switch

```cm
int value = 2;

switch (value) {
    case(0) {
        println("zero");
    }
    case(1) {
        println("one");
    }
    case(2) {
        println("two");
    }
    else {
        println("other");
    }
}
```

### match

```cm
int value = 2;

match (value) {
    0 => println("zero"),
    1 => println("one"),
    2 => println("two"),
    _ => println("other"),
}
```

**Benefits of match:**
- ✅ No break needed
- ✅ Exhaustiveness checking
- ✅ Pattern guards
- ✅ Variable binding

---

## Practical Examples

### HTTP Status Codes

```cm
enum HttpStatus {
    Ok = 200,
    NotFound = 404,
    InternalError = 500
}

void handle_response(int status) {
    match (status) {
        HttpStatus::Ok => println("Success"),
        HttpStatus::NotFound => println("Page not found"),
        HttpStatus::InternalError => println("Server error"),
        s if s >= 400 && s < 500 => println("Client error: {s}"),
        s if s >= 500 => println("Server error: {s}"),
        _ => println("Other status: {status}"),
    }
}
```

### Game State Management

```cm
enum GameState {
    Menu = 0,
    Playing = 1,
    Paused = 2,
    GameOver = 3
}

void update_game(int state) {
    match (state) {
        GameState::Menu => println("Show menu"),
        GameState::Playing => println("Update game logic"),
        GameState::Paused => println("Show pause screen"),
        GameState::GameOver => println("Show game over"),
    }
}
```

---

## Common Mistakes

### ❌ Wildcard Order

```cm
// Wrong: Wildcard matches first, making others unreachable
match (value) {
    _ => println("Any"),  // Matches everything
    0 => println("Zero"), // Unreachable
    1 => println("One"),  // Unreachable
}
```

### ❌ Incomplete Patterns

```cm
enum Status { Ok = 0, Error = 1 }

// Error: Not exhaustive
/*
match (status) {
    Status::Ok => println("OK"),
    // Status::Error is missing
}
*/
```

### ❌ Missing Comma

```cm
match (value) {
    0 => println("zero"),
    1 => println("one")  // Missing comma!
    2 => println("two"),
}
```

---

## Practice Problems

### Problem 1: Day of Week
Convert a number (1-7) to a day name.

<details>
<summary>Example Answer</summary>

```cm
void print_day(int day) {
    match (day) {
        1 => println("Monday"),
        2 => println("Tuesday"),
        3 => println("Wednesday"),
        4 => println("Thursday"),
        5 => println("Friday"),
        6 => println("Saturday"),
        7 => println("Sunday"),
        _ => println("Invalid day"),
    }
}

int main() {
    for (int i = 1; i <= 7; i++) {
        print_day(i);
    }
    return 0;
}
```
</details>

---

## Next Steps

✅ Understood match syntax  
✅ Can use pattern guards  
✅ Understood exhaustiveness checking  
⏭️ Next, learn about [Auto Implementation](with-keyword.html)

## Related Links

- [Enums](../types/enums.html) - Combined with match
- [switch](../basics/control-flow.html) - Traditional branching
- [Operators](../basics/operators.html) - Used in guards

---

**Previous:** [Type Constraints](../types/constraints.html)  

---

**Last Updated:** 2026-02-08

---

<!-- nav -->
← Prev: [Advanced Features](index.html) | [Contents](index.html) | Next: [Advanced - with Keyword (Auto Implementation)](with-keyword.html) →
