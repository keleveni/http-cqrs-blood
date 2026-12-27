# http-cqrs-blood

Blood 言語で実装する Feature-first + CQRS の HTTP API サーバー（設計は `README.md` を参照）。

## Blood スキル・ガイド
- 公式スキル: `.agents/skills/blood/SKILL.md`（未配置時は `ln -sfn "$HOME/.blood/default/share/skill" .agents/skills/blood`）
- 慣習・命名・スタイル: `blood guide naming` / `blood guide style` / `blood guide effects`

## 開発コマンド
- 普段の検証: `blood test`
- 仕上げ: `blood check && blood lint`

## このリポジトリの慣習
- **No stutter**: `namespace` と重複する語を関数名に含めない（例: `http_cqrs.app.recipe.create`）。
- **`Owner.Companion` 命名**: エンティティに付随する入力型・メソッドは `Recipe.Draft`, `Recipe.Patch`, `User.Draft` のように記述する。Go の `NewXxx` スタイルは避ける。
- **`priv` フィールド**: 同一パッケージ内なら読み取りは直接できるため、単純な getter は書かない（計算プロパティのみメソッド化）。
- **テストファイル**: `test_deps`（`verify` 等）をトップレベルで使う検証コードは `*_tests.blood` に置く。
