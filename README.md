# Phoenix WebAuthn Passkey Demo

> **設計・実装指示書:** README と Mermaid 図は設計の正本です。未実装の機能と確認済みの実装を区別し、現在の進捗・検証結果は「進捗と検証」に記録します。

## 概要と目的

Rails 版のパスキーデモを Phoenix の Context、Ecto、Plug、OTP を使って再構成し、WebAuthn と一般的な Web アプリ認証の境界を学ぶためのローカル向けアプリケーションです。`wax_demo` は Wax の利用方法を確認する参照実装として扱い、フォークや逐語的な移植は行いません。

予定する機能は、ユーザー名とパスキーによる登録・ログイン、ログアウト、ログイン後のマイページ、パスキー一覧・追加・削除です。登録済みユーザー名を先に取得するオープン登録方式で、本人の実在性は確認しません。

商用向けの完全な認証基盤、外部 ID プロバイダー、Username-less 認証、アカウント復旧、メール検証、管理者機能、2 要素認証、複数 RP、SPA、Redis、マイクロサービス化は対象外です。運用上の境界は「セキュリティと制約」に記載します。

## 技術スタックと起動方法

### 固定済み構成

| 項目 | Phase 1 から引き継いだ値 / 設計値 |
| --- | --- |
| Elixir / Erlang | `mise.toml` の Elixir `1.20.5-otp-29` / Erlang `29.2` |
| Phoenix | `mix.lock` の Phoenix `1.8.18` |
| Ecto SQL / Postgrex | `mix.lock` の Ecto SQL `3.15.0` / Postgrex `0.23.0` |
| WebAuthn | Wax (`wax_`) `0.7.2` |
| DB | PostgreSQL 17 を開発用 Compose で使用 |
| UI | Phoenix Controller、HEEx、生成済み Tailwind CSS / esbuild、素の JavaScript |
| Session | Plug の署名付き Cookie Session。Cookie には非機密の参照値だけを保持 |
| Challenge | 監督ツリー配下の GenServer。単一ノード、120 秒 TTL、単回消費 |
| テスト | ExUnit、ConnCase、DataCase、仮想 Authenticator または実ブラウザ |

Elixir / Erlang のバージョン管理はユーザーが用意した `mise.toml` を維持します。依存の解決バージョンは `mix.lock` に固定します。PostgreSQL は `compose.yaml` で loopback の `127.0.0.1:5432` に公開します。Compose の資格情報は開発専用で、本番では使いません。

### 起動・検証コマンド

依存追加と PostgreSQL Compose の起動、テスト DB の作成・migration は確認済みです。開発 DB の作成、Phoenix 起動、assets build、ブラウザ操作は未確認です。

```sh
mise install
docker compose up -d --wait
mise exec -- mix setup
mise exec -- mix phx.server
```

ブラウザでは `http://localhost:4000` を使います。WebAuthn は localhost のセキュアコンテキスト例外を利用する設計です。DB 名は `webauthn_passkey_demo_dev` と `webauthn_passkey_demo_test`（テストパーティション番号がある場合は末尾に付加）を予定しています。実機で LAN アドレスを使う場合は localhost の例外が適用されず、有効な HTTPS と一致する RP 設定が必要です。

予定する検証コマンドは `mise exec -- mix format --check-formatted`、`mise exec -- mix compile --warnings-as-errors`、`mise exec -- mix test`、`mise exec -- mix assets.build`、`mise exec -- mix phx.routes` です。実行した結果は「進捗と検証」に記録します。

## アーキテクチャ

### WebAuthn の信頼境界と状態

ブラウザは認証器と WebAuthn API を介して公開鍵暗号の処理を行います。秘密鍵は認証器から出ず、RP には送信しません。Phoenix は Wax で登録データと署名を検証し、ユーザー・公開鍵情報を PostgreSQL に永続化します。進行中の Challenge は GenServer の一時状態に置き、Cookie Session には Challenge 本体を保存しません。

```mermaid
flowchart LR
  subgraph Client[クライアント側]
    B[ブラウザ]
    A[認証器・パスキー管理基盤]
    B <-->|WebAuthn API| A
    A --- K[秘密鍵：RP には送らない]
  end
  B <-->|HTTP JSON・Cookie| RP[Phoenix / RP]
  RP --> W[Wax：署名・登録データの検証]
  RP --> DB[(PostgreSQL：ユーザー・公開鍵)]
  RP --> C[GenServer：一時 Challenge]
```

