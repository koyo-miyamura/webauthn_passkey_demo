defmodule WebauthnPasskeyDemo.PersistenceLifecycleTest do
  use WebauthnPasskeyDemo.DataCase

  alias Ecto.Adapters.SQL.Sandbox
  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.ChallengeStore
  alias WebauthnPasskeyDemo.Repo

  setup do
    username = "restart_#{System.unique_integer([:positive])}"

    {:ok, user} =
      Sandbox.unboxed_run(Repo, fn ->
        Accounts.register_user_with_credential(
          %{username: username, webauthn_id: :crypto.strong_rand_bytes(32)},
          %{
            external_id: :crypto.strong_rand_bytes(32),
            public_key: <<1>>,
            sign_count: 0,
            nickname: "Persisted"
          }
        )
      end)

    on_exit(fn ->
      Sandbox.unboxed_run(Repo, fn -> Repo.delete!(user) end)
    end)

    %{user: user, username: username}
  end

  test "新しいChallengeStoreでは進行中Challengeが消え、DBのCredentialは残る", %{
    user: user,
    username: username
  } do
    first_store = start_store(:before_restart)
    browser_nonce = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

    assert {:ok, ceremony_id} =
             ChallengeStore.issue(
               browser_nonce,
               :registration,
               %{username: username},
               first_store
             )

    restarted_store = start_store(:after_restart)

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(browser_nonce, :registration, ceremony_id, restarted_store)

    persisted_user =
      Sandbox.unboxed_run(Repo, fn -> Accounts.get_user(user.id) end)

    assert persisted_user.username == username

    assert [credential] =
             Sandbox.unboxed_run(Repo, fn -> Accounts.list_credentials(user.id) end)

    assert credential.nickname == "Persisted"
  end

  defp start_store(id) do
    start_supervised!(
      {ChallengeStore, name: nil, sweep_interval_ms: 60_000},
      id: id
    )
  end
end
