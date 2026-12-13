defmodule WebauthnPasskeyDemoWeb.PageController do
  use WebauthnPasskeyDemoWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
