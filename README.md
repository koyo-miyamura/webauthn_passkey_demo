# Phoenix WebAuthn Passkey Demo

> **設計・実装指示書:** README と Mermaid 図は設計の正本です。未実装の機能と確認済みの実装を区別し、現在の進捗・検証結果は「進捗と検証」に記録します。

## 概要と目的

Rails 版のパスキーデモを Phoenix の Context、Ecto、Plug、OTP を使って再構成し、WebAuthn と一般的な Web アプリ認証の境界を学ぶためのローカル向けアプリケーションです。`wax_demo` は Wax の利用方法を確認する参照実装として扱い、フォークや逐語的な移植は行いません。

実装する機能は、ユーザー名とパスキーによる登録・ログイン、ログアウト、ログイン後のマイページ、パスキー一覧・追加・削除です。登録済みユーザー名を先に取得するオープン登録方式で、本人の実在性は確認しません。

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

依存追加と PostgreSQL Compose の起動、テスト DB の作成・migration は確認済みです。開発 DB、Phoenix 起動、assets build、ブラウザ操作は最終検証後に結果を記録します。

```sh
mise install
docker compose up -d --wait
mise exec -- mix setup
mise exec -- mix phx.server
```

ブラウザでは `http://localhost:4000` を使います。WebAuthn は localhost のセキュアコンテキスト例外を利用する設計です。DB 名は `webauthn_passkey_demo_dev` と `webauthn_passkey_demo_test`（テストパーティション番号がある場合は末尾に付加）を予定しています。実機で LAN アドレスを使う場合は localhost の例外が適用されず、有効な HTTPS と一致する RP 設定が必要です。

検証コマンドは `mise exec -- mix format --check-formatted`、`mise exec -- mix compile --warnings-as-errors`、`mise exec -- mix test`、`mise exec -- mix assets.build`、`mise exec -- mix phx.routes` です。最終実行結果は「進捗と検証」に記録します。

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
| `WebauthnPasskeyDemo.WebAuthn` | Waxのceremony検証、WebAuthn JSONとBase64URL・ETFの変換、アプリ固有の入力制約 |
| `WebauthnPasskeyDemo.ChallengeStore` | Challenge の一時保存、TTL、ブラウザ・目的への束縛、単回消費 |
| `WebauthnPasskeyDemoWeb.UserAuth` | Cookie Session、current user、認証・直近認証の認可 |
| `RequestParser` | JSON bodyの解析、サイズ制限、安定した400 / 413応答 |
| `CSRFProtection` / `JSONRequest` | CSRF tokenとJSON Accept / Content-Typeの検証 |
| `ApiResponse` | 認証APIの成功・失敗JSON形式 |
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
- `credentials.public_key` は受け入れた公開鍵 COSE Map を ETF にしたバイナリです。Wax 0.7.2 は許可アルゴリズムを確認しますが、`none` attestation では公開鍵の曲線上の点まで検証しません。このアプリは対応するES256 / RS256の鍵形式と公開鍵フィールドを検査し、署名・曲線点の検証は認証時にWaxへ委譲します。秘密鍵を保存せず、DBから読んだETFは `:safe` で復元します。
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

Wax 0.7.2 の `Wax.register/3` と `Wax.authenticate/5` は、Challenge の期限・type・値、Origin、RP ID hash、UP / UV、Credential 許可リスト、アルゴリズム、署名、attestation を検証します。Adapter は結果を再検証せず、WebAuthn JSON の Base64URL decode、登録時の `id` / `rawId` / attested Credential ID の一致、認証時の `id` / `rawId` の一致を担当します。現行Waxは `clientDataJSON.crossOrigin` を検証しないため、trueまたはboolean以外の値をAdapterで拒否します。`none` attestation ではWaxがCredential公開鍵の構造を検査しないため、対応する鍵形式と秘密鍵フィールド不在だけをアプリ側で確認します。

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

### Credential の追加・削除

