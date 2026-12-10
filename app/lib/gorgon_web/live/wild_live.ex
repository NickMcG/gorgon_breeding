defmodule GorgonWeb.WildLive do
  @moduledoc """
  Gene hunting: every uncaptured wild horse export, judged as if it joined
  the stable (`Gorgon.Engine.hunt/2`). `/wild` lists them (open first);
  `/wild/:id` is one card, where sex, breed shown, headgear and notes are
  entered (saved to wild_horses.csv on change) and Captured / Passed decide.
  """
  use GorgonWeb, :live_view

  import GorgonWeb.Fmt

  alias Gorgon.Engine
  alias Gorgon.Genetics.{GeneTable, Layout}
  alias Gorgon.Overlay
  alias Gorgon.Overlay.Wild

  @profile Gorgon.Species.Horse

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Overlay.subscribe()

    {:ok,
     assign(socket,
       page_title: "Wild",
       breeds: Enum.map(@profile.breeds(), & &1.name),
       profile_stats: @profile.stats()
     )}
  end

  @impl true
  def handle_params(%{"id" => id}, _uri, socket) do
    case Wild.get(id) do
      nil ->
        {:noreply, socket |> put_flash(:error, "No such wild horse") |> push_patch(to: ~p"/wild")}

      e ->
        {:noreply, socket |> assign(id: id) |> load_card(e)}
    end
  end

  def handle_params(_params, _uri, socket),
    do: {:noreply, socket |> assign(id: nil) |> load_list()}

  defp load_list(socket) do
    entries =
      for e <- Wild.list() do
        Map.put(e, :hunt, if(Wild.open?(e), do: hunt(e)))
      end

    {open, done} = Enum.split_with(entries, &Wild.open?/1)
    assign(socket, open: open, done: done)
  end

  defp load_card(socket, e) do
    assign(socket, entry: e, hunt: if(e.status == "candidate", do: hunt(e)))
  end

  defp hunt(%{states: nil}), do: nil

  defp hunt(e) do
    case Engine.hunt(e.states, sex: e.sex, breed: e.breed) do
      {:ok, r} -> r
      {:error, _} -> nil
    end
  end

  @impl true
  def handle_info({:changed, _}, %{assigns: %{id: nil}} = socket),
    do: {:noreply, load_list(socket)}

  def handle_info({:changed, _}, socket) do
    case Wild.get(socket.assigns.id) do
      nil -> {:noreply, socket}
      e -> {:noreply, load_card(socket, e)}
    end
  end

  @impl true
  def handle_event("change", %{"f" => f}, socket) do
    horns =
      case {f["headgear"], String.trim(f["kind"] || "")} do
        {"", _} -> ""
        {"none", _} -> "none"
        {kind, ""} -> kind
        {_, text} -> text
      end

    save(socket, %{
      "sex" => f["sex"] || "",
      "breed" => f["breed"] || "",
      "horns" => horns,
      "notes" => f["notes"] || ""
    })
  end

  def handle_event("decide", %{"decision" => d}, socket) do
    socket = save(socket, %{"decision" => d}) |> elem(1)
    {:noreply, if(d == "open", do: socket, else: push_patch(socket, to: ~p"/wild"))}
  end

  defp save(socket, changes) do
    case Wild.update(socket.assigns.id, changes) do
      {:ok, e} -> {:noreply, load_card(socket, e)}
      {:error, msg} -> {:noreply, put_flash(socket, :error, msg)}
    end
  end

  @impl true
  def render(%{id: nil} = assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:wild}>
      <section>
        <h2 class="section">To decide ({length(@open)})</h2>
        <p :if={@open == []} class="opacity-60">
          Export a wild horse's genes in game (Genes_WildHorse.txt); it is judged here within seconds.
        </p>
        <.link
          :for={e <- @open}
          patch={~p"/wild/#{e.id}"}
          class="card-row block hover:bg-base-200"
        >
          <div class="flex justify-between">
            <span class="font-semibold">{e.breed || (e.hunt && e.hunt.breed) || "?"} · {sex(e.sex)}</span>
            <span class="opacity-60 text-xs">{clock(e.seen_at)}</span>
          </div>
          <div :if={e.hunt} class="text-xs">
            <.verdict v={e.hunt.verdict} /> {e.hunt.reason}
          </div>
        </.link>
      </section>

      <section :if={@done != []}>
        <h2 class="section">Decided</h2>
        <.link
          :for={e <- @done}
          patch={~p"/wild/#{e.id}"}
          class="card-row flex justify-between text-xs hover:bg-base-200"
        >
          <span>{e.breed || "?"} · {sex(e.sex)} · {clock(e.seen_at)}</span>
          <span>{e.decision}{e.captured_as && " as #{short(e.captured_as)}"}</span>
        </.link>
      </section>
    </Layouts.app>
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:wild}>
      <.link patch={~p"/wild"} class="text-xs opacity-60">← Wild</.link>
      <div class="flex justify-between items-baseline mt-1">
        <span class="font-semibold">Wild horse {@entry.id}</span>
        <span class="text-xs opacity-60">seen {clock(@entry.seen_at)}</span>
      </div>

      <div :if={@hunt} class="mt-1">
        <.verdict v={@hunt.verdict} /> <span class="text-sm">{@hunt.reason}</span>
      </div>
      <div :if={@entry.status != "candidate"} class="mt-1 text-sm">
        In the stable as <.link navigate={~p"/horses/#{@entry.name}"} class="link">{@entry.name}</.link>.
      </div>

      <form id="wild-entry" phx-change="change" class="mt-2 space-y-2">
        <.row label="Sex">
          <label :for={{v, l} <- [{"", "?"}, {"male", "male"}, {"female", "female"}]} class="mr-3">
            <input
              type="radio"
              name="f[sex]"
              value={v}
              checked={(@entry.sex || "") == v}
              class="radio radio-xs"
            />
            {l}
          </label>
        </.row>

        <.row label="Breed shown">
          <select name="f[breed]" class="select select-xs w-full">
            <option value="" selected={@entry.breed == nil}>
              {if @hunt,
                do: "#{elem(@hunt.breed_guess, 0)} (#{guess_word(@hunt.breed_guess)})",
                else: "?"}
            </option>
            <option :for={b <- @breeds} value={b} selected={@entry.breed == b}>{b}</option>
          </select>
        </.row>

        <.row label="Headgear">
          <label
            :for={
              {v, l} <- [
                {"", "not checked"},
                {"none", "none"},
                {"horn", "horn"},
                {"antlers", "antlers"}
              ]
            }
            class="mr-3"
          >
            <input
              type="radio"
              name="f[headgear]"
              value={v}
              checked={headgear_choice(@entry.horns) == v}
              class="radio radio-xs"
            />
            {l}
          </label>
          <input
            :if={headgear_choice(@entry.horns) in ["horn", "antlers"]}
            name="f[kind]"
            value={if @entry.horns in ["horn", "antlers"], do: "", else: @entry.horns}
            placeholder="kind, e.g. unicorn horn, deer antlers"
            phx-debounce="500"
            class="input input-xs w-full mt-1"
          />
        </.row>

        <.row label="Notes">
          <textarea name="f[notes]" phx-debounce="800" class="textarea textarea-xs w-full" rows="2">{@entry.notes}</textarea>
        </.row>
      </form>

      <div class="flex gap-2 justify-end pt-2">
        <button
          :if={@entry.decision != "open" and @entry.status == "candidate"}
          class="btn btn-sm"
          phx-click="decide"
          phx-value-decision="open"
        >
          Reopen
        </button>
        <button
          :if={@entry.decision == "open"}
          class="btn btn-sm"
          phx-click="decide"
          phx-value-decision="passed"
        >
          Passed
        </button>
        <button
          :if={@entry.decision == "open"}
          class="btn btn-sm btn-primary"
          phx-click="decide"
          phx-value-decision="captured"
        >
          Captured
        </button>
      </div>
      <p
        :if={@entry.decision == "captured" and @entry.status == "candidate"}
        class="text-xs opacity-60"
      >
        Marked captured. Export its genes from the stable to link it by genome.
      </p>

      <div :if={@hunt} class="space-y-2 mt-2">
        <section>
          <h2 class="section">For the stable</h2>
          <div :for={{s, r} <- Enum.sort(@hunt.by_sex)} class="text-sm">
            {if map_size(@hunt.by_sex) > 1, do: "As a #{s}: ", else: ""}round value <b>{gain(r.gain)}</b>; best mating {num(
              elem(r.best, 0)
            )} with {short(elem(r.best, 1))}
          </div>
          <div :if={@hunt.beats} class="text-xs opacity-80">
            That foal: Standardbred {pct(@hunt.beats.p_breed)}, beats best colt {pct(
              @hunt.beats.p_better["male"]
            )} / filly {pct(@hunt.beats.p_better["female"])}
          </div>
          <div :if={@hunt.replaces} class="text-xs opacity-80">
            No free slot: {replaces(@hunt.replaces)}
          </div>
        </section>

        <section>
          <h2 class="section">Alleles</h2>
          <.item
            label="Missing"
            hint="no stable horse carries"
            text={alleles(@hunt.missing, @hunt.target)}
          />
          <.item label="Rare" text={Enum.map_join(@hunt.rare, ", ", &rare(&1, @hunt.target))} />
          <.item
            label="Headgear"
            hint="unverified candidates"
            text={Enum.map_join(@hunt.headgear, ", ", &headgear/1)}
          />
          <.item
            :if={@hunt.unknown_missing != []}
            label="Unknown"
            hint="missing in the stable, ? here"
            text={alleles(@hunt.unknown_missing, @hunt.target)}
          />
        </section>

        <section>
          <h2 class="section">
            Itself as {@hunt.breed}
            <span class="font-normal opacity-60">(model)</span>
          </h2>
          <div class="grid grid-cols-2 gap-x-4 text-xs">
            <div :for={s <- @profile_stats} class="flex justify-between">
              <span>{stat_label(s)}</span><span>{num(@hunt.stats[s])}</span>
            </div>
          </div>
          <div :if={@hunt.score} class="text-xs opacity-80">score {num(@hunt.score)}</div>
        </section>
      </div>
    </Layouts.app>
    """
  end

  attr :v, :atom, required: true

  defp verdict(assigns) do
    ~H"""
    <span class={[
      "badge badge-sm",
      @v == :capture && "badge-success",
      @v == :maybe && "badge-warning",
      @v == :skip && "badge-ghost"
    ]}>
      {@v}
    </span>
    """
  end

  attr :label, :string, required: true
  slot :inner_block, required: true

  defp row(assigns) do
    ~H"""
    <div class="flex gap-2 items-start">
      <span class="w-24 text-xs pt-1 opacity-80">{@label}</span>
      <div class="flex-1 text-sm">{render_slot(@inner_block)}</div>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :hint, :string, default: nil
  attr :text, :string, required: true

  defp item(assigns) do
    ~H"""
    <div class="flex gap-2 items-start text-xs">
      <span class="w-20 opacity-80" title={@hint}>{@label}</span>
      <span class="flex-1">{if @text == "", do: "none", else: @text}</span>
    </div>
    """
  end

  defp sex(nil), do: "sex ?"
  defp sex(s), do: s

  defp guess_word({_, :rule}), do: "by the breed rule"
  defp guess_word({_, :guess}), do: "best guess"

  # The horns column: "" (not checked), "none", or the headgear seen.
  defp headgear_choice(nil), do: ""
  defp headgear_choice("none"), do: "none"

  defp headgear_choice(text) do
    if String.contains?(String.downcase(text), "antler"), do: "antlers", else: "horn"
  end

  defp gain(x) when x > 0, do: "+#{Float.round(x, 1)}"
  defp gain(_), do: "no change"

  defp replaces(:itself), do: "it would be the weakest horse itself"

  defp replaces({name, loss}),
    do: "would replace #{short(name)} (round value -#{Float.round(loss * 1.0, 1)})"

  defp coord(i), do: Layout.coord_of_index(@profile.layout(), i)
  defp rd(:recessive), do: "R"
  defp rd(:expressed), do: "D"

  defp alleles(list, target) do
    effects = GeneTable.effects(@profile)

    Enum.map_join(list, ", ", fn {i, want} ->
      stat =
        case Gorgon.Engine.Target.effect_of(effects, i, want) do
          {stat, _} -> stat_label(stat)
          nil -> if i in target.switch.positions, do: "#{target.breed} switch", else: "no stat"
        end

      "#{coord(i)} #{rd(want)} (#{stat})"
    end)
  end

  defp rare(%{index: i, want: want, why: why}, target) do
    alleles([{i, want}], target) <>
      case why do
        {:one_carrier, name} -> " only #{short(name)}"
        {:no_carrier_of_sex, sex} -> " no #{sex} carries"
      end
  end

  defp headgear(%{index: i, state: state, strong: strong}) do
    coord(i) <> if(state == :unknown, do: " ?", else: "") <> if(strong, do: " (main)", else: "")
  end
end
