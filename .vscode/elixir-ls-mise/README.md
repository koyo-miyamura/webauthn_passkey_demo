# ElixirLS と mise

この設定は、VS Code の ElixirLS がこのプロジェクトの `mise.toml` に従って Elixir と Erlang を起動するためのものです。

## なぜ必要か

この環境では ElixirLS の起動プロセスがプロジェクト外のディレクトリから始まり、mise がプロジェクトの `mise.toml` を見つけられませんでした。ElixirLS のバージョン確認とサーバー起動の前にプロジェクトルートへ移動するラッパーを使います。

グローバルな mise 既定値には依存しません。使用する Elixir と Erlang のバージョンは、リポジトリ直下の `mise.toml` が決めます。

## ファイルの役割

- `../settings.json` は ElixirLS の `languageServerOverridePath` をこのディレクトリに向けます。
- `elixir_check.sh` はプロジェクトルートで `mise env` を読み込み、ElixirLS の起動前チェックを実行します。
- `language_server.sh` と `debug_adapter.sh` は共通の `run.sh` を通してから、インストール済み ElixirLS の対応スクリプトを起動します。
- `run.sh` はプロジェクトルートへ移動してから、`~/.vscode-server/extensions/jakebecker.elixir-ls-*/elixir-ls-release` にある ElixirLS を呼び出します。

## パスを変更するとき

VS Code の `languageServerOverridePath` は絶対パスを使います。リポジトリを別の場所に移動した場合は、`.vscode/settings.json` の値を新しい `.vscode/elixir-ls-mise` の絶対パスに更新してください。

このラッパーは WSL の VS Code Server にある `jakebecker.elixir-ls-*` 拡張を探します。拡張の配置先や拡張 ID が異なる環境では、`run.sh` の検索パターンを合わせてください。

`mise.toml` を変更した後は、VS Code のコマンドパレットから **ElixirLS: Restart** を実行します。現在プロジェクトで選ばれている版は、リポジトリルートで次のコマンドを実行すると確認できます。

```sh
mise ls --current elixir erlang
```