```mermaid
sequenceDiagram
  participant B as ブラウザ
  participant H as CredentialController / UserAuth
  participant P as Passkeys
  participant C as ChallengeStore
  participant W as WebAuthn / Wax
  participant D as Accounts / PostgreSQL
  participant A as 認証器
  B->>H: POST /credentials (nickname)
  H->>H: 認証・直近5分以内の再認証時刻を確認
  H->>P: 追加開始
  P->>D: 既存Credential一覧を取得
  P->>W: 既存User Handle・excludeCredentials付きoptions生成
  P->>C: :credential_add Challengeをnonceに束縛して保存
  H-->>B: options JSON・Cookie
  B->>A: navigator.credentials.create()
  A-->>B: 登録応答
  B->>H: POST /credentials/callback
  H->>P: 追加完了
  P->>C: Challengeを単回消費
  P->>W: Wax.registerで検証
  P->>D: UserをロックしてCredentialを追加
  D-->>P: Credential
  P-->>H: 成功
  H-->>B: 201・/credentials
  B->>H: DELETE /credentials/:id (CSRF)
  H->>H: 認証・直近認証を確認
  H->>D: User・Credentialをロックして所有権と件数を確認
  alt 所有Credentialが2件以上
    D-->>H: 削除成功
    H-->>B: 200 JSONまたは303 HTML
  else 最後の1件または他人のCredential
    D-->>H: 409または404
    H-->>B: 安定したエラー応答
  end
```

追加時は新しい User を作らず、既存 User Handle と全 Credential ID を使います。開始・完了の両方で認証状態と直近5分以内の認証を確認し、成功しても認証時刻を延長しません。削除は内部 ID を使いますが、User 行を先にロックし、所有権と件数を確認してから削除するため、他人の Credential と最後の1件は削除できません。

## HTTP API と画面

HTML と JSON は同一 origin の Phoenix `:browser` pipeline から提供します。Session と CSRF 保護を有効に保ち、JSON API は `Accept: application/json` と `Content-Type: application/json` を要求します。POST / DELETE はCSRF tokenを検証し、失敗は `invalid_csrf` の400 JSONにします。認証関連ページと API には `Cache-Control: no-store` を付与します。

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

画面はホーム、登録、ログイン、マイページ、Credential 一覧の 5 つです。登録・認証フォームは `data-webauthn` 属性と `assets/js/webauthn.js` で接続し、テンプレート内の inline JavaScript は使いません。エラーは `textContent` で表示し、操作中は二重送信を防ぎます。ログイン・ログアウト後はフルページ遷移して CSRF token を更新します。Credential の削除はCSRF tokenを含むHTML formまたはJSON DELETE APIから実行します。

エラー JSON は `{"error":{"code":"authentication_failed","message":"認証できませんでした。もう一度お試しください。"}}` 形式を基本とします。400（payload / CSRF不正）、401（認証失敗・未認証）、403（直近認証が必要）、404（不存在または他人の Credential）、409（競合・最後の Credential）、413（body 超過）、422（Challenge / 登録失敗）、503（一時停止）に分類し、内部例外やstacktraceは返しません。

## 設計上の判断・セキュリティと制約

- Wax を実際に利用し、Challenge・Origin・RP ID・UP / UV・署名をサーバー側で検証します。テスト用の verifier を本番設定へ混ぜず、CSRF や署名検証を無効化しません。
- Challenge は 32 バイト乱数由来の ceremony ID、browser nonce、purpose、必要に応じて user ID に束縛します。TTL は 120 秒です。GenServer 内で照合と削除を一度に行い、正しい参照の完了要求は成功・失敗にかかわらず消費します。再発行は同じ browser nonce / purpose の古い entry を置換します。
- ChallengeStore は単一ノードのメモリ内状態です。上限を設け、再起動で進行中の Ceremony は失効します。User と Credential は PostgreSQL に残ります。分散・再起動後の Challenge 継続は対象外です。
- JSON parserは256,000 byteを上限にし、不正JSONを400 `invalid_payload`、上限超過を413 `payload_too_large`へ変換します。CSRF失敗は400 `invalid_csrf`を返します。
- Session Cookie は `http_only`、`same_site: Lax`、`max_age: 28_800` を設定し、dev/test では `secure: false`、prod では `secure: true` にします。UserAuth は全リクエストで8時間の絶対有効期限を確認します。ログイン時は Session を renew / clear してCSRF tokenとbrowser nonceを更新し、ログアウト・期限切れ時はnonceに束縛されたChallengeを消去します。署名 Cookie だけでは古い盗難Cookieをサーバー側で即時失効できず、商用化には DB-backed session token が必要です。
- Credential 追加・削除には直近 5 分以内の認証を要求します。削除・追加・認証完了は User 行を先にロックし、Credential 更新と一貫した順序で直列化します。最後の Credential は削除できません。
- JSON body は 256 KiB 程度を上限にし、フィールドサイズも制限します。ChallengeStore は件数上限を持たせます。ローカル版では完全な rate limit、監視、バックプレッシャーは提供しません。
- 開発 RP は `http://localhost:4000` / `localhost` に固定し、Host header やクライアント値から決定しません。RP ID を変えると既存パスキーを使えなくなります。
- ユーザー名の既知・未知はデモで推測可能です。Wax は独立したセキュリティ専門家レビューを受けていない旨を明記します。インターネット公開・商用利用には脅威分析、依存監査、CSP、rate limit、復旧方法、セキュリティレビュー等が別途必要です。
- EctoのSQL query logを無効にし、paramsに含まれるUser Handle、Credential ID、公開鍵をログへ出しません。Cookie、Challenge、clientDataJSON、署名、raw request bodyもログに出しません。秘密情報をコミットしません。

