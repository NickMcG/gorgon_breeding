defmodule Mix.Tasks.Gorgon.Fit do
  @shortdoc "Refit models from the registry; new fits wait for approval"
  @moduledoc """
      mix gorgon.fit [stats] [--dry-run]
      mix gorgon.fit breeds [--dry-run]
      mix gorgon.fit --list
      mix gorgon.fit --activate ID

  `stats` (the default) refits the stat formula from every horse with a full
  genome and recorded stats. It prints the new fit beside the active one
  (error on the same horses, leave-one-horse-out error, per-stat bias, bases
  and weights, and the back-test with each), then saves it **inactive**.
  Predictions keep using the active fit until `--activate ID`.

  `breeds` finds every breed priority order and threshold range consistent
  with all labelled horses (partial genomes included; unknown positions may
  be either state). With it active, a predicted breed is `rule` only when
  every feasible order agrees.

  `--dry-run` prints the comparison without saving.
  """
  use Mix.Task

  require Logger

  alias Gorgon.{Engine, Learning}
  alias Gorgon.Registry.ModelFit

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)a

  @impl true
  def run(args) do
    {opts, rest, _} =
      OptionParser.parse(args, strict: [list: :boolean, activate: :integer, dry_run: :boolean])

    Mix.Task.run("app.start")
    Logger.configure(level: :info)

    cond do
      opts[:list] -> list()
      opts[:activate] -> activate(opts[:activate])
      rest in [[], ["stats"]] -> stats(opts)
      rest == ["breeds"] -> breeds(opts)
      true -> Mix.raise("unknown kind #{inspect(rest)}; use `stats` or `breeds`")
    end
  end

  defp info(msg), do: Mix.shell().info(msg)

  defp list do
    for f <- Learning.list_fits() do
      mark = if f.active, do: "*", else: " "

      info(
        "#{mark} ##{f.id} #{f.kind}  #{f.version}  horses #{f.sample_size}, values #{f.values}, error #{f.error}"
      )
    end

    info("(* = active)")
  end

  defp activate(id) do
    case Learning.activate(id) do
      {:ok, fit} -> info("Activated ##{fit.id} #{fit.kind}: #{fit.version}")
      {:error, :not_found} -> Mix.raise("no model fit ##{id}")
      {:error, e} -> Mix.raise("could not activate ##{id}: #{inspect(e)}")
    end
  end

  defp stats(opts) do
    r = Learning.refit_stats()
    %{fit: fit, loo: loo} = r.proposed

    info(
      "Stat refit on #{fit.horses} horses, #{fit.values} values (#{fit.exact_values} exact; the rest at 0 or a cap, fitted as bounds)"
    )

    info("")
    info("Variants (leave-one-horse-out = each horse predicted by a fit made without it):")

    for v <- r.variants do
      chosen = if v == r.proposed, do: "  <- proposed", else: ""

      info(
        "  #{String.pad_trailing(to_string(v.fit.variant), 15)} in-sample #{v.fit.error}  out-of-sample #{v.loo.error}#{chosen}"
      )
    end

    info("")
    info("Proposed weights (points per gene):")

    case fit.params["weights"] do
      %{"by_stat" => by_stat} ->
        for stat <- @stats, w = by_stat[Atom.to_string(stat)] do
          info(
            "  #{String.pad_trailing(to_string(stat), 13)} +#{w["positive"]} / -#{w["negative"]}"
          )
        end

      w ->
        info("  every stat     +#{w["positive"]} / -#{w["negative"]}")
    end

    info("")

    if r.active do
      info("Active fit ##{r.active.id} (#{r.active.version}):")

      info(
        "  stated error #{r.active.error}; error on these #{fit.horses} horses now #{r.active_error_now}"
      )
    end

    info(
      "Proposed: in-sample #{fit.error}, out-of-sample #{loo.error} over #{loo.predicted} values " <>
        "(#{loo.unpredictable} not predictable: only horse of its breed)"
    )

    info("")
    info("Out-of-sample by stat (bias = average actual - predicted):")

    for stat <- @stats, s = loo.by_stat[stat] do
      info(
        "  #{String.pad_trailing(to_string(stat), 13)} bias #{fmt(s.bias)}  error #{s.error}  (#{s.n} values)"
      )
    end

    info("")
    info("Bases (proposed vs active):")
    active_bases = (r.active && r.active.params["bases"]) || %{}

    bounded =
      for b <- fit.params["bounded_bases"], into: MapSet.new(), do: {b["breed"], b["stat"]}

    for {breed, bases} <- Enum.sort(fit.params["bases"]) do
      cells =
        for stat <- @stats, s = Atom.to_string(stat), Map.has_key?(bases, s) do
          old = get_in(active_bases, [breed, s])
          limit = if MapSet.member?(bounded, {breed, s}), do: "<=", else: ""
          "#{abbrev(s)} #{limit}#{round(bases[s])}#{if old, do: " (#{old})", else: ""}"
        end

      info("  #{String.pad_trailing(breed, 13)} " <> Enum.join(cells, ", "))
    end

    info("  (<= : every reading was 0, so only an upper limit is known)")
    info("")

    candidate = %ModelFit{params: fit.params, error: loo.error}
    old_bt = r.active && Engine.backtest_summary(Engine.backtest())
    new_bt = Engine.backtest_summary(Engine.backtest(fit: candidate))

    info("Back-test on #{new_bt.foals} foals (stats inside 10-90% range; nominal 80%):")

    if old_bt,
      do: info("  active:   #{old_bt.inside}/#{old_bt.compared}, mean abs error #{old_bt.mae}")

    info("  proposed: #{new_bt.inside}/#{new_bt.compared}, mean abs error #{new_bt.mae}")
    info("  (these foals are also in the fit, so this flatters the proposed fit a little)")
    info("")

    cond do
      opts[:dry_run] ->
        info("Dry run: not saved.")

      true ->
        case Learning.save_stats_fit(r) do
          {:ok, saved} ->
            info("Saved as fit ##{saved.id} (inactive): #{saved.version}")
            info("Activate with `mix gorgon.fit --activate #{saved.id}`.")

          {:exists, same} ->
            info("Identical to existing fit ##{same.id} (#{same.version}); nothing saved.")
        end
    end
  end

  defp breeds(opts) do
    r = Learning.refit_breeds()
    s = r.summary

    info(
      "Breed rule from #{length(r.dataset)} labelled horses: #{s.orders} feasible priority orders" <>
        if(r.complete?, do: "", else: " (search stopped early)")
    )

    info("")
    info("Per breed (threshold = switch positions showing D or x; position 1 = checked first):")

    for {breed, b} <-
          Enum.sort_by(s.breeds, fn {_, b} -> {Enum.min(b.positions), elem(b.threshold, 0)} end) do
      {lo, hi} = b.threshold
      t = if lo == hi, do: "exactly #{lo}", else: "#{lo}-#{hi}"

      info(
        "  #{String.pad_trailing(breed, 13)} threshold #{String.pad_trailing(t, 11)} positions #{Enum.join(b.positions, ", ")}"
      )
    end

    info("")
    info("Checked before, in every feasible order:")
    for {a, b} <- s.forced_before, do: info("  #{a} before #{b}")
    if s.forced_before == [], do: info("  (none)")
    info("")

    candidate = %ModelFit{
      kind: "breeds",
      params: %{"orders" => Enum.map(r.orders, fn o -> Enum.map(o, &Tuple.to_list/1) end)}
    }

    orders = Learning.breed_orders(candidate)
    old = Engine.backtest_summary(Engine.backtest())
    new = Engine.backtest_summary(Engine.backtest(breed_orders: orders))

    info(
      "Back-test breed guess: active #{old.guess_right}/#{old.foals}, proposed #{new.guess_right}/#{new.foals}"
    )

    info("")

    if opts[:dry_run] do
      info("Dry run: not saved.")
    else
      case Learning.save_breeds_fit(r) do
        {:ok, saved} ->
          info("Saved as fit ##{saved.id} (inactive): #{saved.version}")
          info("Activate with `mix gorgon.fit --activate #{saved.id}`.")

        {:exists, same} ->
          info("Identical to existing fit ##{same.id} (#{same.version}); nothing saved.")
      end
    end
  end

  defp fmt(x) when x >= 0, do: "+#{x}"
  defp fmt(x), do: "#{x}"

  defp abbrev("temperament"), do: "T"
  defp abbrev("toughness"), do: "To"
  defp abbrev("ruggedness"), do: "R"
  defp abbrev("enthusiasm"), do: "E"
  defp abbrev("friendliness"), do: "F"
  defp abbrev("intelligence"), do: "I"
  defp abbrev("virility"), do: "V"
end
