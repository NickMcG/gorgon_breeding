defmodule Gorgon.Overlay.Watcher do
  @moduledoc """
  Watches the game's Reports and Screenshots folders (macOS FSEvents via
  `file_system`) and imports what arrives, so nothing needs a mix task:

    * `Genes_*.txt`: that file's genome import (a `Genes_WildHorse.txt` is
      then archived, as `mix gorgon.import --archive-wild` does), then the
      parentage check and the saved-prediction check;
    * `Gorgon-*.png`: the screenshot import in review mode (nothing moved to
      the Trash and no stats written until kept in the inbox).

  A file counts as arrived once its size has not changed for #{1} s. At start
  it catches up on files that arrived while the app was closed. The folder
  rules are those of the importers: Reports is only read (apart from the
  wild-horse archive), and screenshots are only moved to the Trash from the
  inbox. Import messages are kept (`log/0`) for the inbox page.
  """
  use GenServer

  require Logger

  alias Gorgon.Importer.{Exports, ParentageCheck, Report, Screenshots}
  alias Gorgon.Overlay

  @settle 1_000
  @log_size 30
  @screenshot_re ~r/^Gorgon-.*Z\.png$/

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Recent import messages, newest first: `[%{at, level, msg}]`."
  def log do
    if Process.whereis(__MODULE__), do: GenServer.call(__MODULE__, :log), else: []
  end

  @doc "Clears the import log."
  def clear_log, do: GenServer.cast(__MODULE__, :clear_log)

  @impl true
  def init(opts) do
    reports = opts[:reports_dir] || Application.get_env(:gorgon, :reports_dir)
    shots = opts[:screenshots_dir] || Application.get_env(:gorgon, :screenshots_dir)
    dirs = Enum.filter([reports, shots], &(is_binary(&1) and File.dir?(&1)))

    watcher =
      case dirs do
        [] ->
          nil

        _ ->
          {:ok, pid} = FileSystem.start_link(dirs: dirs)
          FileSystem.subscribe(pid)
          pid
      end

    Process.send_after(self(), :catch_up, 2_000)

    {:ok,
     %{
       reports: reports,
       screenshots: shots,
       archive: Application.get_env(:gorgon, :wild_archive_dir),
       watcher: watcher,
       pending: %{},
       log: []
     }}
  end

  @impl true
  def handle_call(:log, _from, state), do: {:reply, state.log, state}

  @impl true
  def handle_cast(:clear_log, state) do
    Overlay.broadcast(:inbox)
    {:noreply, %{state | log: []}}
  end

  @impl true
  def handle_info({:file_event, _pid, {path, _events}}, state) do
    name = Path.basename(path)
    dir = Path.dirname(path)

    kind =
      cond do
        same_dir?(dir, state.reports) and String.starts_with?(name, "Genes_") and
            String.ends_with?(name, ".txt") ->
          :genes

        same_dir?(dir, state.screenshots) and name =~ @screenshot_re ->
          :screenshot

        true ->
          nil
      end

    {:noreply, if(kind, do: watch(state, path, kind), else: state)}
  end

  def handle_info({:file_event, _pid, :stop}, state), do: {:noreply, state}

  # Arrived once the size is unchanged since the last look.
  def handle_info({:settle, path}, state) do
    case {Map.get(state.pending, path), size(path)} do
      {nil, _} ->
        {:noreply, state}

      {_, nil} ->
        {:noreply, %{state | pending: Map.delete(state.pending, path)}}

      {{kind, last}, now} when last == now ->
        state = %{state | pending: Map.delete(state.pending, path)}
        {:noreply, process(state, kind, path)}

      {{kind, _}, now} ->
        Process.send_after(self(), {:settle, path}, @settle)
        {:noreply, put_in(state.pending[path], {kind, now})}
    end
  end

  def handle_info(:catch_up, state) do
    state =
      if is_binary(state.reports) and File.dir?(state.reports) do
        report =
          Exports.import_dir(state.reports, [archive_dir: state.archive], Report.new())
          |> ParentageCheck.run()
          |> Gorgon.Engine.validate_predictions()

        record(state, report, "catch-up of #{state.reports |> Path.basename()}")
      else
        state
      end

    {:noreply, process(state, :screenshot, nil)}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp watch(state, path, kind) do
    if Map.has_key?(state.pending, path) do
      state
    else
      Process.send_after(self(), {:settle, path}, @settle)
      put_in(state.pending[path], {kind, size(path)})
    end
  end

  defp process(state, :genes, path) do
    report =
      Exports.import_file(path, [archive_dir: state.archive], Report.new())
      |> ParentageCheck.run()
      |> Gorgon.Engine.validate_predictions()

    state = record(state, report, Path.basename(path))
    Overlay.broadcast(:genomes)
    state
  end

  # Screenshots go as a batch (the reference horse's shot in the same batch
  # sets the scale), so one event or many give one import of all new files.
  defp process(state, :screenshot, _path) do
    if is_binary(state.screenshots) and File.dir?(state.screenshots) do
      report = Screenshots.import_dir(review: true, dir: state.screenshots)
      state = record(state, report, "screenshots")
      Overlay.broadcast(:inbox)
      state
    else
      state
    end
  rescue
    e ->
      Logger.error("screenshot import failed: #{Exception.message(e)}")
      add_log(state, :error, "screenshot import failed: #{Exception.message(e)}")
  end

  # Errors and warnings go to the log, plus a one-line summary when anything
  # was imported.
  defp record(state, report, source) do
    interesting =
      report.counts
      |> Map.drop([
        :skipped_duplicates,
        :screenshots_seen_before,
        :parentage_checked,
        :parents_confirmed
      ])
      |> Enum.reject(fn {_, n} -> n == 0 end)

    state =
      Enum.reduce(Report.messages(report), state, fn
        {level, msg}, st when level in [:error, :warn] -> add_log(st, level, msg)
        _, st -> st
      end)

    if interesting == [] do
      state
    else
      summary = Enum.map_join(Enum.sort(interesting), ", ", fn {k, v} -> "#{k} #{v}" end)
      add_log(state, :info, "#{source}: #{summary}")
    end
  end

  defp add_log(state, level, msg) do
    Logger.log(if(level == :warn, do: :warning, else: level), "watcher: " <> msg)
    entry = %{at: Overlay.now(), level: level, msg: msg}
    %{state | log: Enum.take([entry | state.log], @log_size)}
  end

  defp size(path) do
    case File.stat(path) do
      {:ok, %{type: :regular, size: s}} -> s
      _ -> nil
    end
  end

  # FSEvents reports resolved paths (/private/var vs /var etc.).
  defp same_dir?(_dir, nil), do: false

  defp same_dir?(dir, watched),
    do: Path.expand(dir) == Path.expand(watched) or real(dir) == real(watched)

  defp real(path) do
    case :file.read_link_all(String.to_charlist(path)) do
      {:ok, target} -> Path.expand(to_string(target))
      _ -> Path.expand(path)
    end
  end
end