## 対応ブラウザと手動確認

WebAuthn JSON 変換 API（`PublicKeyCredential.parseCreationOptionsFromJSON`、`parseRequestOptionsFromJSON`、`toJSON`）に対応する最新ブラウザを対象とします。WebAuthn を利用するには secure context が必要です。`http://localhost:4000` は開発用です。

Chrome DevToolsの仮想 AuthenticatorまたはPlaywright + Chromium CDP（UV対応）を使い、同一originのlocalhostで登録、ログアウト、再ログイン、追加、削除、最後の1件の削除拒否、アプリ再起動後のログインを確認します。この環境にはChromium / Chromeがなく、仮想AuthenticatorによるT19は未検証です。HTTP smoke testではホーム・登録・ログイン画面が200を返すことを確認しました。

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
| T17–T18 | Session 更新・8 時間期限・ログアウト、ChallengeStore再起動、PostgreSQL再起動後のUser / Credential残存、Phoenix再起動後のHTTP応答 |
| T19 | 実ブラウザ / 仮想 Authenticator による追加・削除・再ログイン（ブラウザ不在のため未検証） |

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
| Phase 3 | 完了 | supervised ChallengeStoreのTTL・単回消費・上限・再発行・並行take検証、Wax adapterのoptions / Base64URL / COSE key / 登録・認証検証、新規登録の原子的保存を実装。実P-256署名でOrigin・RP ID・UV・改変署名・ID不一致を検証。登録Controllerと画面も実装 |
| Phase 4 | 完了 | UserAuthの8時間絶対期限・Session更新・browser nonce破棄・直近認証判定、Username-first認証開始・署名検証・現在の所有権 / 公開鍵 / User Handle / sign_count再確認を実装。SessionControllerとログイン・ログアウト画面、JSON / HTMLログアウトを実装 |
| Phase 5 | 完了 | 直近認証を要するCredential追加・削除、既存User HandleとexcludeCredentials、User行ロック、所有権・最後の1件の保護、一覧画面を実装。実attestationを使うContext / HTTPテストを追加 |
| Phase 6 | 一部完了（T19未検証） | CSRF、body解析・サイズ、HTTPフロー、Credential所有権・削除競合を自動テスト。ChallengeStore再起動後の失効とDB永続性、PostgreSQL再起動後のUser / Credential残存、Phoenix再起動後のHTTP応答を確認。実ブラウザ / 仮想AuthenticatorによるT19は未検証 |

### 引き継ぎと Phase 2 の確認

- 確認済み: `mise.toml` の Elixir `1.20.5-otp-29` / Erlang `29.2`、`mix.lock` の Phoenix `1.8.18`、Ecto SQL `3.15.0`、Postgrex `0.23.0`、Wax `0.7.2`。
- 実行済み: `mise current`、`mise exec -- elixir -v`、`mise exec -- mix --version`、`docker compose version`、`mise exec -- mix deps.get`、`docker compose config -q`、`docker compose up -d --wait`、開発 / テストDBの作成・migration、`mise exec -- mix format --check-formatted`、`mise exec -- mix compile --warnings-as-errors`、`mise exec -- mix test`（63件成功）、`mise exec -- mix assets.build`、`mise exec -- mix phx.server`、`mise exec -- mix phx.routes`。
- T18確認済み: 一時User / CredentialをDBへ保存し、PostgreSQL Composeを再起動。別のPhoenix BEAMプロセスから両方を読み出して削除し、再起動後も永続化されることを確認。再起動後にPhoenixを起動し、ホーム・登録・ログイン画面のHTTP 200を確認。
- T19未検証: 実ブラウザ / 仮想 Authenticatorの確認。環境にChromium / Chromeがなく、手動登録・認証フローを実行できませんでした。
- Mermaidの描画レンダリング手段は環境にありません。README内のMermaidコードブロックを静的に確認し、レンダラーによる表示は未検証です。
