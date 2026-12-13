defmodule WebauthnPasskeyDemo.ChallengeStoreTest do
  use ExUnit.Case, async: false

  alias WebauthnPasskeyDemo.ChallengeStore

  @browser_nonce Base.url_encode64(:binary.copy(<<1>>, 32), padding: false)
  @other_nonce Base.url_encode64(:binary.copy(<<2>>, 32), padding: false)

  defp start_store(opts \\ []) do
    start_supervised!(
      {ChallengeStore, Keyword.merge([name: nil, sweep_interval_ms: 60_000], opts)}
    )
  end

  test "発行したChallengeは照合後に一度だけ消費される" do
    store = start_store()
    payload = %{challenge: :test_challenge}

    assert {:ok, ceremony_id} =
             ChallengeStore.issue(@browser_nonce, :registration, payload, store)

    assert {:ok, ^payload} =
             ChallengeStore.take(@browser_nonce, :registration, ceremony_id, store)

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(@browser_nonce, :registration, ceremony_id, store)
  end

  test "nonce・purpose・ID が異なる要求は有効なentryを消費しない" do
    store = start_store()
    payload = %{challenge: :still_available}

    assert {:ok, ceremony_id} =
             ChallengeStore.issue(@browser_nonce, :authentication, payload, store)

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(@other_nonce, :authentication, ceremony_id, store)

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(@browser_nonce, :registration, ceremony_id, store)

    other_id = Base.url_encode64(:binary.copy(<<3>>, 32), padding: false)

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(@browser_nonce, :authentication, other_id, store)

    assert {:ok, ^payload} =
             ChallengeStore.take(@browser_nonce, :authentication, ceremony_id, store)
  end

  test "同じnonceと目的の再発行は旧IDを置換する" do
    store = start_store()

    assert {:ok, old_id} =
             ChallengeStore.issue(@browser_nonce, :registration, %{version: 1}, store)

    assert {:ok, new_id} =
             ChallengeStore.issue(@browser_nonce, :registration, %{version: 2}, store)

    refute old_id == new_id

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(@browser_nonce, :registration, old_id, store)

    assert {:ok, %{version: 2}} =
             ChallengeStore.take(@browser_nonce, :registration, new_id, store)
  end

  test "clear は同じブラウザの全purposeを消去する" do
    store = start_store()

    assert {:ok, registration_id} =
             ChallengeStore.issue(@browser_nonce, :registration, %{}, store)

    assert {:ok, add_id} = ChallengeStore.issue(@browser_nonce, :credential_add, %{}, store)

    assert {:ok, _other_browser_id} =
             ChallengeStore.issue(@other_nonce, :authentication, %{}, store)

    assert :ok = ChallengeStore.clear(@browser_nonce, store)

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(@browser_nonce, :registration, registration_id, store)

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(@browser_nonce, :credential_add, add_id, store)
  end

  test "期限切れentryを拒否する" do
    clock = start_supervised!({Agent, fn -> 1_000 end})
    clock_fun = fn -> Agent.get(clock, & &1) end
    store = start_store(ttl_ms: 120, clock_fun: clock_fun)
    assert {:ok, ceremony_id} = ChallengeStore.issue(@browser_nonce, :registration, %{}, store)
    Agent.update(clock, &(&1 + 120))

    assert {:error, :invalid_challenge} =
             ChallengeStore.take(@browser_nonce, :registration, ceremony_id, store)
  end

  test "上限時は新規entryを拒否し、既存purposeは置換できる" do
    store = start_store(max_entries: 1)
    assert {:ok, old_id} = ChallengeStore.issue(@browser_nonce, :registration, %{}, store)

    assert {:error, :temporarily_unavailable} =
             ChallengeStore.issue(@other_nonce, :authentication, %{}, store)

    assert {:ok, new_id} =
             ChallengeStore.issue(@browser_nonce, :registration, %{new: true}, store)

    refute old_id == new_id
  end

  test "並行takeは一つだけ成功する" do
    store = start_store()
    task_supervisor = start_supervised!({Task.Supervisor, name: __MODULE__.TaskSupervisor})

    assert {:ok, ceremony_id} =
             ChallengeStore.issue(@browser_nonce, :registration, %{ok: true}, store)

    results =
      Task.Supervisor.async_stream_nolink(
        task_supervisor,
        [1, 2],
        fn _ -> ChallengeStore.take(@browser_nonce, :registration, ceremony_id, store) end,
        max_concurrency: 2
      )
      |> Enum.map(fn {:ok, result} -> result end)

    assert Enum.count(results, &match?({:ok, %{ok: true}}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :invalid_challenge})) == 1
  end

  test "不正なnonce・purpose・payloadを拒否する" do
    store = start_store()

    assert {:error, :invalid_challenge} = ChallengeStore.issue("bad", :registration, %{}, store)

    assert {:error, :invalid_challenge} =
             ChallengeStore.issue(@browser_nonce, :unknown, %{}, store)

    assert {:error, :invalid_challenge} =
             ChallengeStore.issue(@browser_nonce, :registration, [], store)

    assert :ok = ChallengeStore.clear("bad", store)
  end
end
