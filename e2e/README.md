# WebAuthn E2E テスト

Playwright と Chromium の Virtual Authenticator を使い、ブラウザーの WebAuthn API から Phoenix / Wax までの登録・認証フローを実行します。API応答や `navigator.credentials`、サーバー側の認証処理はモックしません。

## テストケース

各ケースは新しいブラウザーコンテキストと Virtual Authenticator を使います。ユーザー名もテストごとに生成するため、個別実行や並列実行ができます。

| ID | 前提条件 | 操作 | 期待結果 | 録画 |
| --- | --- | --- | --- | --- |
| 01 新規登録 | 未登録ユーザー | ユーザー名を入力して登録し、認証器のCredentialを確認 | `/me` に遷移し、ユーザー名が表示され、認証器に `localhost` のCredentialが作られる | 通し録画時のみ |
| 02 パスキーログイン | 登録処理を行い、Cookieだけを消去 | 同じユーザー名でログイン | 実際のassertionがWaxで検証され、`/me` に遷移 | 通し録画時のみ |
| 03 ログアウト後の再ログイン | 登録済みでログイン中 | ログアウト後、同じ認証器で再ログイン | ログアウト状態を経て再認証できる | 通し録画時のみ |
| 04 未登録Credential | アプリにはユーザーとCredentialが登録済み | Virtual AuthenticatorからCredentialを消してログイン | WebAuthn APIが認証を拒否し、キャンセル・時間切れのエラーが表示される | 通し録画時のみ |
| 05 ユーザーキャンセル | 登録済みでログアウト済み | 実ユーザーがブラウザーの認証UIでキャンセル | **未実現・skip**。CDP Virtual Authenticatorに明示的な取消操作がない | なし |
| 06 不正署名 | 2つのユーザーとCredentialを登録 | Virtual Authenticator内でCredential IDと別の秘密鍵を組み合わせて認証 | WebAuthn APIは実行されるが、Waxの署名検証に失敗し、認証エラーが表示される | 通し録画時のみ |
| 07 デモ用正常系 | 未登録ユーザー | `miyamu` を登録し、ログアウト、再ログインをゆっくり操作 | 登録から再認証まで成功する | `artifacts/videos/07-demo-walkthrough.webm` |

05は未実現です。Chromium CDPのVirtual Authenticatorはuser presenceを保留できますが、明示的な取消操作はなく、保留中に認証器を取り外してもWebAuthn Promiseは拒否されません。したがって、ヘッドレス・CIで実ユーザーのキャンセルを再現できません。04では未登録Credentialによる実際の `NotAllowedError` と、アプリのキャンセル・時間切れ表示を確認します。

06はCDPの認証器状態だけを不正化します。ブラウザーのWebAuthn API、HTTPリクエスト、Phoenixの認証処理、Waxの暗号検証は実物を使います。テスト用秘密鍵はブラウザーテスト内で生成された値をメモリー上で使い、ファイルやログには出しません。

## セットアップ

リポジトリのルートで実行します。初回セットアップは `make setup` で完了します。E2E専用の `webauthn_passkey_demo_e2e` データベースを使い、開発・通常テスト用DBは変更しません。

```sh
make setup
```

PostgreSQLの接続先は `E2E_DB_HOST`、`E2E_DB_USERNAME`、`E2E_DB_PASSWORD`、`E2E_DB_NAME` で変更できます。既定値は `localhost`、`postgres`、`postgres`、`webauthn_passkey_demo_e2e` です。

## 実行

```sh
# CI相当のヘッドレス実行（通常は録画なし）
make e2e

# 人が見るデモ用正常系の録画（1分以内）
make e2e-demo

# 全ケースを録画しながら通しで実行
make e2e-record

# ブラウザーを表示して実行
make e2e-headed

# HTMLレポートを開く
make e2e-report
```

`make e2e` は1 workerで全ケースを実行し、失敗時に1回再試行します。通常のE2E実行と個別シナリオ実行では動画を作りません。`make e2e-demo` はユーザー名 `miyamu` を使い、一時DBを作成・削除して正常系だけを録画します。`make e2e-record` は通し実行の各テストを `artifacts/videos/full-run/` に保存します。

`make setup` は初回セットアップです。`make e2e` もChromiumの実行ファイルとLinux共有ライブラリを確認し、不足があればPlaywright経由で依存パッケージを入れます。LinuxやWSL2ではその際に管理者権限を求められる場合があります。

E2Eには `http://localhost:4000` が必要ですが、別途Phoenixを起動する必要はありません。Playwrightの `webServer` 設定が `MIX_ENV=e2e` でPhoenixを起動し、URL応答を確認してからテストを始めます。Makefileは開始前にポート4000が空いていることも検査します。ほかのプロセスが使っている場合は、そのプロセスを停止してから実行してください。E2E用DBはテストを通して使い回し、各テストはランダムなユーザー名を使います。DBを初期化する場合は、ルートで次を実行します。

```sh
MIX_ENV=e2e mise exec -- mix ecto.drop
MIX_ENV=e2e mise exec -- mix ecto.create
MIX_ENV=e2e mise exec -- mix ecto.migrate
```

## 出力

- デモ録画: `e2e/artifacts/videos/07-demo-walkthrough.webm`
- 通し実行の録画: `e2e/artifacts/videos/full-run/*.webm`
- Playwrightの一時結果と失敗時trace: `e2e/test-results/`
- CIのHTMLレポート: `e2e/playwright-report/`

デモ録画にはカーソル位置を示すリング、クリック時の波紋、各操作を説明する字幕を表示します。クリック前に約1.5秒カーソルを止めます。通し録画は再試行で失敗した回も `-retry-1` の suffix 付きで残します。デモは固定ユーザー名 `miyamu` を使うため、一時的なE2E専用データベースを作って実行後に削除します。

## 実行結果

2026-12-13の実行結果: CI相当のヘッドレス実行は **6 passed / 1 skipped / 0 failed** でした。skipは05のユーザーキャンセルで、理由は上記のとおりCDP Virtual Authenticatorに取消操作がないためです。デモ用正常系は別途実行し、`artifacts/videos/07-demo-walkthrough.webm` を生成しました。録画時間は約23秒です。
