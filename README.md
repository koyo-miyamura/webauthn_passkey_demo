# Phoenix WebAuthn Passkey Demo

ブラウザーでパスキーの登録とログインを試せる、Phoenix 製の学習用デモです。ユーザー名を登録すると、ブラウザーと認証器がパスキーを作成します。ログイン時は認証器が作った署名をサーバーが検証します。

秘密鍵は認証器の外へ送られません。サーバーには公開鍵を保存します。

## このデモでできること

- ユーザー名とパスキーの登録
- 登録したパスキーでログイン、ログアウト
- ログイン後のアカウント情報の確認
- パスキーの追加と削除

## セットアップと起動

Docker Compose、[mise](https://mise.jdx.dev/)、Make を使います。初回は次のコマンドで実行環境、依存ライブラリ、データベース、E2E用ブラウザーを準備します。

```sh
make setup
```

アプリを起動するには次を実行します。

```sh
make dev
```

起動したら、ブラウザーで <http://localhost:4000> を開いてください。`make help` ではテスト、E2E、録画、レポートなどのコマンドを確認できます。

```sh
make test
make precommit
make e2e
make e2e-demo
make e2e-record
make e2e-headed
make e2e-report
```

`make setup` は初回準備用です。LinuxではPlaywrightブラウザーのシステム依存パッケージをインストールするため、環境によって管理者権限を求められます。
`make e2e`、`make e2e-record`、`make e2e-demo`、`make e2e-headed` は起動前に `localhost:4000` の空きを確認します。PhoenixはPlaywrightが自動起動します。録画は通常無効で、`make e2e-demo` がデモだけを、`make e2e-record` が全ケースを録画します。

### VS Code の ElixirLS

VS Code の ElixirLS がプロジェクトの `mise.toml` を使うため、`.vscode` にワークスペース用の起動設定があります。仕組みとパスの変更方法は [ElixirLS と mise の設定](.vscode/elixir-ls-mise/README.md) を参照してください。

## 試し方

1. ホーム画面から「登録を試す」を選び、ユーザー名を入力します。
2. ブラウザーの案内に従ってパスキーを作成します。登録後はそのままログインします。
3. アカウント画面からパスキーを追加・管理できます。追加と削除には直近 5 分以内のログインが必要です。最後の 1 件は削除できません。
4. ログアウトした後、登録時と同じユーザー名でログインを試します。

登録できるユーザー名は、英小文字・数字・アンダースコアの 1〜64 文字です。

## 構成

Phoenix と PostgreSQL を使い、WebAuthn の登録データと認証署名を Wax で検証します。ブラウザーは WebAuthn API を通して認証器とやり取りします。

設計方針や処理フローの詳しい説明は、[docs/design.md](docs/design.md) を参照してください。

```text
ブラウザー ⇄ 認証器（パスキー）
    │
    └──── Phoenix / Wax ⇄ PostgreSQL
```

## 利用上の注意

このアプリはローカルで仕組みを試すためのデモです。メール確認、本人確認、アカウント復旧、ログイン試行の制限などは備えていません。実在する個人情報や大切なアカウントには使わず、インターネットへ公開しないでください。

WebAuthn は安全な接続でのみ利用できます。ローカル開発ではブラウザーが安全な接続として扱う `localhost` を使ってください。このデモの RP 設定は `http://localhost:4000` に固定されています。
