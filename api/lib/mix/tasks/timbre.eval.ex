defmodule Mix.Tasks.Timbre.Eval do
  @shortdoc "Run the effect-suggestion evals against the configured model"

  @moduledoc """
  Runs every case in `Timbre.Assistant.Eval` against the configured provider
  and prints what the model set, whether it passed, and how long it took.

      mix timbre.eval
      mix timbre.eval --only hiss --only "three effects"
      mix timbre.eval --delay 5

  Needs `GROQ_API_KEY`. Exits non-zero if any case fails, so it can gate a
  prompt or model change.

  `--delay` is the pause between cases in seconds, 20 by default. A case
  costs several model calls, and the free tier of the provider allows only a
  few of those per minute; without the pause the run measures the rate
  limit instead of the model.
  """
  use Mix.Task

  alias Timbre.Assistant
  alias Timbre.Assistant.Eval
  alias Timbre.Recordings.Recording

  # The model is told only the clip's length and sample rate, so a stand-in
  # recording is enough and the run needs no database.
  @clip %Recording{duration_ms: 12_000, sample_rate: 48_000}
  @attempts 3

  @impl true
  def run(args) do
    {opts, _rest} = OptionParser.parse!(args, strict: [only: :keep, delay: :integer])
    delay_ms = Keyword.get(opts, :delay, 20) * 1000
    only = Keyword.get_values(opts, :only)

    Mix.Task.run("app.config")
    {:ok, _} = Application.ensure_all_started(:req)

    unless Assistant.available?() do
      Mix.raise("no model is configured: set GROQ_API_KEY")
    end

    cases = Enum.filter(Eval.cases(), &(only == [] or &1.name in only))
    if cases == [], do: Mix.raise("no case matches #{inspect(only)}")

    results =
      cases
      |> Enum.with_index()
      |> Enum.map(fn {eval_case, index} ->
        if index > 0, do: Process.sleep(delay_ms)
        result = run_case(eval_case, delay_ms, @attempts)
        report(eval_case, result)
        result
      end)

    passed = Enum.count(results, &match?({:pass, _, _}, &1))
    Mix.shell().info("\n#{passed}/#{length(results)} passed")
    if passed < length(results), do: exit({:shutdown, 1})
  end

  # A provider error is not a verdict on the model, so the case is tried
  # again after the pause before it is counted as an error.
  defp run_case(eval_case, delay_ms, attempts_left) do
    started = System.monotonic_time(:millisecond)

    case Assistant.suggest_effects(@clip, eval_case.instruction) do
      {:ok, plan} ->
        elapsed = System.monotonic_time(:millisecond) - started

        case Eval.grade(eval_case, plan) do
          :pass -> {:pass, plan, elapsed}
          {:fail, reasons} -> {:fail, plan, reasons}
        end

      {:error, {_kind, _reason}} when attempts_left > 1 ->
        Process.sleep(delay_ms)
        run_case(eval_case, delay_ms, attempts_left - 1)

      {:error, {_kind, reason}} ->
        {:error, reason}
    end
  end

  defp report(eval_case, {:pass, plan, elapsed}) do
    line("PASS", eval_case, "#{describe(plan)}  (#{Float.round(elapsed / 1000, 1)} s)")
  end

  defp report(eval_case, {:fail, plan, reasons}) do
    line("FAIL", eval_case, describe(plan))
    for reason <- reasons, do: Mix.shell().info("        #{reason}")
  end

  defp report(eval_case, {:error, reason}) do
    line("ERROR", eval_case, reason)
  end

  defp line(verdict, eval_case, detail) do
    Mix.shell().info(
      String.pad_trailing(verdict, 6) <> String.pad_trailing(eval_case.name, 22) <> detail
    )
  end

  defp describe(%{steps: []}), do: "no effect"

  defp describe(%{steps: steps}) do
    Enum.map_join(steps, ", ", fn step ->
      values = Enum.map_join(step.params, " ", fn {name, value} -> "#{name}=#{value}" end)
      "#{step.effect}(#{values})"
    end)
  end
end