### モジュール依存と責務

Web 層は HTTP、HTML、Cookie、CSRF を扱い、`Passkeys` が登録・認証・追加のユースケースを調整します。`Accounts` は Ecto による永続化、所有権、トランザクションを担当します。`WebAuthn` は Wax のアダプター、`ChallengeStore` は短命な一時状態を担当します。Controller から Repo や Wax を直接呼び出しません。

```mermaid
flowchart TD
  B[ブラウザ / HEEx・JS] --> R[Router・Plugs]
  R --> U[UserAuth：Session・認可]
  R --> H[Controllers：HTTP 変換]
  H --> P[Passkeys：ユースケース]
  H --> U
  U --> AC[Accounts：永続化・所有権]
  U --> CS[ChallengeStore：TTL・単回消費]
  P --> AC
  P --> WA[WebAuthn：Wax adapter]
  P --> CS
  AC --> DB[(PostgreSQL / Ecto)]
  WA --> W[Wax]
```

主な責務は次のとおりです。

| モジュール | 責務 |
| --- | --- |
| `WebauthnPasskeyDemo.Accounts` | User / Credential の読み書き、DB 制約、所有権、トランザクション、カウンタ更新 |
| `WebauthnPasskeyDemo.Passkeys` | Ceremony の開始・完了と各 Context の連携。HTTP 非依存 |
| `WebauthnPasskeyDemo.WebAuthn` | Wax adapter、options 生成、Base64URL 変換、検証結果の変換 |
| `WebauthnPasskeyDemo.ChallengeStore` | Challenge の一時保存、TTL、ブラウザ・目的への束縛、単回消費 |
| `WebauthnPasskeyDemoWeb.UserAuth` | Cookie Session、current user、認証・直近認証の認可 |
| `RegistrationController` | 登録ページと登録開始・完了 API |
| `SessionController` | ログインページ、認証開始・完了 API、ログアウト |
| `CredentialController` | Credential 一覧、追加、削除 |
| `PageController` | ホームとログイン必須のマイページ |

依存方向は Web → Passkeys → Accounts / WebAuthn / ChallengeStore です。Accounts は Passkeys を参照しません。Wax は `WebAuthn` adapter の内側に閉じ込めます。永続状態（User、Credential、公開鍵、カウンタ）は PostgreSQL、一時状態（Challenge）は GenServer、ログイン参照値は署名付き Cookie に置きます。

## データモデル

```mermaid
erDiagram
  users ||--o{ credentials : "所有する"
  users {
    bigint id PK
    string username UK
    bytea webauthn_id UK
    timestamp inserted_at
    timestamp updated_at
  }
  credentials {
    bigint id PK
    bigint user_id FK
    bytea external_id UK
    bytea public_key
    bigint sign_count
    string nickname
    timestamp inserted_at
    timestamp updated_at
  }
```

- `users.id` と `credentials.id` は DB 内部 ID です。`users.webauthn_id` は User Handle で、32 バイトの暗号学的乱数として User ごとに一度生成し、不変・一意にします。
- `users.username` は前後空白除去・小文字化後の ASCII `[a-z0-9_]{1,64}` とし、一意・不変にします。
- `credentials.external_id` は WebAuthn Credential ID の生バイナリで、1〜1023 バイト、グローバル一意です。User Handle とは別の識別子です。
- `credentials.user_id` は User への必須外部キーです。User 削除時は Credential を連鎖削除します。
- `credentials.public_key` は Wax が検証した COSE Key Map を ETF にしたバイナリです。秘密鍵やクライアント入力を ETF として保存・復元しません。DB から読んだ ETF は `:safe` で復元し、型とアルゴリズムを検査します。
- `credentials.sign_count` は 0〜`2^32 - 1` の範囲です。0→0 は成功し 0 のまま、正の既存値に対する非増加は認証失敗として更新しません。
- `credentials.nickname` は 1〜64 文字で、省略時の既定値は `Passkey` です。
- username / User Handle / Credential ID / 公開鍵 / カウンタ / nickname の形式と範囲は Changeset と PostgreSQL の `UNIQUE` / `CHECK` 制約の両方で検査します。

ER 図の `users ||--o{ credentials` は DB 上の関係です。登録済み User は通常 1 件以上の Credential を持ち、最後の 1 件はアプリケーションのロック手順で削除を禁止します。この業務制約は単独の外部キーでは表現できません。

