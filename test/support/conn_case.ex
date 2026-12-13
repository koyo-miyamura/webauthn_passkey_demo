defmodule WebauthnPasskeyDemoWeb.ConnCase do
  @moduledoc """
  HTTP connection を使うテストの共通設定です。

  Phoenix.ConnTest の接続ヘルパーを使い、DB に触れるテストでは SQL Sandbox により
  テストごとの変更をロールバックします。PostgreSQL では非同期テストも利用できます。
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint WebauthnPasskeyDemoWeb.Endpoint

      use WebauthnPasskeyDemoWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import WebauthnPasskeyDemoWeb.ConnCase
    end
  end

  setup tags do
    WebauthnPasskeyDemo.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
