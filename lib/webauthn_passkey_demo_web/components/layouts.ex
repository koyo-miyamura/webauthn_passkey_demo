defmodule WebauthnPasskeyDemoWeb.Layouts do
  @moduledoc """
  HTML 共通レイアウトとフラッシュ表示を提供します。
  """

  use WebauthnPasskeyDemoWeb, :html

  embed_templates "layouts/*"

  @doc "ナビゲーション、ログアウトフォーム、ページ本文を含む共通レイアウトを描画します。"
  attr :flash, :map, required: true, doc: "表示するフラッシュメッセージ"
  attr :current_user, :any, default: nil, doc: "ログイン中のUser"
  slot :inner_block, required: true

  def app(assigns) do
    assigns = assign(assigns, :logout_form, to_form(%{}, as: :logout))

    ~H"""
    <div class="relative isolate min-h-screen overflow-hidden bg-[#f4f2ee] text-[#182024]">
      <div class="pointer-events-none absolute inset-0 -z-10 bg-[radial-gradient(ellipse_at_top_left,_rgba(202,221,214,0.48),_transparent_42%),radial-gradient(ellipse_at_bottom_right,_rgba(227,211,187,0.40),_transparent_38%)]">
      </div>
      <div class="pointer-events-none absolute inset-0 -z-10 opacity-[0.035] [background-image:linear-gradient(#142327_1px,transparent_1px),linear-gradient(90deg,#142327_1px,transparent_1px)] [background-size:44px_44px]">
      </div>

      <header class="border-b border-[#17282a]/10 bg-[#f8f7f4]/80 backdrop-blur-xl">
        <div class="mx-auto flex max-w-7xl items-center justify-between px-5 py-4 sm:px-8">
          <.link href={~p"/"} class="group inline-flex items-center gap-3" aria-label="ホームへ">
            <span class="grid size-10 place-items-center rounded-2xl bg-[#173b3d] text-[#d9eee5] shadow-lg shadow-[#173b3d]/15 transition duration-200 group-hover:-translate-y-0.5 group-hover:shadow-xl">
              <.icon name="hero-finger-print" class="size-6" />
            </span>
            <span class="leading-tight">
              <span class="block text-sm font-bold tracking-[0.18em] text-[#173b3d]">KEYSTONE</span>
              <span class="mt-0.5 block text-[10px] font-semibold tracking-[0.19em] text-[#667575]">PASSKEY DEMO</span>
            </span>
          </.link>

          <nav aria-label="メインナビゲーション" class="flex items-center gap-2 sm:gap-3">
            <%= if @current_user do %>
              <.link
                href={~p"/me"}
                class="hidden rounded-full px-4 py-2 text-sm font-semibold text-[#405252] transition hover:bg-white/80 hover:text-[#173b3d] sm:inline-flex"
              >
                マイページ
              </.link>
              <.form for={@logout_form} id="logout-form" action={~p"/session"} method="delete">
                <button
                  type="submit"
                  class="inline-flex items-center gap-2 rounded-full border border-[#173b3d]/15 bg-white/75 px-4 py-2 text-sm font-semibold text-[#304647] transition duration-200 hover:-translate-y-0.5 hover:border-[#173b3d]/35 hover:bg-white"
                >
                  <.icon name="hero-arrow-right-on-rectangle" class="size-4" />
                  <span>ログアウト</span>
                </button>
              </.form>
            <% else %>
              <.link
                href={~p"/session/new"}
                class="rounded-full px-4 py-2 text-sm font-semibold text-[#405252] transition hover:bg-white/80 hover:text-[#173b3d]"
              >
                ログイン
              </.link>
              <.link
                href={~p"/registration/new"}
                class="inline-flex items-center gap-2 rounded-full bg-[#173b3d] px-4 py-2 text-sm font-semibold text-white shadow-md shadow-[#173b3d]/15 transition duration-200 hover:-translate-y-0.5 hover:bg-[#245456] hover:shadow-lg"
              >
                はじめる <.icon name="hero-arrow-up-right" class="size-4" />
              </.link>
            <% end %>
          </nav>
        </div>
      </header>

      <main class="mx-auto w-full max-w-7xl px-5 py-10 sm:px-8 sm:py-14 lg:py-16">
        {render_slot(@inner_block)}
      </main>

      <footer class="mx-auto flex max-w-7xl flex-col gap-2 border-t border-[#17282a]/10 px-5 py-6 text-xs text-[#73807f] sm:flex-row sm:items-center sm:justify-between sm:px-8">
        <span>パスキー認証のしくみを試すローカルデモ</span>
        <span>WebAuthn · Phoenix · Wax</span>
      </footer>

      <.flash_group flash={@flash} />
    </div>
    """
  end

  @doc "ページ上部にフラッシュメッセージをまとめて表示します。"
  attr :flash, :map, required: true, doc: "表示するフラッシュメッセージ"
  attr :id, :string, default: "flash-group", doc: "表示領域のDOM ID"

  def flash_group(assigns) do
    ~H"""
    <div
      id={@id}
      class="pointer-events-none fixed inset-x-4 top-20 z-50 mx-auto max-w-xl space-y-3"
      aria-live="polite"
    >
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />
    </div>
    """
  end
end
