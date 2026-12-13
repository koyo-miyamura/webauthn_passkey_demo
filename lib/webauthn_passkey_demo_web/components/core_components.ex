defmodule WebauthnPasskeyDemoWeb.CoreComponents do
  @moduledoc """
  フォーム、テーブル、アイコン、通知など画面で共有する部品を提供します。

  見た目は各部品の Tailwind CSS クラスで明示し、アプリ固有の配色や余白は呼び出し側から
  上書きできます。フォーム・入力・アイコンは Phoenix.Component を利用します。
  """
  use Phoenix.Component
  use Gettext, backend: WebauthnPasskeyDemoWeb.Gettext

  alias Phoenix.LiveView.JS

  @doc """
  フラッシュメッセージを種類に応じた配色で表示します。
  """
  attr :id, :string, doc: "通知コンテナのDOM ID"
  attr :flash, :map, default: %{}, doc: "表示するメッセージ"
  attr :title, :string, default: nil
  attr :kind, :atom, values: [:info, :error], doc: "通知の種類"
  attr :rest, :global, doc: "通知コンテナへ渡すHTML属性"

  slot :inner_block, doc: "通知本文"

  def flash(assigns) do
    assigns = assign_new(assigns, :id, fn -> "flash-#{assigns.kind}" end)

    ~H"""
    <div
      :if={msg = render_slot(@inner_block) || Phoenix.Flash.get(@flash, @kind)}
      id={@id}
      role="alert"
      class="pointer-events-auto mx-auto flex w-full items-start gap-3 rounded-2xl border border-[#173b3d]/10 bg-white/95 p-4 text-[#233538] shadow-xl shadow-[#142d30]/10 backdrop-blur"
      {@rest}
    >
      <div class={[
        "grid size-8 shrink-0 place-items-center rounded-full",
        @kind == :info && "bg-[#e4f0ea] text-[#286050]",
        @kind == :error && "bg-[#fce9e4] text-[#a8422e]"
      ]}>
        <.icon :if={@kind == :info} name="hero-information-circle" class="size-5" />
        <.icon :if={@kind == :error} name="hero-exclamation-circle" class="size-5" />
      </div>
      <div class="min-w-0 flex-1 text-sm leading-6">
        <p :if={@title} class="font-semibold">{@title}</p>
        <p>{msg}</p>
      </div>
    </div>
    """
  end

  @doc """
  任意のHTML属性とリンク遷移に対応するボタンを描画します。
  """
  attr :rest, :global, include: ~w(href navigate patch method download name value disabled)
  attr :class, :any
  attr :variant, :string, values: ~w(primary)
  slot :inner_block, required: true

  def button(%{rest: rest} = assigns) do
    variants = %{
      "primary" =>
        "inline-flex items-center justify-center gap-2 rounded-xl bg-[#173b3d] px-5 py-3 text-sm font-semibold text-white transition hover:bg-[#245456] disabled:cursor-not-allowed disabled:opacity-60",
      nil =>
        "inline-flex items-center justify-center gap-2 rounded-xl border border-[#173b3d]/15 bg-white px-5 py-3 text-sm font-semibold text-[#304647] transition hover:bg-[#f5f8f5] disabled:cursor-not-allowed disabled:opacity-60"
    }

    assigns =
      assign_new(assigns, :class, fn ->
        Map.fetch!(variants, assigns[:variant])
      end)

    if rest[:href] || rest[:navigate] || rest[:patch] do
      ~H"""
      <.link class={@class} {@rest}>
        {render_slot(@inner_block)}
      </.link>
      """
    else
      ~H"""
      <button class={@class} {@rest}>
        {render_slot(@inner_block)}
      </button>
      """
    end
  end

  @doc """
  フォーム項目、ラベル、入力エラーをまとめて描画します。

  `field` を指定すると、フォーム項目から名前・ID・値・エラーを取得します。
  `class` を指定した場合は既定の入力クラスを引き継がないため、必要な見た目をすべて指定してください。
  """
  attr :id, :any, default: nil
  attr :name, :any
  attr :label, :string, default: nil
  attr :value, :any

  attr :type, :string,
    default: "text",
    values: ~w(checkbox color date datetime-local email file month number password
               search select tel text textarea time url week hidden)

  attr :field, Phoenix.HTML.FormField, doc: "フォームから取得した項目構造体。例: @form[:email]"

  attr :errors, :list, default: []
  attr :checked, :boolean, doc: "checkboxを選択状態にします"
  attr :prompt, :string, default: nil, doc: "selectの先頭に表示する案内"
  attr :options, :list, doc: "selectに表示する選択肢"
  attr :multiple, :boolean, default: false, doc: "複数選択を許可します"
  attr :class, :any, default: nil, doc: "入力要素へ指定するTailwindクラス"
  attr :error_class, :any, default: nil, doc: "エラー時に追加するクラス"
  attr :label_class, :string, default: "text-[#354b49]", doc: "ラベルに追加する文字色などのクラス"

  attr :rest, :global,
    include:
      ~w(accept autocapitalize autocomplete capture cols disabled form list max maxlength min minlength
                multiple pattern placeholder readonly required rows size spellcheck step)

  def input(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    errors = if Phoenix.Component.used_input?(field), do: field.errors, else: []

    assigns
    |> assign(field: nil, id: assigns.id || field.id)
    |> assign(:errors, Enum.map(errors, &translate_error(&1)))
    |> assign_new(:name, fn -> if assigns.multiple, do: field.name <> "[]", else: field.name end)
    |> assign_new(:value, fn -> field.value end)
    |> input()
  end

  def input(%{type: "hidden"} = assigns) do
    ~H"""
    <input type="hidden" id={@id} name={@name} value={@value} {@rest} />
    """
  end

  def input(%{type: "checkbox"} = assigns) do
    assigns =
      assign_new(assigns, :checked, fn ->
        Phoenix.HTML.Form.normalize_value("checkbox", assigns[:value])
      end)

    ~H"""
    <div class="mb-4">
      <label for={@id}>
        <input
          type="hidden"
          name={@name}
          value="false"
          disabled={@rest[:disabled]}
          form={@rest[:form]}
        />
        <span class="inline-flex items-center gap-2 text-sm font-medium text-[#354b49]">
          <input
            type="checkbox"
            id={@id}
            name={@name}
            value="true"
            checked={@checked}
            class={
              @class ||
                "size-4 rounded border-[#b9c9c0] accent-[#286050] focus:ring-2 focus:ring-[#4b8070]/30"
            }
            {@rest}
          />{@label}
        </span>
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "select"} = assigns) do
    ~H"""
    <div class="mb-4">
      <label for={@id} class="block">
        <span :if={@label} class={["mb-1.5 block text-sm font-medium", @label_class]}>{@label}</span>
        <select
          id={@id}
          name={@name}
          class={[
            @class ||
              "w-full rounded-xl border border-[#cdd8d2] bg-white px-3 py-2.5 text-sm text-[#1f3232] outline-none focus:border-[#4b8070] focus:ring-4 focus:ring-[#4b8070]/10",
            @errors != [] &&
              (@error_class || "border-rose-400 focus:border-rose-500 focus:ring-rose-500/10")
          ]}
          multiple={@multiple}
          {@rest}
        >
          <option :if={@prompt} value="">{@prompt}</option>
          {Phoenix.HTML.Form.options_for_select(@options, @value)}
        </select>
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  def input(%{type: "textarea"} = assigns) do
    ~H"""
    <div class="mb-4">
      <label for={@id} class="block">
        <span :if={@label} class={["mb-1.5 block text-sm font-medium", @label_class]}>{@label}</span>
        <textarea
          id={@id}
          name={@name}
          class={[
            @class ||
              "w-full rounded-xl border border-[#cdd8d2] bg-white px-3 py-2.5 text-sm text-[#1f3232] outline-none focus:border-[#4b8070] focus:ring-4 focus:ring-[#4b8070]/10",
            @errors != [] &&
              (@error_class || "border-rose-400 focus:border-rose-500 focus:ring-rose-500/10")
          ]}
          {@rest}
        >{Phoenix.HTML.Form.normalize_value("textarea", @value)}</textarea>
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  # 残りの通常入力型をここで共通処理します。
  def input(assigns) do
    ~H"""
    <div class="mb-4">
      <label for={@id} class="block">
        <span :if={@label} class={["mb-1.5 block text-sm font-medium", @label_class]}>{@label}</span>
        <input
          type={@type}
          name={@name}
          id={@id}
          value={Phoenix.HTML.Form.normalize_value(@type, @value)}
          class={[
            @class ||
              "w-full rounded-xl border border-[#cdd8d2] bg-white px-3 py-2.5 text-sm text-[#1f3232] outline-none focus:border-[#4b8070] focus:ring-4 focus:ring-[#4b8070]/10",
            @errors != [] &&
              (@error_class || "border-rose-400 focus:border-rose-500 focus:ring-rose-500/10")
          ]}
          {@rest}
        />
      </label>
      <.error :for={msg <- @errors}>{msg}</.error>
    </div>
    """
  end

  # 入力欄に紐づくエラー文を表示します。
  defp error(assigns) do
    ~H"""
    <p class="mt-1.5 flex items-center gap-2 text-sm text-rose-700">
      <.icon name="hero-exclamation-circle" class="size-5" />
      {render_slot(@inner_block)}
    </p>
    """
  end

  @doc "タイトル、補足文、操作欄を含む見出しを描画します。"
  slot :inner_block, required: true
  slot :subtitle
  slot :actions

  def header(assigns) do
    ~H"""
    <header class={[@actions != [] && "flex items-center justify-between gap-6", "pb-4"]}>
      <div>
        <h1 class="text-lg font-semibold leading-8">
          {render_slot(@inner_block)}
        </h1>
        <p :if={@subtitle != []} class="text-sm text-[#70807a]">
          {render_slot(@subtitle)}
        </p>
      </div>
      <div class="flex-none">{render_slot(@actions)}</div>
    </header>
    """
  end

  @doc "行・列スロットを受け取り、レスポンシブな共通テーブルを描画します。"
  attr :id, :string, required: true
  attr :rows, :list, required: true
  attr :row_id, :any, default: nil, doc: "行DOM IDを作る関数"
  attr :row_click, :any, default: nil, doc: "行クリック時のLiveViewイベントを作る関数"

  attr :row_item, :any,
    default: &Function.identity/1,
    doc: "列・操作スロットへ渡す前に行データを変換する関数"

  slot :col, required: true do
    attr :label, :string
  end

  slot :action, doc: "最後の列に表示する操作"

  def table(assigns) do
    assigns =
      with %{rows: %Phoenix.LiveView.LiveStream{}} <- assigns do
        assign(assigns, row_id: assigns.row_id || fn {id, _item} -> id end)
      end

    ~H"""
    <div class="overflow-x-auto rounded-xl border border-[#dce4de]">
      <table class="w-full border-collapse text-left text-sm">
        <thead class="bg-[#eef3ef] text-xs font-semibold uppercase tracking-wide text-[#526760]">
          <tr>
            <th :for={col <- @col}>{col[:label]}</th>
            <th :if={@action != []}>
              <span class="sr-only">{gettext("Actions")}</span>
            </th>
          </tr>
        </thead>
        <tbody
          id={@id}
          class="divide-y divide-[#e4eae5]"
          phx-update={is_struct(@rows, Phoenix.LiveView.LiveStream) && "stream"}
        >
          <tr :for={row <- @rows} id={@row_id && @row_id.(row)}>
            <td
              :for={col <- @col}
              phx-click={@row_click && @row_click.(row)}
              class={@row_click && "cursor-pointer"}
            >
              {render_slot(col, @row_item.(row))}
            </td>
            <td :if={@action != []} class="w-0 font-semibold">
              <div class="flex gap-4">
                <%= for action <- @action do %>
                  {render_slot(action, @row_item.(row))}
                <% end %>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  @doc "タイトルと値の組を並べる説明リストを描画します。"
  slot :item, required: true do
    attr :title, :string, required: true
  end

  def list(assigns) do
    ~H"""
    <ul class="divide-y divide-[#e4eae5]">
      <li :for={item <- @item} class="grid gap-1 py-3 sm:grid-cols-[12rem_1fr]">
        <div>
          <div class="font-semibold text-[#526760]">{item.title}</div>
          <div>{render_slot(item)}</div>
        </div>
      </li>
    </ul>
    """
  end

  @doc "Heroiconsから生成したアイコンを表示します。サイズや色はclassで指定できます。"
  attr :name, :string, required: true
  attr :class, :any, default: "size-4"

  def icon(%{name: "hero-" <> _} = assigns) do
    ~H"""
    <span class={[@name, @class]} />
    """
  end

  @doc "LiveView要素を表示するJavaScriptコマンドを返します。"

  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      time: 300,
      transition:
        {"transition-all ease-out duration-300",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
  end

  @doc "LiveView要素を隠すJavaScriptコマンドを返します。"
  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 200,
      transition:
        {"transition-all ease-in duration-200", "opacity-100 translate-y-0 sm:scale-100",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95"}
    )
  end

  @doc "Gettextのerrors領域を使って変更セットのエラーを翻訳します。"
  def translate_error({msg, opts}) do
    # エラー文は動的に作られるため、Gettext backendを明示して翻訳します。
    if count = opts[:count] do
      Gettext.dngettext(WebauthnPasskeyDemoWeb.Gettext, "errors", msg, msg, count, opts)
    else
      Gettext.dgettext(WebauthnPasskeyDemoWeb.Gettext, "errors", msg, opts)
    end
  end

  @doc "指定されたフィールドに対応するエラーを翻訳します。"
  def translate_errors(errors, field) when is_list(errors) do
    for {^field, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end
end
