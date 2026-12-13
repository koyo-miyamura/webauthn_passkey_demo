defmodule WebauthnPasskeyDemo.AccountsConcurrencyTest do
  use WebauthnPasskeyDemo.DataCase

  alias Ecto.Adapters.SQL.Sandbox
  alias WebauthnPasskeyDemo.Accounts
  alias WebauthnPasskeyDemo.Repo

  setup do
    suffix = System.unique_integer([:positive])

    {:ok, user} =
      Sandbox.unboxed_run(Repo, fn ->
        Accounts.register_user_with_credential(
          %{username: "race_#{suffix}", webauthn_id: :crypto.strong_rand_bytes(32)},
          %{
            external_id: :crypto.strong_rand_bytes(32),
            public_key: <<1>>,
            sign_count: 0,
            nickname: "First"
          }
        )
      end)

    {:ok, second_credential} =
      Sandbox.unboxed_run(Repo, fn ->
        Accounts.add_credential(user.id, %{
          external_id: :crypto.strong_rand_bytes(32),
          public_key: <<2>>,
          sign_count: 0,
          nickname: "Second"
        })
      end)

    on_exit(fn ->
      Sandbox.unboxed_run(Repo, fn -> Repo.delete!(user) end)
    end)

    %{
      user: user,
      credential_ids: [Enum.at(Accounts.list_credentials(user.id), 0).id, second_credential.id]
    }
  end

  test "並行した2件の削除でも最低1件が残る", %{user: user, credential_ids: credential_ids} do
    task_supervisor =
      start_supervised!(
        {Task.Supervisor, name: WebauthnPasskeyDemo.AccountsConcurrencyTaskSupervisor}
      )

    parent = self()

    tasks =
      Enum.map(credential_ids, fn credential_id ->
        Task.Supervisor.async_nolink(task_supervisor, fn ->
          send(parent, {:ready_to_delete, self()})

          receive do
            :delete ->
              Sandbox.unboxed_run(Repo, fn ->
                Accounts.delete_credential(user.id, credential_id)
              end)
          end
        end)
      end)

    for _task <- tasks do
      assert_receive {:ready_to_delete, _pid}, 5_000
    end

    Enum.each(tasks, fn task -> send(task.pid, :delete) end)
    results = Enum.map(tasks, &Task.await(&1, 10_000))

    assert Enum.count(results, &(&1 == :ok)) == 1
    assert Enum.count(results, &(&1 == {:error, :last_credential})) == 1

    remaining_credentials =
      Sandbox.unboxed_run(Repo, fn -> Accounts.list_credentials(user.id) end)

    assert length(remaining_credentials) == 1
  end
end
