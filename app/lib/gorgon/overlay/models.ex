defmodule Gorgon.Overlay.Models do
  @moduledoc """
  The Model page: the active stat and breed fits beside a refit on the
  current data (`Gorgon.Learning`), computed on demand (about 0.7 s).
  Activation is Nick's decision: nothing here activates a fit except
  `activate_refit/1` and `activate/1`, called from his button press.
  """

  alias Gorgon.{Learning, Overlay}

  @stats ~w(temperament toughness ruggedness enthusiasm friendliness intelligence virility)

  def stats, do: @stats

  @doc """
  `%{stats: ..., breeds: ..., pending: [fit]}`.

  `stats`: `%{active, active_error_now, proposed: %{variant, horses, values,
  error, loo_error, by_stat, params}, new_horses, same_as_active, saved
  (an existing fit with the proposed parameters, or nil), weights: [{stat,
  active, proposed}], bases: [{breed, [{stat, active, proposed}]}]}`.

  `breeds`: `%{active, orders, labelled, same_as_active}`.
  """
  def review do
    r = Learning.refit_stats()
    %{fit: fit, loo: loo} = r.proposed
    active = r.active
    fits = Learning.list_fits()
    saved = Enum.find(fits, &(&1.kind == "stats" and &1.params == fit.params))

    b = Learning.refit_breeds()
    breed_params = breed_params(b.orders)

    %{
      stats: %{
        active: active,
        active_error_now: r.active_error_now,
        proposed: %{
          variant: fit.variant,
          horses: fit.horses,
          values: fit.values,
          error: fit.error,
          loo_error: loo.error,
          by_stat: loo.by_stat,
          params: fit.params
        },
        new_horses: fit.horses - ((active && active.sample_size) || 0),
        same_as_active: active != nil and active.params == fit.params,
        saved: saved,
        weights:
          for(s <- @stats, do: {s, weight(active && active.params, s), weight(fit.params, s)}),
        bases: bases(active && active.params, fit.params)
      },
      breeds: %{
        active: b.active,
        orders: length(b.orders),
        labelled: length(b.dataset),
        same_as_active: b.active != nil and b.active.params["orders"] == breed_params["orders"]
      },
      pending: Learning.pending_fits()
    }
  end

  @doc "True when a refit on the current data differs from the active stat fit."
  def refit_ready?(%{stats: s}), do: not s.same_as_active

  @doc """
  Saves the refit (if not saved already) and makes it active. `kind` is
  "stats" or "breeds". Returns `{:ok, fit}` or `{:error, reason}`.
  """
  def activate_refit("stats") do
    r = Learning.refit_stats()

    case Learning.save_stats_fit(r) do
      {:ok, fit} -> activate(fit.id)
      {:exists, fit} -> activate(fit.id)
      {:error, e} -> {:error, e}
    end
  end

  def activate_refit("breeds") do
    case Learning.save_breeds_fit(Learning.refit_breeds()) do
      {:ok, fit} -> activate(fit.id)
      {:exists, fit} -> activate(fit.id)
      {:error, e} -> {:error, e}
    end
  end

  @doc "Activates a saved fit by id; pages and the plan recompute."
  def activate(id) do
    case Learning.activate(id) do
      {:ok, fit} ->
        Overlay.broadcast(:model)
        {:ok, fit}

      e ->
        e
    end
  end

  # Points per gene for a stat: {positive, negative}.
  defp weight(nil, _), do: nil

  defp weight(%{"weights" => %{"by_stat" => by}}, s),
    do: by[s] && {by[s]["positive"], by[s]["negative"]}

  defp weight(%{"weights" => %{"positive" => p, "negative" => n}}, _), do: {p, n}
  defp weight(_, _), do: nil

  defp bases(active, proposed) do
    old = (active && active["bases"]) || %{}

    for {breed, b} <- Enum.sort(proposed["bases"]) do
      {breed, for(s <- @stats, Map.has_key?(b, s), do: {s, get_in(old, [breed, s]), b[s]})}
    end
  end

  defp breed_params(orders),
    do: %{
      "orders" => Enum.map(orders, fn o -> Enum.map(o, fn {b, lo, hi} -> [b, lo, hi] end) end)
    }
end
