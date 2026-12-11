defmodule GorgonWeb.ModelLive do
  @moduledoc """
  Model: the active stat and breed fits beside a refit on the current data
  (`Gorgon.Overlay.Models`), with Activate buttons. Fits change only when
  Nick presses one.
  """
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Overlay
  alias Gorgon.Overlay.Models

  # A base or weight change this large is highlighted.
  @base_change 2.0
  @weight_change 0.1

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Overlay.subscribe()

    {:ok,
     socket
     |> assign(page_title: "Model", review: nil, confirm: nil)
     |> start_review()}
  end

  defp start_review(socket), do: start_async(socket, :review, fn -> Models.review() end)

  @impl true
  def handle_async(:review, {:ok, r}, socket), do: {:noreply, assign(socket, review: r)}

  def handle_async(:review, {:exit, reason}, socket),
    do: {:noreply, put_flash(socket, :error, "Refit failed: #{inspect(reason)}")}

  @impl true
  def handle_info({:changed, _}, socket), do: {:noreply, start_review(socket)}

  @impl true
  def handle_event("activate_refit", %{"kind" => kind}, socket) do
    socket =
      case Models.activate_refit(kind) do
        {:ok, fit} -> put_flash(socket, :info, "Activated ##{fit.id} #{fit.kind}: #{fit.version}")
        {:error, e} -> put_flash(socket, :error, "Not activated: #{inspect(e)}")
      end

    {:noreply, start_review(socket)}
  end

  def handle_event("activate", %{"id" => id}, socket) do
    socket =
      case Models.activate(String.to_integer(id)) do
        {:ok, fit} -> put_flash(socket, :info, "Activated ##{fit.id} #{fit.kind}: #{fit.version}")
        {:error, e} -> put_flash(socket, :error, "Not activated: #{inspect(e)}")
      end

    {:noreply, start_review(socket)}
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        base_change: @base_change,
        weight_change: @weight_change,
        s: assigns.review && assigns.review.stats,
        b: assigns.review && assigns.review.breeds
      )

    ~H"""
    <Layouts.app flash={@flash} active={:model}>
      <p :if={@review == nil} class="opacity-60">Refitting on the current data…</p>

      <div :if={@review} class="space-y-3">
        <section>
          <h2 class="section">Stat formula</h2>
          <div :if={@s.active} class="text-xs">
            Active: <b>#{@s.active.id}</b> {@s.active.version} · {@s.active.sample_size} horses ·
            out-of-sample error {@s.active.error}
          </div>

          <p :if={@s.same_as_active} class="mt-1">
            Up to date: a refit on the current data gives the active fit.
          </p>

          <div :if={not @s.same_as_active} class="card-row mt-1 space-y-1">
            <div class="font-semibold">
              Refit on {@s.proposed.horses} horses
              <span :if={@s.new_horses > 0} class="font-normal">({@s.new_horses} more than the active fit)</span>
            </div>
            <div class="text-xs">
              Out-of-sample error <b>{@s.proposed.loo_error}</b>
              (active fit: {@s.active && @s.active.error} when it was made, on fewer horses) ·
              in-sample {@s.proposed.error} (active fit on the same horses: {@s.active_error_now})
            </div>
            <div class={["text-xs", verdict_class(@s)]}>{verdict(@s)}</div>

            <table class="text-xs w-full mt-1">
              <tr class="opacity-60">
                <td>points per gene</td>
                <td class="text-right">active</td>
                <td class="text-right">refit</td>
                <td class="text-right">bias</td>
              </tr>
              <tr :for={{stat, old, new} <- @s.weights}>
                <td>{stat_label(String.to_atom(stat))}</td>
                <td class="text-right">{w(old)}</td>
                <td class={["text-right", moved?(old, new, @weight_change) && "text-warning"]}>
                  {w(new)}
                </td>
                <td class="text-right opacity-70">{bias(@s.proposed.by_stat, stat)}</td>
              </tr>
            </table>

            <details class="text-xs">
              <summary class="cursor-pointer opacity-70">Breed bases (active → refit)</summary>
              <div :for={{breed, cells} <- @s.bases} class="mt-1">
                <span class="font-semibold">{breed}</span>
                <span :for={{stat, old, new} <- cells} class="mr-2">
                  {abbrev(stat)}
                  <span class={moved?(old, new, @base_change) && "text-warning"}>
                    {num(old)}→{num(new)}
                  </span>
                </span>
              </div>
            </details>

            <div class="flex justify-end pt-1">
              <button
                class="btn btn-sm btn-primary"
                phx-click="activate_refit"
                phx-value-kind="stats"
                data-confirm="Use this refit for every prediction from now on? (Saved predictions keep the fit that made them.)"
              >
                Activate refit
              </button>
            </div>
          </div>
        </section>

        <section>
          <h2 class="section">Breed rule</h2>
          <div :if={@b.active} class="text-xs">
            Active: <b>#{@b.active.id}</b> {@b.active.version}
          </div>
          <p :if={@b.same_as_active}>
            Up to date: {@b.labelled} labelled horses give the same {@b.orders} feasible orders.
          </p>
          <div :if={not @b.same_as_active} class="card-row mt-1">
            <div>
              Refit on {@b.labelled} labelled horses: {@b.orders} feasible orders (differs from the active fit).
            </div>
            <div class="flex justify-end pt-1">
              <button
                class="btn btn-sm btn-primary"
                phx-click="activate_refit"
                phx-value-kind="breeds"
                data-confirm="Use this breed refit from now on?"
              >
                Activate refit
              </button>
            </div>
          </div>
        </section>

        <section :if={@review.pending != []}>
          <h2 class="section">Saved, not active</h2>
          <div :for={f <- @review.pending} class="flex justify-between items-center text-xs">
            <span>#{f.id} {f.kind}: {f.version} · error {f.error || "-"}</span>
            <button
              class="btn btn-xs"
              phx-click="activate"
              phx-value-id={f.id}
              data-confirm={"Activate ##{f.id}?"}
            >
              Activate
            </button>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end

  defp verdict(s) do
    cond do
      s.active == nil ->
        "No active fit yet."

      s.proposed.loo_error < s.active.error - 0.05 ->
        "Better on unseen horses than the active fit was."

      s.proposed.loo_error > s.active.error + 0.05 ->
        "Worse on unseen horses than the active fit was."

      true ->
        "About as good on unseen horses as the active fit was."
    end
  end

  defp verdict_class(s) do
    cond do
      s.active == nil -> ""
      s.proposed.loo_error < s.active.error - 0.05 -> "text-success"
      s.proposed.loo_error > s.active.error + 0.05 -> "text-warning"
      true -> ""
    end
  end

  defp w(nil), do: "-"
  defp w({p, n}) when p == n, do: fmt(p)
  defp w({p, n}), do: "+#{fmt(p)} / -#{fmt(n)}"

  defp fmt(x), do: :erlang.float_to_binary(x * 1.0, decimals: 2)

  defp moved?({p1, n1}, {p2, n2}, d), do: abs(p1 - p2) >= d or abs(n1 - n2) >= d
  defp moved?(a, b, d) when is_number(a) and is_number(b), do: abs(a - b) >= d
  defp moved?(_, _, _), do: false

  defp bias(by_stat, stat) do
    case by_stat[String.to_atom(stat)] do
      %{bias: b} -> if(b >= 0, do: "+", else: "") <> :erlang.float_to_binary(b * 1.0, decimals: 1)
      _ -> "-"
    end
  end

  defp abbrev("temperament"), do: "T"
  defp abbrev("toughness"), do: "To"
  defp abbrev("ruggedness"), do: "R"
  defp abbrev("enthusiasm"), do: "E"
  defp abbrev("friendliness"), do: "F"
  defp abbrev("intelligence"), do: "I"
  defp abbrev("virility"), do: "V"
end