## WebAuthn 処理フロー

### Register — 新規登録

```mermaid
sequenceDiagram
  participant B as ブラウザ
  participant H as RegistrationController / UserAuth
  participant P as Passkeys
  participant C as ChallengeStore
  participant W as WebAuthn / Wax
  participant D as Accounts / PostgreSQL
  participant A as 認証器
  B->>H: POST /registration (username)
  H->>P: 登録開始
  P->>D: ユーザー名の形式・重複確認
  P->>P: User Handle を生成
  P->>W: 登録 Challenge・Options 生成
  P->>C: nonce・目的に束縛して保存
  P-->>H: Options・参照 ID
  H-->>B: Options JSON・Cookie
  B->>A: navigator.credentials.create()
  A-->>B: 登録データ・公開鍵を含む応答
  B->>H: POST /registration/callback
  H->>P: 登録完了
  P->>C: 照合・単回消費
  P->>W: Wax.register・ID 整合性確認
  alt 検証成功・DB 保存成功
    P->>D: User と Credential を同一 transaction で保存
    D-->>P: User
    P-->>H: 成功
    H->>H: 旧 Challenge 破棄・Session 更新
    H-->>B: 201・ログイン Cookie
  else 検証または保存失敗
    P-->>H: エラー
    H-->>B: 4xx 等・ログインしない
  end
```

登録開始では User を永続化しません。ユーザー名を正規化し、重複を確認してから User Handle と Wax Challenge を生成し、username・handle・Challenge をサーバー側の一時状態に保存します。完了時に Cookie 内の参照 ID、browser nonce、目的を照合して Challenge を消費し、Wax で検証します。rawId と検証済み Credential ID の一致を確認し、User と最初の Credential を一つの DB transaction で保存します。入力不正、期限切れ、再利用、検証・保存失敗ではログイン Session を発行しません。

### Auth — Username-first ログイン

```mermaid
sequenceDiagram
  participant B as ブラウザ
  participant H as SessionController / UserAuth
  participant P as Passkeys
  participant C as ChallengeStore
  participant W as WebAuthn / Wax
  participant D as Accounts / PostgreSQL
  participant A as 認証器
  B->>H: POST /session (username)
  H->>P: 認証開始
  P->>D: User・所有 Credential 取得
  P->>W: 認証 Challenge・許可 Credential 生成
  P->>C: nonce・目的・user_id に束縛して保存
  P-->>H: Options・参照 ID
  H-->>B: Options JSON・Cookie
  B->>A: navigator.credentials.get()
  A-->>B: Assertion・署名
  B->>H: POST /session/callback
  H->>P: 認証完了
  P->>C: 照合・単回消費
  P->>W: Wax.authenticate・署名検証
  alt 検証成功・DB 再確認成功
    P->>D: 所有権・公開鍵・User Handle・カウンタ再確認と更新
    D-->>P: User
    P-->>H: 成功
    H->>H: 旧 Challenge 破棄・Session 更新
    H-->>B: 200・ログイン Cookie
  else 認証失敗
    P-->>H: エラー
    H-->>B: 401 等・ログインしない
  end
```

開始時に User と所有 Credential を特定し、許可 Credential が 0 件なら拒否します。Challenge は browser nonce、`:authentication`、user ID、開始時の Credential 一覧に束縛します。完了時は Wax の署名検証後、rawId、開始時の許可リスト、現在の所有権・公開鍵・User Handle・カウンタを再確認してから Session を発行します。未知のユーザー名は開始時に拒否します。エラー、期限切れ、リプレイ、別ユーザー、削除済み Credential、カウンタ異常では Session を発行しません。

## HTTP API と画面

HTML と JSON は同一 origin の Phoenix `:browser` pipeline から提供します。Session と CSRF 保護を有効に保ち、`application/json` を要求する POST / DELETE API は CSRF token を検証します。認証関連ページと API には `Cache-Control: no-store` を付与する予定です。

