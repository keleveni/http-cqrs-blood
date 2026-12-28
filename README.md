# http-cqrs-blood

[keleveni/grpc-cqrs-go](https://github.com/keleveni/grpc-cqrs-go) をベースに、**Blood** 言語の設計思想（型付きエフェクト・`fails` による網羅的エラー検査・`@derive(http.Api)`・`bsqlite`・組み込みモデル検査 / プロパティテスト）を活かして再設計した、Feature-first + CQRS の HTTP API サーバーです。

レシピとユーザーの管理、および ReBAC（Relationship-Based Access Control）による公開範囲・共有・所有権移譲の制御を提供します。

---

## 技術スタック

- **Blood** (`blood-lang`) - アプリケーション言語
- **`http` (`@derive(http.Api)`)** - API 契約の単一定義（サーバールーター＆型付きクライアント自動生成、ソケットレス結合テスト）
- **`bsqlite` (`@derive(sql.Row)`)** - SQLite 永続化・型安全な行マッピング（テスト時はインメモリ SQLite を利用可能）
- **`needs` / `service` / `layer` / `provide`** - 言語組み込みのコンパイル時 DI・エフェクト管理（Wire などの外部 DI ツール不要）
- **`fails`** - 返却しうるエラーの型レベル宣言・コンパイル時変換漏れ検出
- **組み込み `verify`（モデル検査）＆プロパティベーステスト** - ReBAC の安全性とカーソルページング不変条件の検証
- **前段リバースプロキシ / ゲートウェイ（Envoy / Caddy 等）** - TLS 終端・OIDC (JWKS) 検証・`X-Endpoint-API-UserInfo` ヘッダ伝播

---

## Go 版（`grpc-cqrs-go`）からの設計マッピング

Go 版で外部ツールや運用ルールで補っていた領域を、Blood の言語機能に置き換えます。

| 関心事 | Go 版（`grpc-cqrs-go`） | Blood 版（`http-cqrs-blood`） |
| :--- | :--- | :--- |
| API 定義 | Protobuf + Buf + protovalidate | `@derive(http.Api)` で `service` 定義からサーバー＆クライアント同時生成 |
| DI | Wire（コード生成） | `service` / `layer` / `needs` / `provide`（言語組み込み） |
| DB アクセス | PostgreSQL + sqlc + Atlas | `bsqlite` + `@derive(sql.Row)` |
| エラー変換漏れ対策 | ドキュメントコメント + API テスト | `fails { ... }` によりコンパイル時に網羅性チェック |
| 認可・ページング検証 | ユニットテスト + 結合テスト | 上記に加え、組み込み `verify`（モデル検査）＋プロパティテスト |
| 認証・TLS | 前段 Envoy が JWT 検証・TLS 終端 | 同じく前段ゲートウェイ前提（Blood の TLS は pre-alpha/未監査のため本番でも外部終端） |

---

## 機能要件（ドメイン・API）

### User ドメイン

| 操作 | HTTP エンドポイント案 | 概要 | 主なエラー |
| :--- | :--- | :--- | :--- |
| `CreateUser` | `POST /v1/users` | 認証済み `sub` を `user.id` として登録（`name`, `email`） | `400 Bad Request` / `401 Unauthorized` / `409 Conflict`（重複 `sub` または `email`） |

### Recipe ドメイン

#### Command（書き込み）

| 操作 | HTTP エンドポイント案 | 必要権限 | 概要 | 主なエラー |
| :--- | :--- | :--- | :--- | :--- |
| `CreateRecipe` | `POST /v1/recipes` | 認証済みかつ登録済みユーザー | レシピ作成＋作成者を `owner` tuple として同一トランザクションで登録 | `400`（未登録ユーザーを含む） / `401` |
| `UpdateRecipe` | `PUT /v1/recipes/{id}` | `edit`（`owner` / `editor`） | `title`, `description` の更新 | `400` / `401` / `403` / `404` |
| `ChangeVisibility` | `PATCH /v1/recipes/{id}/visibility` | `manage`（`owner` のみ） | 公開範囲を `public` / `private` へ変更 | `400` / `401` / `403` / `404` |
| `ShareRecipe` | `POST /v1/recipes/{id}/shares` | `share`（`owner` のみ） | 既存ユーザーに `editor` 権限を付与（未付与の相手のみ、`owner` 付与不可） | `400` / `401` / `403` / `404` / `409` |
| `UnshareRecipe` | `DELETE /v1/recipes/{id}/shares/{target_user_id}` | `share`（`owner` のみ） | `editor` 権限を解除（`owner` は解除不可） | `400` / `401` / `403` / `404` |
| `TransferOwnership` | `POST /v1/recipes/{id}/transfer-ownership` | `manage`（`owner` のみ） | `owner` を別ユーザーへ移譲。元の `owner` は `editor` になる | `400` / `401` / `403` / `404` |

#### Query（読み取り）

| 操作 | HTTP エンドポイント案 | 必要権限 | 概要 | 主なエラー |
| :--- | :--- | :--- | :--- | :--- |
| `GetRecipe` | `GET /v1/recipes/{id}` | `public` または `edit` 権限 | レシピと作成者情報を取得。存在しない／閲覧不可はどちらも `404` | `400` / `401` / `404` |
| `ListRecipes` | `GET /v1/recipes?page_size=&page_token=` | 認証済みユーザー | 閲覧可能なレシピを新しい順に返す。`page_size` は 1〜100（未指定/0 は 20）、不透明カーソル（base64url） | `400` / `401` |

### システム

| 操作 | HTTP エンドポイント案 | 概要 |
| :--- | :--- | :--- |
| `Health` | `GET /healthz` | 認証不要。`bsqlite` への疎通チェック連動で `200 OK` / `503 Service Unavailable` を返す |

---

## アーキテクチャ設計

### Feature-first + CQRS ディレクトリ構成

```text
.
├── src/
│   ├── main.blood                  # エントリーポイント（layer の組み立て・HTTP サーバー起動）
│   ├── api_tests.blood             # ソケットレス HTTP ラウンドトリップテスト
│   ├── app/
│   │   ├── services.blood          # Clock / IdGen / Logger サービス
│   │   ├── recipe/
│   │   │   ├── entity.blood        # Recipe エンティティ・Visibility 値オブジェクト（カプセル化）
│   │   │   ├── command.blood       # 書き込みユースケース（needs { RecipeStorage, Authz, ... }）
│   │   │   ├── query.blood         # 薄い読み取り層（bsqlite クエリ + @derive(sql.Row)）
│   │   │   └── api.blood           # @derive(http.Api) 契約 & HTTP エラー変換
│   │   └── user/
│   │       ├── entity.blood        # User エンティティ
│   │       ├── command.blood       # CreateUser
│   │       └── api.blood           # @derive(http.Api) 契約 & HTTP エラー変換
│   ├── authz/
│   │   ├── model.blood             # Tuple, ObjectType, Relation, Permission
│   │   ├── checker.blood           # ReBAC 判定（CanEdit / CanShare / CanManage / EditableRecipeIDs）
│   │   └── verify_tests.blood      # モデル検査による ReBAC 不変条件の検証
│   ├── identity/
│   │   └── gateway.blood           # X-Endpoint-API-UserInfo (base64url JSON) → sub 抽出
│   ├── cursor/
│   │   ├── cursor.blood            # 不透明ページングトークン（encode / decode）
│   │   └── cursor_tests.blood      # プロパティテスト
│   ├── db/
│   │   ├── sqlite.blood            # スキーマ定義（SCHEMA_SQL が唯一の正）・マイグレーション・ヘルスチェック・共通ヘルパー
│   │   ├── recipe_storage.blood    # RecipeStorage の bsqlite layer 実装
│   │   ├── user_storage.blood      # UserStorage の bsqlite layer 実装
│   │   ├── tuple_storage.blood     # TupleStorage の bsqlite layer 実装
│   │   └── db_tests.blood          # インメモリ SQLite 結合テスト
│   └── health/
│       └── api.blood               # /healthz エンドポイント
└── README.md
```

### 依存の向きと境界ルール

- **Command 層**: `needs` で `Storage` / `Authz` サービスを宣言するのみ。`db` の具体実装（`bsqlite`）や HTTP の詳細には依存しない。
- **Query 層**: 守るべき書き込み不変条件がないため薄い読み取り層とし、`bsqlite` クエリから直接 `@derive(sql.Row)` 構造体へマッピングして読み取りモデルを返す。
- **Entity**: フィールドを非公開にし、生成はコンストラクタ・変更は業務メソッド（`edit`, `change_visibility` 等）のみに限定する。`Visibility` は値型（enum）として不変に保つ。
- **Authz**: `relation_tuples` に基づく関係判定のみを責務とし、フィーチャ（`app/`）に依存しない。
- **権限定義の単一化**: `Permission.required_relations` は `Relation.grants` から導出し、実行時の判定とモデル検査が同じ定義を使う。

---

## 認証・認可（ReBAC）

### 認証（前段ゲートウェイ信頼モデル）

- アプリ内部では JWT 検証を行わず、前段ゲートウェイが検証済みペイロードを載せた `X-Endpoint-API-UserInfo`（base64url エンコード済み JSON）から `sub` を抽出する。
- `user.id` には IdP の `sub`（不透明文字列）をそのまま採用する。
- ローカル開発時はゲートウェイなしでヘッダを直接渡して impersonate できる（例: `{"sub":"alice"}` を base64url（パディングなし）でエンコードした値）。
- 本番運用時は **ゲートウェイ経由でのみ到達可能** にし、クライアント由来の `X-Endpoint-API-UserInfo` を必ずストリップすること。また TLS 終端も前段リバースプロキシで行う。

### 認可（ReBAC）

- **Visibility**: `public`（誰でも閲覧可） / `private`（`owner` と `editor` のみ閲覧可）
- **Relation**: `owner ⊃ editor`
- **Permission**:
  - `edit`: `owner`, `editor`
  - `share`: `owner`
  - `manage`: `owner`
- **閲覧判定の 2 段構成**:
  1. ユーザーが `edit` 権限を持つレシピ ID 群を `authz` が `relation_tuples` から判定する。
  2. 公開範囲との合成（`visibility = 'public' OR id IN (SELECT value FROM json_each(?))`）は Query 側の SQL で行う。ID 群は JSON 配列 1 パラメータで渡し、SQLite のバインド変数上限に依存しない。`recipes` クエリ自体は `relation_tuples` テーブルを直接参照しない。
- **存在の秘匿**: 閲覧できない `private` レシピは、取得だけでなく更新・共有などのコマンドでも `404` を返す（`403` は閲覧はできるが権限が足りない場合のみ）。

---

## エラー設計（`fails` による網羅的チェック）

各層でドメインエラーを `fails { ... }` として明示し、HTTP 層でのステータスコード変換漏れをコンパイル時に検出する。

| 層 | 責務 |
| :--- | :--- |
| `db` (`bsqlite`) | SQLite の制約違反・未発見エラーをドメインエラー（`RecipeNotFound`, `AlreadyExists` 等）へ翻訳 |
| `command` / `query` / `authz` | `fails { ... }` で返しうるドメインエラーを型で宣言 |
| `api` (`@derive(http.Api)`) | ドメインエラーを安全な HTTP ステータス・メッセージへ変換。想定外の内部エラーは詳細を `Logger` サービスでログのみに出力し、クライアントには汎用 `500` を返す |

コマンドごとにエラー型を分けている（`Recipe.ShareError` / `Recipe.UnshareError` / `Recipe.TransferError`）ため、各ハンドラは実際に起こりうるエラーだけを変換する。

---

## SQLite スキーマ（`bsqlite`）

PostgreSQL 版（`schema.pg.hcl`）を SQLite 向けに簡潔化した構成とする。実体は `src/db/sqlite.blood` の `SCHEMA_SQL` が唯一の正であり、下記はその抜粋。

```sql
CREATE TABLE IF NOT EXISTS users (
    id         TEXT PRIMARY KEY,              -- IdP の sub（不透明文字列）
    name       TEXT NOT NULL,
    email      TEXT NOT NULL UNIQUE,
    created_at TEXT NOT NULL,                 -- RFC3339 (UTC)
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS recipes (
    id          TEXT PRIMARY KEY,             -- UUID
    user_id     TEXT NOT NULL REFERENCES users(id),
    title       TEXT NOT NULL,
    description TEXT NOT NULL,
    visibility  TEXT NOT NULL CHECK (visibility IN ('public', 'private')),
    created_at  TEXT NOT NULL,
    updated_at  TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS relation_tuples (
    id          TEXT PRIMARY KEY,             -- UUID
    object_type TEXT NOT NULL,
    object_id   TEXT NOT NULL,
    relation    TEXT NOT NULL CHECK (relation IN ('owner', 'editor')),
    user_id     TEXT NOT NULL,
    created_at  TEXT NOT NULL,
    UNIQUE (object_type, object_id, relation, user_id)
);

CREATE INDEX IF NOT EXISTS idx_recipes_created_id
    ON recipes (created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS idx_tuples_subject
    ON relation_tuples (object_type, user_id, relation);
```

---

## テスト・検証戦略

1. **インメモリ単体・ユースケーステスト（`provide`）**
   - `provide` で `Storage` / `Clock` 等をメモリ実装に差し替え、I/O なしで高速にビジネスルールを検証。
2. **モデル検査（`verify`）**
   - ReBAC の状態遷移（作成・公開範囲変更・共有・共有解除・所有権移譲）を探索し、以下を機械的に検証する：
     - `private` レシピは `owner` / `editor` 以外が閲覧できる状態に到達しない
     - レシピには常にちょうど 1 人の `owner` が存在する（`UnshareRecipe` で `owner` は消せない）
     - `edit` = `owner` / `editor`、`share` / `manage` = `owner` のみ（実装の権限テーブルを生の関係から検証）
     - `TransferOwnership` 後、旧 `owner` は `editor` になり新 `owner` が `manage` / `share` を持つ
3. **プロパティベーステスト**
   - `cursor` の encode/decode ラウンドトリップ、不正トークン拒否
   - `ListRecipes` のページネーションで、任意の件数・`page_size` に対して漏れ・重複なく降順取得できること
4. **ソケットレス HTTP ラウンドトリップテスト（`@derive(http.Api)` + インメモリ `bsqlite`）**
   - 自動生成された型付きクライアントと実 SQLite（`:memory:`）を使い、ポートを開かずに全エンドポイントのステータスコード・認可・永続化を一気通貫で検証。

---

## 開発フェーズ

- **Phase 1: ドメイン・ReBAC・検証基盤**
  - `entity` / `authz` / `cursor` / `command` の実装
  - `provide` を使ったインメモリテスト、`verify` による ReBAC モデル検査、カーソルのプロパティテスト
- **Phase 2: `bsqlite` 永続化・Query 層**
  - スキーマ適用、`db/*_storage.blood`、`query.blood`（`@derive(sql.Row)`）の実装
  - インメモリ SQLite でのリポジトリ・ページング結合テスト
- **Phase 3: `@derive(http.Api)`・認証・ヘルスチェック**
  - 全 HTTP エンドポイント、`X-Endpoint-API-UserInfo` 認証、エラー変換、`/healthz` の実装
  - `@derive(http.Api)` の型付きクライアントによるソケットレス API テスト
