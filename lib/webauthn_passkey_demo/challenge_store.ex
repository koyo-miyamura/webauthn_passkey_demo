defmodule WebauthnPasskeyDemo.ChallengeStore do
  @moduledoc """
  WebAuthn Ceremony の Challenge を短期間だけ保持し、目的とブラウザに束縛します。

  `take/4` の照合と削除は GenServer の1回の呼び出しで行い、同じ Challenge を
  複数の完了要求が消費できないようにします。状態は単一ノードのメモリ上にあります。
  """

  use GenServer

  @purposes [:registration, :authentication, :credential_add]
  @default_ttl_ms 120_000
  @default_sweep_interval_ms 30_000
  @default_max_entries 10_000

  @doc "ChallengeStore を開始します。テストでは `name: nil` を指定して個別に起動できます。"
  def start_link(opts \\ []) do
    {name, opts} = Keyword.pop(opts, :name, __MODULE__)
    start_opts = if is_nil(name), do: [], else: [name: name]
    GenServer.start_link(__MODULE__, opts, start_opts)
  end

  @doc "ブラウザ・目的ごとの古い entry を置換し、新しい一回限りの ceremony ID を返します。"
  def issue(browser_nonce, purpose, payload, server \\ __MODULE__) do
    if valid_nonce?(browser_nonce) and purpose in @purposes and is_map(payload) do
      GenServer.call(server, {:issue, browser_nonce, purpose, payload})
    else
      {:error, :invalid_challenge}
    end
  end

  @doc "一致する未期限切れ Challenge を原子的に取り出して削除します。"
  def take(browser_nonce, purpose, ceremony_id, server \\ __MODULE__) do
    if valid_nonce?(browser_nonce) and purpose in @purposes and valid_nonce?(ceremony_id) do
      GenServer.call(server, {:take, browser_nonce, purpose, ceremony_id})
    else
      {:error, :invalid_challenge}
    end
  end

  @doc "指定ブラウザ nonce に束縛された全ての Challenge を消去します。"
  def clear(browser_nonce, server \\ __MODULE__) do
    if valid_nonce?(browser_nonce) do
      GenServer.call(server, {:clear, browser_nonce})
    else
      :ok
    end
  end

  @impl true
  def init(opts) do
    ttl_ms = Keyword.get(opts, :ttl_ms, @default_ttl_ms)
    sweep_interval_ms = Keyword.get(opts, :sweep_interval_ms, @default_sweep_interval_ms)
    max_entries = Keyword.get(opts, :max_entries, @default_max_entries)
    clock_fun = Keyword.get(opts, :clock_fun, fn -> System.monotonic_time(:millisecond) end)

    if positive_integer?(ttl_ms) and positive_integer?(sweep_interval_ms) and
         positive_integer?(max_entries) and is_function(clock_fun, 0) do
      schedule_sweep(sweep_interval_ms)

      {:ok,
       %{
         entries: %{},
         ttl_ms: ttl_ms,
         sweep_interval_ms: sweep_interval_ms,
         max_entries: max_entries,
         clock_fun: clock_fun
       }}
    else
      {:stop, :invalid_options}
    end
  end

  @impl true
  def handle_call({:issue, browser_nonce, purpose, payload}, _from, state) do
    now = state.clock_fun.()
    state = prune_expired(state, now)
    key = {browser_nonce, purpose}

    if Map.has_key?(state.entries, key) or map_size(state.entries) < state.max_entries do
      ceremony_id = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

      entry = %{ceremony_id: ceremony_id, payload: payload, expires_at: now + state.ttl_ms}
      state = put_in(state.entries[key], entry)

      {:reply, {:ok, ceremony_id}, state}
    else
      {:reply, {:error, :temporarily_unavailable}, state}
    end
  end

  def handle_call({:take, browser_nonce, purpose, ceremony_id}, _from, state) do
    now = state.clock_fun.()
    state = prune_expired(state, now)
    key = {browser_nonce, purpose}

    case Map.get(state.entries, key) do
      %{ceremony_id: ^ceremony_id, payload: payload} ->
        {:reply, {:ok, payload}, update_in(state.entries, &Map.delete(&1, key))}

      _ ->
        {:reply, {:error, :invalid_challenge}, state}
    end
  end

  def handle_call({:clear, browser_nonce}, _from, state) do
    entries =
      Enum.reject(state.entries, fn {{nonce, _purpose}, _entry} -> nonce == browser_nonce end)
      |> Map.new()

    {:reply, :ok, %{state | entries: entries}}
  end

  @impl true
  def handle_info(:sweep, state) do
    state = prune_expired(state, state.clock_fun.())
    schedule_sweep(state.sweep_interval_ms)
    {:noreply, state}
  end

  defp prune_expired(state, now) do
    entries =
      Enum.reject(state.entries, fn {_key, entry} -> entry.expires_at <= now end)
      |> Map.new()

    %{state | entries: entries}
  end

  defp valid_nonce?(value) when is_binary(value) and byte_size(value) == 43 do
    case Base.url_decode64(value, padding: false) do
      {:ok, <<_bytes::binary-size(32)>>} -> true
      _ -> false
    end
  end

  defp valid_nonce?(_value), do: false

  defp positive_integer?(value), do: is_integer(value) and value > 0

  defp schedule_sweep(interval), do: Process.send_after(self(), :sweep, interval)
end