| メソッド | パス | 用途 | 成功時 |
| --- | --- | --- | --- |
| GET | `/` | ホーム | 200 HTML |
| GET | `/registration/new` | 登録画面 | 200 HTML |
| POST | `/registration` | 登録開始 | 200 options |
| POST | `/registration/callback` | 登録完了 | 201 + Session |
| GET | `/session/new` | ログイン画面 | 200 HTML |
| POST | `/session` | 認証開始 | 200 options |
| POST | `/session/callback` | 認証完了 | 200 + Session |
| DELETE | `/session` | ログアウト | 200 JSON / 303 HTML |
| GET | `/me` | マイページ | 200 HTML |
| GET | `/credentials` | Credential 一覧 | 200 HTML |
| POST | `/credentials` | Credential 追加開始 | 200 options |
| POST | `/credentials/callback` | Credential 追加完了 | 201 result |
| DELETE | `/credentials/:id` | 自分の Credential 削除 | 200 JSON / 303 HTML |

画面はホーム、登録、ログイン、マイページ、Credential 一覧の 5 つを予定します。登録・認証フォームは `data-webauthn` 属性と `assets/js/webauthn.js` で接続し、テンプレート内の inline JavaScript は使いません。エラーは `textContent` で表示し、操作中は二重送信を防ぎます。ログイン・ログアウト後はフルページ遷移して CSRF token を更新します。

エラー JSON は `{"error":{"code":"authentication_failed","message":"認証できませんでした。もう一度お試しください。"}}` 形式を基本とします。401（認証失敗・未認証）、403（直近認証が必要）、404（不存在または他人の Credential）、409（競合・最後の Credential）、413（body 超過）、422（Challenge / 登録失敗）などに分類し、内部例外や stacktrace は返しません。

## 設計上の判断・セキュリティと制約

- Wax を実際に利用し、Challenge・Origin・RP ID・UP / UV・署名をサーバー側で検証します。テスト用の verifier を本番設定へ混ぜず、CSRF や署名検証を無効化しません。
- Challenge は 32 バイト乱数由来の ceremony ID、browser nonce、purpose、必要に応じて user ID に束縛します。TTL は 120 秒です。GenServer 内で照合と削除を一度に行い、正しい参照の完了要求は成功・失敗にかかわらず消費します。再発行は同じ browser nonce / purpose の古い entry を置換します。
- ChallengeStore は単一ノードのメモリ内状態です。上限を設け、再起動で進行中の Ceremony は失効します。User と Credential は PostgreSQL に残ります。分散・再起動後の Challenge 継続は対象外です。
- Session Cookie は `http_only`、`same_site: Lax`、`max_age: 28_800` を設定し、dev/test では `secure: false`、prod では `secure: true` にします。UserAuth は全リクエストで8時間の絶対有効期限を確認します。ログイン時は Session を renew / clear してCSRF tokenとbrowser nonceを更新し、ログアウト・期限切れ時はnonceに束縛されたChallengeを消去します。署名 Cookie だけでは古い盗難Cookieをサーバー側で即時失効できず、商用化には DB-backed session token が必要です。
- Credential 追加・削除には直近 5 分以内の認証を要求します。削除・追加・認証完了は User 行を先にロックし、Credential 更新と一貫した順序で直列化します。最後の Credential は削除できません。
- JSON body は 256 KiB 程度を上限にし、フィールドサイズも制限します。ChallengeStore は件数上限を持たせます。ローカル版では完全な rate limit、監視、バックプレッシャーは提供しません。
- 開発 RP は `http://localhost:4000` / `localhost` に固定し、Host header やクライアント値から決定しません。RP ID を変えると既存パスキーを使えなくなります。
- ユーザー名の既知・未知はデモで推測可能です。Wax は独立したセキュリティ専門家レビューを受けていない旨を明記します。インターネット公開・商用利用には脅威分析、依存監査、CSP、rate limit、復旧方法、セキュリティレビュー等が別途必要です。
- ログに Cookie、Challenge、raw Credential ID、clientDataJSON、署名、公開鍵、raw request body を出しません。秘密情報をコミットしません。

## 対応ブラウザと手動確認

WebAuthn JSON 変換 API（`PublicKeyCredential.parseCreationOptionsFromJSON`、`parseRequestOptionsFromJSON`、`toJSON`）に対応する最新ブラウザを対象とする予定です。WebAuthn を利用するには secure context が必要です。`http://localhost:4000` は開発用です。

実装後は Chrome DevTools の仮想 Authenticator または Playwright + Chromium CDP（UV 対応）を使い、同一 origin の localhost で登録、ログアウト、再ログイン、追加、削除、最後の 1 件の削除拒否、アプリ再起動後のログインを確認します。Phase 1.5 時点では実ブラウザ・仮想 Authenticator の確認は未実施です。

