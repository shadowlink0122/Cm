/-!
# `NAT-CPU-01` で動かすプログラム

CPUの機能によって、生成される命令が変わりやすい計算（ベクトル化されるループ、浮動小数、ビットの操作、64ビットの整数）を集める。
期待する出力は、同じ計算をLeanで行って作る（浮動小数は、誤差の出ない値だけを使う）。
-/

namespace CmVerify.Items.Nat.Cpu01

def source : String := "import std::io::println;

int bits(ulong v) {
    int n = 0;
    ulong x = v;
    while (x != 0) {
        n += (x & (1 as ulong)) as int;
        x = x >> 1;
    }
    return n;
}

double half(double x) {
    return x / 2.0;
}

float scale(float x, float y) {
    return x * y;
}

long mix(long a, long b) {
    return a * b / 97 % 100003;
}

int main() {
    int[64] a = [];
    for (int i = 0; i < 64; i++) {
        a[i] = i * i - 5;
    }
    long sum = 0;
    int top = 0;
    for (int i = 0; i < 64; i++) {
        sum += (a[i] * a[i]) as long;
        top = a[i] > top ? a[i] : top;
    }
    println(\"{sum} {top}\");
    double[32] d = [];
    for (int i = 0; i < 32; i++) {
        d[i] = (i as double) * 0.25;
    }
    double total = 0.0;
    for (int i = 0; i < 32; i++) {
        total += d[i] * d[i];
    }
    println(\"{total}\");
    println(\"{half(5.0)} {scale(1.5 as float, 4.5 as float)}\");
    println(\"{bits(1034834473200 as ulong)}\");
    println(\"{mix(123456789, 1000003)}\");
    string word = \"abd\";
    println(\"{word > \\\"abc\\\"}\");
    return 0;
}
"

/-- 小数点より後ろが4分の1の刻みの値を、最短の10進で書く -/
def quarters (n : Nat) : String :=
  toString (n / 4) ++ (match n % 4 with | 1 => ".25" | 2 => ".5" | 3 => ".75" | _ => "")

def lines : List String :=
  let a := (List.range 64).map fun (i : Nat) => ((i * i : Nat) : Int) - 5
  let sixteenths := (List.range 32).foldl (fun s i => s + i * i) 0
  let bits := (List.range 64).foldl (fun s i => s + 1034834473200 / 2 ^ i % 2) 0
  [s!"{a.foldl (fun s x => s + x * x) 0} {a.foldl max 0}",
   quarters (sixteenths / 4),
   s!"{quarters (5 * 4 / 2)} {quarters (3 * 9 * 4 / 4)}",
   toString bits,
   toString (123456789 * 1000003 / 97 % 100003 : Nat),
   "true"]

-- 0.25刻みの値の2乗の和が、0.25刻みになる
#guard (List.range 32).foldl (fun s i => s + i * i) 0 % 4 == 0
#guard lines == ["205595296 3964", "651", "2.5 6.75", "20", "38833", "true"]

end CmVerify.Items.Nat.Cpu01
