---
title: SV Backend - Semantic Guarantees
parent: Tutorials
nav_order: 17
---

[日本語](../../../ja/compiler/sv/semantics.html)

# SV Backend - Semantic Guarantees

Cm's SV backend is designed to guarantee that "logic written in Cm behaves with the same meaning in the generated SystemVerilog". This page explains the semantic correspondences strengthened in v0.15.1 (updated 2026-07-04) and the conversion rules you should know.

For basic usage, see the [SystemVerilog Backend](index.html).

---

## 1. Operator Precedence Follows the Cm Source Structure

In SystemVerilog, `==` binds tighter than `&`, so `a & 256 == 0` without parentheses is interpreted as `a & (256 == 0)`. The Cm compiler preserves the expression structure and always emits the necessary parentheses.

```cm
if ((r_qm & 256) == 0) { ... }
```

```systemverilog
// Generated SV: parentheses are preserved
if (((r_qm & 32'd256) == 32'd0)) begin ... end
```

Evaluation order matches exactly what you wrote, so even bit-manipulation-heavy logic such as a TMDS encoder can be written with confidence.

## 2. Signed Arithmetic Has the Same Semantics as Cm / LLVM

### Arithmetic Right Shift

Cm's `>>` is an arithmetic shift for signed types (same as the LLVM backend's `ashr`). SV's `>>` is always a logical shift, so `>>>` is emitted for signed operands.

```cm
int s = -8;
int r = s >> 2;   // -2 (arithmetic shift)
```

```systemverilog
shifted <= 32'(s >>> 32'sd2);  // arithmetic shift
```

### Shift Amount Masking and Logical Right Shift

As in the execution backends, the shift amount is taken modulo the operation width (the wider of the two operands) (v0.18.0). SV's `<<` / `>>` shift out every bit when the amount is at least the width, so a variable shift amount is emitted with a mask that matches the operation width.

```cm
left = s << n;       // int and int: when n is 32, same as s << 0
right = s >> n;      // both signed: arithmetic shift
logical = s >> u;    // uint u: right shift with an unsigned shift amount
ur = uv >> n;        // uint uv: right shift of an unsigned value
```

```systemverilog
left <= 32'(s << (n & 32'd31));
right <= 32'(s >>> (n & 32'd31));
logical <= 32'(s >> (u & 32'd31));  // logical shift
ur <= 32'(uv >> (n & 32'd31));      // logical shift
```

- A right shift is a logical shift (`>>`) when either operand is an unsigned integer type, and an arithmetic shift (`>>>`) when both are signed
- The mask width follows the wider operand (`& 8'd7` for two `utiny` operands, `& 32'd31` when `utiny` is mixed with `int`)
- A constant shift amount that is at least `0` and less than the operation width (such as `s >> 2` above) is emitted as-is, without a mask
- A shift that involves `bit[N]` is not masked and keeps SV's native semantics (an amount of at least the width shifts out every bit)

### Signed Constants

In SV, if one side of a comparison is unsigned, the **entire comparison becomes unsigned**. Cm emits constants according to their type, so negative checks like `s < 0` work correctly.

```cm
if (s < 0) { neg = 1; }   // int s
```

```systemverilog
if ((s < 32'sd0)) begin ... end  // 'sd = signed decimal
```

## 3. `as` Casts Are Emitted as Size Casts

A narrowing cast in the middle of an expression is emitted explicitly as an SV size cast `N'(expr)`. When the sign changes, `$signed()` / `$unsigned()` is used as well.

```cm
wide = ((a + 300) as utiny) + 1000;  // truncate to 8 bits, then add
```

```systemverilog
wide <= 8'((a + 32'd300)) + 32'd1000;  // if a=0, then 44 + 1000 = 1044
```

## 4. Variable Initial Values Become Power-On Initial Values

The declared initial values of module-level variables are emitted as SV register declaration initial values. FPGA synthesis treats them as initial values, and in simulation they prevent X propagation.

```cm
uint state = 0;
uint counter = 42;
```

```systemverilog
logic [31:0] state = 32'd0;
logic [31:0] counter = 32'd42;
```

As a result, the generated SV can be **simulated as-is** with iverilog / Verilator.

## 5. Enum Widths Are Computed from Explicit Tag Values

```cm
enum Status {
    IDLE = 0,
    ERROR = 100
}
```

