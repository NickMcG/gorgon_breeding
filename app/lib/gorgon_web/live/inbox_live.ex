defmodule GorgonWeb.InboxLive do
  @moduledoc """
  Inbox: screenshots imported by the watcher waiting for review, horses with
  genes but no stats, and recent import messages. `/inbox/:id` reviews one
  screenshot: what was read beside the model's prediction and the current
  record, as an editable form; Keep writes horse_stats.csv.
  """
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Overlay
  alias Gorgon.Overlay.{Inbox, Watcher}

  # A read this far from the model's prediction is highlighted (about 3x the
  # model's out-of-sample error).
  @far 12

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Overlay.subscribe()
    {:ok, assign(socket, page_title: "Inbox")}
  end

  @impl true
  def handle_params(%{"id" => id}, _uri, socket) do
    case Inbox.get(String.to_integer(id)) do
      nil ->
        {:noreply,
         socket |> put_flash(:error, "No such screenshot") |> push_patch(to: ~p"/inbox")}

      shot ->
        draft = Inbox.draft(shot)

        {:noreply,
         assign(socket,
           shot: shot,
           form: draft,
           read: Inbox.read_values(shot),
           prediction: Inbox.prediction(draft["name"], draft["breed"])
         )}
    end
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket |> assign(shot: nil) |> load()}

  defp load(socket) do
    assign(socket,
      pending: Inbox.pending(),
      missing: Inbox.missing_stats(),
      no_genes: Inbox.missing_genes(),
      log: Watcher.log()
    )
  end

  @impl true
  def handle_info({:changed, _}, %{assigns: %{shot: nil}} = socket), do: {:noreply, load(socket)}
  def handle_info({:changed, _}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("change", %{"f" => f}, socket) do
    form = Map.merge(socket.assigns.form, f)

    {:noreply,
     assign(socket, form: form, prediction: Inbox.prediction(form["name"], form["breed"]))}
  end

  def handle_event("keep", %{"f" => f}, socket) do
    case Inbox.keep(socket.assigns.shot.id, Map.merge(socket.assigns.form, f)) do
      {:ok, r} ->
        {:noreply, socket |> put_flash(:info, kept_message(r)) |> push_patch(to: ~p"/inbox")}

      {:error, msg} ->
        {:noreply, put_flash(socket, :error, msg)}
    end
  end

  def handle_event("dismiss", _, socket) do
    Inbox.dismiss(socket.assigns.shot.id)

    {:noreply,
     socket
     |> put_flash(:info, "Dismissed: nothing written, the file stays in Screenshots")
     |> push_patch(to: ~p"/inbox")}
  end

  def handle_event("clear_log", _, socket) do
    Watcher.clear_log()
    {:noreply, assign(socket, log: [])}
  end

  defp kept_message(r) do
    [
      cond do
        r.new? -> "#{r.name} added to horse_stats.csv"
        r.unchanged? -> "#{r.name}: horse_stats.csv already up to date"
        true -> "#{r.name} updated in horse_stats.csv"
      end,
      r.foal_of &&
        "mating #{short(elem(r.foal_of, 0))} × #{short(elem(r.foal_of, 1))} marked foal",
      if(r.trashed?, do: "screenshot moved to the Trash", else: "screenshot left in place"),
      r.warnings != [] && "import: " <> Enum.map_join(r.warnings, "; ", &elem(&1, 1))
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  @impl true
  def render(%{shot: nil} = assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:inbox}>
      <section>
        <h2 class="section">Screenshots to review ({length(@pending)})</h2>
        <p :if={@pending == []} class="opacity-60">
          Nothing to review. New stable previews appear here when saved in game.
        </p>
        <.link
          :for={s <- @pending}
          patch={~p"/inbox/#{s.id}"}
          class="card-row flex gap-2 items-center hover:bg-base-200"
        >
          <img :if={img(s)} src={img(s)} class="w-16 h-10 object-cover rounded" />
          <div class="flex-1">
            <div class="flex justify-between">
              <span class="font-semibold">{Inbox.name(s) || "?"}</span>
              <span class="opacity-60 text-xs">{when_taken(s)}</span>
            </div>
            <div class="text-xs">
              <span :if={s.kind == "view"} class="badge badge-xs">extra view</span>
              <span :if={s.horse == nil} class="badge badge-xs badge-info">new horse?</span>
              <span :for={f <- s.flags} class="badge badge-xs badge-warning">{f}</span>
            </div>
          </div>
        </.link>
      </section>

      <section :if={@no_genes != []}>
        <h2 class="section">No genes yet ({length(@no_genes)})</h2>
        <p class="opacity-60 text-xs">
          Export their genes in game (Genes button in the stable). Until then the plan,
          Stable and release suggestions leave them out.
        </p>
        <div :for={n <- @no_genes}><.horse name={n} /></div>
      </section>

      <section :if={@missing != []}>
        <h2 class="section">Genes but no stats ({length(@missing)})</h2>
        <p class="opacity-60 text-xs">
          Save a stable-preview screenshot of each to record its stats.
        </p>
        <div :for={n <- @missing}><.horse name={n} /></div>
      </section>

      <section>
        <h2 class="section flex justify-between">
          <span>Import log</span>
          <button :if={@log != []} class="btn btn-xs btn-ghost" phx-click="clear_log">Clear</button>
        </h2>
        <p :if={@log == []} class="opacity-60">No messages.</p>
        <div :for={e <- @log} class="text-xs">
          <span class="opacity-60">{clock(e.at)}</span>
          <span class={level_class(e.level)}>{e.msg}</span>
        </div>
      </section>
    </Layouts.app>
    """
  end

  def render(assigns) do
    assigns = assign(assigns, far: @far)

    ~H"""
    <Layouts.app flash={@flash} active={:inbox}>
      <.link patch={~p"/inbox"} class="text-xs opacity-60">← Inbox</.link>
      <img :if={img(@shot)} src={img(@shot)} class="w-full rounded mt-1" />
      <div class="text-xs opacity-60 mt-1">
        {@shot.file_name} · {when_taken(@shot)} · {@shot.background}
        <span :if={@shot.kind == "view"}>· extra view</span>
      </div>
      <div :if={@shot.flags != []} class="mt-1">
        <span :for={f <- @shot.flags} class="badge badge-xs badge-warning mr-1">{f}</span>
        <div class="text-xs opacity-70">Flagged: kept or not, this file stays in Screenshots.</div>
      </div>
      <ul :if={@shot.notes != []} class="text-xs opacity-70 list-disc ml-4 mt-1">
        <li :for={n <- @shot.notes}>{n}</li>
      </ul>

      <form id="review" phx-change="change" phx-submit="keep" class="mt-2 space-y-1">
        <div class="flex justify-between items-baseline">
          <span class="font-semibold">{@form["name"]}</span>
          <span class="text-xs opacity-60">
            {if @form["new?"], do: "new row in horse_stats.csv", else: "updates the existing row"}
          </span>
        </div>
        <input type="hidden" name="f[name]" value={@form["name"]} />

        <.row label="Sex">
          <select name="f[sex]" class="select select-xs w-full">
            <option value="" selected={@form["sex"] == ""}>?</option>
            <option :for={s <- ~w(male female)} value={s} selected={@form["sex"] == s}>{s}</option>
          </select>
        </.row>
        <.row
          :for={f <- ~w(breed sire dam)}
          label={String.capitalize(f)}
          hint={differs(@read[f], @form[f])}
        >
          <input name={"f[#{f}]"} value={@form[f]} class="input input-xs w-full" />
        </.row>

        <h3 class="section">
          Stats <span class="opacity-60 font-normal">input · screen · model</span>
        </h3>
        <.row :for={s <- Inbox.stats()} label={label(s)}>
          <div class="flex gap-2 items-center">
            <input name={"f[#{s}]"} value={@form[s]} class="input input-xs w-14" inputmode="numeric" />
            <span class="w-8 text-right">{@read[s] || "-"}</span>
            <span class={[
              "w-8 text-right",
              far?(@form[s], @prediction && @prediction[s], @far) && "text-warning font-semibold"
            ]}>
              {num(@prediction && @prediction[s])}
            </span>
          </div>
        </.row>

        <h3 class="section">Looks</h3>
        <.row :for={f <- Inbox.looks()} label={label(f)} hint={differs(@read[f], @form[f])}>
          <input name={"f[#{f}]"} value={@form[f]} class="input input-xs w-full" />
        </.row>
        <.row label="Notes">
          <textarea name="f[notes]" class="textarea textarea-xs w-full" rows="2">{@form["notes"]}</textarea>
        </.row>

        <div class="flex gap-2 justify-end pt-2">
          <button type="button" class="btn btn-sm" phx-click="dismiss">Dismiss</button>
          <button class="btn btn-sm btn-primary">Keep</button>
        </div>
      </form>
    </Layouts.app>
    """
  end

  attr :label, :string, required: true
  attr :hint, :string, default: nil
  slot :inner_block, required: true

  defp row(assigns) do
    ~H"""
    <div class="flex gap-2 items-start">
      <span class="w-24 text-xs pt-1 opacity-80">{@label}</span>
      <div class="flex-1">
        {render_slot(@inner_block)}
        <div :if={@hint} class="text-xs opacity-60">{@hint}</div>
      </div>
    </div>
    """
  end

  defp label("height_vs_197"), do: "Height vs 197"
  defp label("virility"), do: "Virility/Fert."
  defp label(s), do: String.capitalize(s)

  # The screen's value when the form shows something else (e.g. the record).
  defp differs(nil, _), do: nil
  defp differs(read, form) when read == form, do: nil
  defp differs(read, _), do: "screen: #{read}"

  defp far?(v, pred, far) when is_number(pred) do
    case Integer.parse(v || "") do
      {n, ""} -> abs(n - pred) > far
      _ -> false
    end
  end

  defp far?(_, _, _), do: false

  defp img(%{crop_path: nil}), do: nil

  defp img(%{crop_path: p}) do
    root = Application.get_env(:gorgon, :horse_images_dir)
    if root && String.starts_with?(p, root), do: "/horse-images/" <> Path.relative_to(p, root)
  end

  defp when_taken(s), do: s.taken_at |> Overlay.local() |> clock()

  defp level_class(:error), do: "text-error"
  defp level_class(:warn), do: "text-warning"
  defp level_class(_), do: ""
end
