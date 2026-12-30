---
title: 関数ポインタ
parent: Tutorials
---

[English](../../en/advanced/function-pointers.html)

# 高度な機能編 - 関数ポインタ

**難易度:** 🔴 上級  
**所要時間:** 25分

## 関数ポインタの宣言

```cm
int add(int a, int b) {
    return a + b;
}

int multiply(int a, int b) {
    return a * b;
}

int main() {
    int*(int, int) op;

    op = add;
    int result1 = op(10, 20);
    
    op = multiply;
    int result2 = op(10, 20);
    
    return 0;
}
```

## 高階関数

```cm
int apply(int*(int, int) fn, int x, int y) {
    return fn(x, y);
}

int max(int a, int b) {
    return a > b ? a : b;
}

int min(int a, int b) {
    return a < b ? a : b;
}

int main() {
    int max_val = apply(max, 10, 5);
    int min_val = apply(min, 10, 5);
    return 0;
}
```

### 式が生む関数ポインタの呼び出し

関数の返り値など、式が生む関数ポインタは直接呼び出せないので、まず変数へ束ねてから呼び出します。

```cm
int*(int, int) getop() {
    return max;
}

// 移植可能: 変数へ束ねてから呼ぶ
int*(int, int) f = getop();
int r = f(10, 5);
```

`getop()(10, 5)` や `fs[0](10, 5)`（関数ポインタ配列の要素）のように束ねずに直接呼ぶ形は、コンパイルエラーになり、変数へ束ねるよう診断されます（未対応の機能ではなく、拒否するのが正しい動作です）。
js/ts ターゲットは、現時点ではこの形を受け付けます。
メソッド呼び出しの結果として得た関数ポインタをその場で呼ぶ `ops.pick()(10, 5)` の形も同じ扱いです（v0.18.0）。
ラムダ式の即時呼び出し（`((int x) => x * 2)(21)`）と、括弧で囲んだ関数ポインタ型フィールドの呼び出し（`(h.f)(10, 5)`）は、全ターゲットで直接呼び出せます。

## void戻り値の関数ポインタ

```cm
void print_upper(string s) {
    println(s.toUpperCase());
}

void print_lower(string s) {
    println(s.toLowerCase());
}

int main() {
    void*(string) printer;

    printer = print_upper;
    printer("Hello");
    
    printer = print_lower;
    printer("WORLD");
    
    return 0;
}
```

---

**前の章:** [演算子オーバーロード](operators.html)  
**次の章:** [文字列操作](strings.html)

---

**最終更新:** 2026-02-08

---

<!-- nav -->
← 前: [高度な機能編 - 演算子オーバーロード](operators.html) ｜ [目次](index.html) ｜ 次: [ラムダ式](lambda.html) →