```systemverilog
typedef enum logic [6:0] {  // 7 bits, wide enough to represent 100
    IDLE = 7'd0,
    ERROR = 7'd100
} Status;
```

Assignments to, and initial values of, variables declared with an enum type are emitted as member names or type-name casts, to match SV's strong typing of enums (v0.18.0).

```cm
Status st = Status::IDLE;   // lit, copy, sel have the same Status type

void update(posedge clk) {
    lit = Status::ERROR;                       // member constant
    copy = st;                                 // signal of the same enum type
    st = raw as Status;                        // integer value (uint raw)
    sel = err ? Status::ERROR : Status::IDLE;  // conditional operator
}
```

```systemverilog
Status st = IDLE;

lit <= ERROR;
copy <= st;
st <= Status'($signed(raw));
_t1005 = (err) ? 32'sd100 : 32'sd0;
sel <= Status'(_t1005);
```

- A constant that matches a member is emitted as the member name, and a read of a signal of the same enum type is emitted as-is
- Any other integer value (an `as` cast, a function return value, a function-local variable, the result of a conditional operator) is wrapped in the type-name cast `Status'(...)`
- A constant that matches no member (`5 as Status`) also becomes the type-name cast `Status'(5)`
- SV that assigns the integer literal directly is rejected by iverilog and Verilator as an implicit conversion to an enum

## 6. Array-Typed Ports Preserve Unpacked Dimensions

```cm
#[output] uint[4] data;
```

```systemverilog
output logic [31:0] data [0:3]  // dimensions are preserved
```

---

## Conversion Rule Quick Reference

| Cm | Generated SV | Notes |
|----|--------------|-------|
| `bool` | `logic` | |
| `int` / `uint` | `logic signed [31:0]` / `logic [31:0]` | tiny/short/long map to the corresponding widths |
| `s >> n` (both signed) | `s >>> (n & 32'd31)` | Arithmetic shift. The amount is masked to the operation width (in-range constants are emitted as-is) |
| `s >> u` (an unsigned operand) | `s >> (u & 32'd31)` | Logical shift |
| `x as utiny` (in expression) | `8'(x)` | Size cast |
| Integer assigned to an enum-typed variable | `Status'(x)` | Type-name cast. Member constants become member names |
| Sign changes like `int as uint` | `$unsigned(...)` / `$signed(...)` | |
| Signed constants | `32'sd5` etc. | Prevents unsigned comparison |
| `uint x = 42;` | `logic [31:0] x = 32'd42;` | Power-on initial value |
| `uint[N]` port | `logic [31:0] name [0:N-1]` | |
| `async void f(posedge clk)` | `always @(posedge clk)` | |
| `string` constant + index | packed vector + part select | `TITLE[(L-1-i)*8 +: 8]` |

## Guaranteed by Tests

These semantics are continuously verified by simulation-backed regression tests in `tests/sv/` (value verification with iverilog + vvp):

- `basic/precedence_mask` — precedence parentheses preservation
- `basic/cast_truncate` — narrowing casts in expressions
- `control/signed_shift` / `control/signed_const_cmp` — signed shift and comparison
- `basic/operators/shift_amount_mod` — shift amount masking and right shifts with an unsigned operand
- `control/for_loop` / `control/loop_break` / `control/nested_loop` — while-loop reconstruction, break, nesting
- `advanced/enum_explicit` / `advanced/reg_init` — explicit enum values and initial values
- `advanced/types/enum_fsm_switch` / `advanced/types/enum_assign_value` — assignments to enum-typed variables
- `memory/array_port` — array ports

## Unsupported features (explicit errors / no syntax)

Features that produce **explicit errors** on the SV target (execution-backend-only features):

| Feature | Error | Alternative |
|---|---|---|
| Pointer types | SV002 | design with signals/arrays |
| Non-const string > 3 chars | SV005 | const strings (localparam) |
| Floating point (float/double) | SV004 | fixed point, or vendor IP via extern struct |
| Dynamic arrays (slices) | SV006 | fixed-size arrays `T[N]` |

SV constructs with **no Cm syntax** (no support planned): `force/release`, `specify`, UDPs, drive strengths, `fork/join`, events, DPI-C, SV interface/modport (different from Cm interfaces; use hierarchy + structs), delays `#10` (used only inside generated testbenches).


---

<!-- nav -->
← Prev: [SV Backend - State Initialization and Simulation](state-sim.html) | [Contents](index.html) | Next: [Internals](../../internals/index.html) →