## テスト計画

自動テストで次の項目を確認します。実際の署名検証は有効な fixture または仮想 Authenticator による E2E を通し、状態遷移だけの test verifier を暗号検証の代わりにしません。

| ID | 対象 |
| --- | --- |
| T01–T02 | ユーザー名正規化・入力検証、重複 username / Credential ID、transaction rollback |
| T03–T05 | Challenge の発行・単回消費・TTL・束縛・再発行・並行 take |
| T06–T08 | 登録からログイン・ログアウト、登録中断、署名・Origin・RP ID・UV 検証 |
| T09–T10 | 不正形式・過剰サイズ・ID 不一致・別ユーザーの Credential / userHandle |
| T11 | sign_count の 0→0、0→1、1→2、5→5、5→3、5→0 |
| T12 | CSRF 不正・未認証管理 API |
| T13–T16 | Credential 追加・所有権・最後の削除・並行削除・発行後削除 |
| T17–T18 | Session 更新・8 時間期限・ログアウト、PostgreSQL 再接続 / アプリ再起動 |
| T19 | 実ブラウザ / 仮想 Authenticator による追加・削除・再ログイン |

DB の競合は SQL Sandbox の共有接続だけでは代用せず、必要な場合は別接続・別 transaction で検証します。ChallengeStore の TTL テストは不要な長時間 sleep に依存させません。

## 参照資料

実装指示書は [`docs/phoenix_webauthn_implementation_spec_v1.5.html`](docs/phoenix_webauthn_implementation_spec_v1.5.html) です。Rails のデモは機能要件、[`wax_demo`](https://github.com/tanguilp/wax_demo) は Phoenix + Wax の参照実装として扱います。Wax API、Phoenix、Elixir、mise、MDN Web Authentication API、W3C WebAuthn の一次資料を実装時に確認します。

## 進捗と検証

### 変更履歴

| Phase | 状態 | 内容 |
| --- | --- | --- |
| Phase 1 | 完了（人間） | Phoenix 1.8.18 プロジェクト、mise、依存 lock、Git 初回コミット |
| Phase 1.5 | 完了 | 実装前の設計 README と5つの Mermaid 図を作成・コミット |
| Phase 2 | 完了 | Wax 0.7.2、PostgreSQL 17 Compose、固定 RP 設定、JSON body 上限、User / Credential schema・制約migration、Accounts Context を追加 |
| Phase 3 | 進行中 | supervised ChallengeStore のTTL・単回消費・上限・再発行・並行take検証と、Wax adapter の options / Base64URL / COSE key / 登録・認証検証を実装。新規登録開始・Challenge消費・Wax検証・Userと最初のCredentialの原子的保存まで追加し、実P-256署名、Origin・RP ID・UV・改変署名・ID不一致をfixtureで検証。認証ユースケースは未着手 |
| Phase 4 | 進行中 | UserAuth の8時間絶対期限・Session更新・browser nonce破棄・直近認証判定と認証pipeline、Passkeys のUsername-first認証開始・Challenge消費・Wax署名検証・現在の所有権/公開鍵/User Handle/sign_count再確認を実装。実P-256 assertionで成功・誤署名・別User Handle・Credential削除後の拒否を検証。SessionController・画面は未着手 |
| Phase 5〜6 | 未着手 | WebAuthnログイン、UI、Credential管理、セキュリティテストを順次実装予定 |

### 引き継ぎと Phase 2 の確認

- 確認済み: `mise.toml` の Elixir `1.20.5-otp-29` / Erlang `29.2`、`mix.lock` の Phoenix `1.8.18`、Ecto SQL `3.15.0`、Postgrex `0.23.0`、Wax `0.7.2`。
- 実行済み: `mise current`、`mise exec -- elixir -v`、`mise exec -- mix --version`、`docker compose version`、`mise exec -- mix deps.get`、`docker compose config -q`、`docker compose up -d --wait`、`mise exec -- mix format --check-formatted`、`mise exec -- mix compile --warnings-as-errors`、`mise exec -- mix test`（51件成功）、テストDBのmigration適用。
- 未実行: 開発 DB の作成 / migration、Phoenix 起動、assets build、ブラウザ・仮想 Authenticator の確認。
- 未確認: Mermaid のホスト上での描画レンダリング。図は README 内のコードフェンスとして管理し、最終確認時に利用可能な構文検証手段を確認します。
