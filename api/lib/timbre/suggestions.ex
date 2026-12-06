defmodule Timbre.Suggestions do
  @moduledoc """
  The log of assistant runs and the ratings people give them.

  A model feature cannot be improved from tests alone: the tests say the
  loop works, the evals say the model handles the requests someone thought
  of, and this log says what people really asked and where the answer let
  them down. A down-rated run is a candidate for the next eval case.
  """
  import Ecto.Query
  require Logger

  alias Timbre.Assistant
  alias Timbre.Recordings.Recording
  alias Timbre.Repo
  alias Timbre.Suggestions.Suggestion

  @doc """
  Store one finished run. `result` and `usage` are what `Assistant.run/2`
  returned. Returns the stored row, or `nil` if it could not be written: the
  log must never be the reason a suggestion fails.
  """
  def record(%Recording{} = recording, instruction, result, usage) do
    attrs =
      Map.merge(usage, %{
        recording_id: recording.id,
        instruction: String.trim(instruction),
        model: Assistant.provider().model()
      })
      |> Map.merge(outcome(result))

    case %Suggestion{} |> Suggestion.run_changeset(attrs) |> Repo.insert() do
      {:ok, suggestion} ->
        suggestion

      {:error, changeset} ->
        Logger.warning("could not log a suggestion: #{inspect(changeset.errors)}")
        nil
    end
  end

  defp outcome({:ok, plan}), do: %{outcome: "ok", plan: plan}
  defp outcome({:error, {:provider, message}}), do: %{outcome: "failed", error: message}

  @doc "One run. Raises if it does not exist."
  def get_suggestion!(id) do
    if Repo.possible_id?(id),
      do: Repo.get!(Suggestion, id),
      else: raise(Ecto.NoResultsError, queryable: Suggestion)
  end

  @doc "Set or change the rating of a run: \"up\" or \"down\"."
  def rate(%Suggestion{} = suggestion, rating) do
    suggestion |> Suggestion.rating_changeset(%{rating: rating}) |> Repo.update()
  end

  @doc "Runs newest first, optionally only those with the given rating."
  def list_suggestions(opts \\ []) do
    Suggestion
    |> filter_rating(opts[:rating])
    |> order_by([s], desc: s.inserted_at, desc: s.id)
    |> limit(^Keyword.get(opts, :limit, 50))
    |> Repo.all()
  end

  defp filter_rating(query, nil), do: query
  defp filter_rating(query, rating), do: where(query, [s], s.rating == ^rating)

  @doc """
  Totals across every run: how many, how many failed, how they were rated,
  and the average cost of one.
  """
  def summary do
    row =
      Repo.one(
        from s in Suggestion,
          select: %{
            runs: count(s.id),
            failed: count(fragment("CASE WHEN ? = 'failed' THEN 1 END", s.outcome)),
            up: count(fragment("CASE WHEN ? = 'up' THEN 1 END", s.rating)),
            down: count(fragment("CASE WHEN ? = 'down' THEN 1 END", s.rating)),
            avg_turns: avg(s.turns),
            avg_tokens: avg(s.prompt_tokens + s.completion_tokens),
            avg_duration_ms: avg(s.duration_ms)
          }
      )

    Map.new(row, fn
      {key, nil} -> {key, 0}
      {key, value} when is_float(value) -> {key, Float.round(value, 1)}
      pair -> pair
    end)
  end
end
