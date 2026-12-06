defmodule Mix.Tasks.Timbre.Suggestions do
  @shortdoc "Show logged effect suggestions and how they were rated"

  @moduledoc """
  Prints the totals for every logged run of the effects assistant, then the
  most recent runs: what was asked, what the model set, what it cost and how
  it was rated.

      mix timbre.suggestions
      mix timbre.suggestions --rating down
      mix timbre.suggestions --limit 100

  `--rating down` is the list to read before changing the prompt or a tool
  description: each row is a request the model handled badly, and a
  candidate for a new case in `Timbre.Assistant.Eval`.
  """
  use Mix.Task

  alias Timbre.Suggestions

  @impl true
  def run(args) do
    {opts, _rest} = OptionParser.parse!(args, strict: [rating: :string, limit: :integer])

    if opts[:rating] not in [nil, "up", "down"], do: Mix.raise("--rating must be up or down")

    # The report is the output; the queries behind it are not.
    Logger.configure(level: :warning)
    Mix.Task.run("app.start")

    rows = Suggestions.list_suggestions(Keyword.take(opts, [:rating, :limit]))
    Mix.shell().info(render(Suggestions.summary(), rows))
  end

  @doc "The report as text."
  def render(summary, rows) do
    Enum.join([totals(summary), "" | Enum.map(rows, &row/1)], "\n")
  end

  defp totals(%{runs: 0}), do: "no runs logged"

  defp totals(s) do
    "#{s.runs} runs, #{s.failed} failed; rated #{s.up} up, #{s.down} down; " <>
      "average #{s.avg_turns} turns, #{round(s.avg_tokens)} tokens, " <>
      "#{Float.round(s.avg_duration_ms / 1000, 1)} s"
  end

  defp row(s) do
    tokens = s.prompt_tokens + s.completion_tokens

    "##{s.id} [#{s.rating || "unrated"}] #{inspect(s.instruction)}\n" <>
      "    #{answer(s)}\n" <>
      "    #{s.turns} turns, #{tokens} tokens, #{s.duration_ms} ms, #{s.model}"
  end

  defp answer(%{outcome: "failed", error: error}), do: "failed: #{error}"

  defp answer(%{plan: plan}) do
    case plan["steps"] do
      [] ->
        "no effect" <> if(plan["note"], do: ": " <> plan["note"], else: "")

      steps ->
        Enum.map_join(steps, "; ", fn %{"effect" => effect, "params" => params} ->
          effect <> " " <> Enum.map_join(params, ", ", fn {k, v} -> "#{k}=#{v}" end)
        end)
    end
  end
end
