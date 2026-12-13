defmodule WebauthnPasskeyDemo.DataCase do
  @moduledoc """
  データ層を使うテストの共通設定です。

  各テストで SQL Sandbox の所有者プロセスを開始し、終了時に変更をロールバックします。
  PostgreSQL では `use WebauthnPasskeyDemo.DataCase, async: true` による並列実行も可能です。
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      alias WebauthnPasskeyDemo.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import WebauthnPasskeyDemo.DataCase
    end
  end

  setup tags do
    WebauthnPasskeyDemo.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc """
  テストタグに応じた SQL Sandbox の所有者プロセスを設定します。
  """
  def setup_sandbox(tags) do
    pid =
      Ecto.Adapters.SQL.Sandbox.start_owner!(WebauthnPasskeyDemo.Repo, shared: not tags[:async])

    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end

  @doc """
  変更セットの検証エラーをフィールドごとのメッセージ一覧に変換します。

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
