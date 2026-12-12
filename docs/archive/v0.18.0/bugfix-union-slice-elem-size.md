# v0.18.0 バグ修正: ペイロード付きenumのスライス要素サイズ不足（黙ったペイロード破損）

セルフホストコンパイラのASTをタグ付きユニオンへ移行する検証で発見した「静かに誤コンパイルする」欠陥の記録。

## 症状

異なる構造体ペイロードを持つenum（タグ付きユニオン）をスライスへ格納すると、値が黙って破損する。

```cm
enum Expr { Num(NumLit), Binary(BinaryOp) }   // NumLit{long}, BinaryOp{int,int,int}
Expr[] arena = [];
arena.push(Expr::Num(NumLit{value: 42}));
arena.push(Expr::Binary(BinaryOp{lhs: 7, rhs: 8, op: 3}));
// → num 4294967338（隣の要素のタグがlong読み出しへ混入）
// → bin 7 0 0（後半フィールドが書き込まれない）
```

ローカル変数への直接格納は正常で、スライス格納のみjit/native両方で破損する。

## 真因

スライスのblob要素ストライドはMIRの `LoweringContext::layout_size` が決めるが、タグ付きユニオン型は
`__TaggedUnion_<名前>` のStruct型として到達し、struct_defsに実体が無いためフォールバックの8バイトを返していた。
codegen側は `{i32 tag, [N x i8] payload}`（N=最大バリアントサイズ）で正しくレイアウトするため、
ストライド8で敷き詰められた要素が互いに重なり、タグ混入・フィールド消失として顕在化する。

## 修正

- `LoweringContext` にMIRのenum定義一覧（`mir_program.enums`）を配線し、`find_tagged_enum` で
  `__TaggedUnion_`接頭辞・ジェネリック引数・特殊化サフィックスを剥がして定義を引けるようにした。
- `layout_size` はタグ付きユニオン名に対して「4（タグ）+ 最大バリアントの自然レイアウトサイズ」を
  4アライメントで返し、codegenの実レイアウトと一致させた。`layout_align` も同様に4を返す。

## 回帰テスト

- `tests/common/types/enums/payload_slice.cm` — 3種のペイロード（long・int×3・string）を持つenumの
  スライス格納・matchでの取り出しをjit/nativeで検証する（SVは対象外プラットフォーム）。
