defmodule Timbre.Effects do
  @moduledoc """
  Applies effects to a stored recording on the server.

  The effects are the Rust crate the browser runs as WebAssembly, built
  natively as the `timbre-fx` command. Running it as a separate process
  rather than linking it into the VM means a fault in native code ends that
  one process and comes back as an error, and it needs no build tooling on
  the Elixir side.

  The original recording is never changed: the result is saved as a new one.
  """

  alias Timbre.Assistant.Tools
  alias Timbre.Recordings
  alias Timbre.Recordings.Recording

  @max_title 120

  @doc "Whether the effects command is installed where the config says."
  def available?, do: File.exists?(binary())

  @doc """
  Apply `steps` to `recording` and save the result as a new recording.

  `steps` has the shape `Timbre.Assistant` returns, so a suggested plan can
  be passed straight in. `opts[:title]` names the new recording; without it
  the original's title is used with "(effects)" added.

  Returns `{:ok, recording}`, `{:error, {:invalid, message}}` when the steps
  are unusable, or `{:error, {:failed, message}}` when the processing itself
  failed.
  """
  def apply_to(%Recording{} = recording, steps, opts \\ []) do
    with {:ok, chain} <- chain(steps),
         {:ok, title} <- title(opts[:title], recording),
         {:ok, wav} <- process(recording.data, chain) do
      case Recordings.create_recording(%{"title" => title, "data" => wav}) do
        {:ok, created} -> {:ok, created}
        {:error, _changeset} -> {:error, {:failed, "the result could not be saved"}}
      end
    end
  end

  @doc """
  Check a list of steps and put it in the order the stages run. The same
  rules as for a model's tool calls apply, because the steps may well have
  come from one: unknown effects and non-numeric values are refused,
  out-of-range numbers are pulled to the nearest bound, and each stage can
  be used once.
  """
  def chain(steps) when is_list(steps) and steps != [] do
    steps
    |> Enum.reduce_while({:ok, %{}}, fn step, {:ok, taken} ->
      with {:ok, checked} <- check_step(step),
           stage = Tools.stage(checked.effect),
           :ok <- stage_free(taken, stage, checked) do
        {:cont, {:ok, Map.put(taken, stage, checked)}}
      else
        {:error, reason} -> {:halt, {:error, {:invalid, reason}}}
      end
    end)
    |> case do
      {:ok, taken} -> {:ok, for(stage <- Tools.stages(), step = taken[stage], do: step)}
      error -> error
    end
  end

  def chain(_steps), do: {:error, {:invalid, "steps must be a list with at least one effect"}}

  defp check_step(%{"effect" => effect, "params" => params}) when is_binary(effect),
    do: Tools.to_step(effect, params)

  defp check_step(_step),
    do: {:error, "each step needs an effect name and its params"}

  defp stage_free(taken, stage, step) do
    case taken[stage] do
      nil -> :ok
      %{effect: other} when other == step.effect -> {:error, "#{other} is listed twice"}
      %{effect: other} -> {:error, "#{other} already uses the #{stage} stage"}
    end
  end

  # Leaves room for the suffix within the title limit.
  defp title(nil, recording),
    do: {:ok, String.slice(recording.title, 0, @max_title - 10) <> " (effects)"}

  defp title(title, _recording) when is_binary(title) do
    trimmed = String.trim(title)

    cond do
      trimmed == "" -> {:error, {:invalid, "title must not be empty"}}
      String.length(trimmed) > @max_title -> {:error, {:invalid, "title is too long"}}
      true -> {:ok, trimmed}
    end
  end

  defp title(_title, _recording), do: {:error, {:invalid, "title must be a string"}}

  @doc "Run a checked chain over WAV bytes. Returns the processed WAV bytes."
  def process(wav, chain) when is_binary(wav) and is_list(chain) do
    if available?() do
      in_scratch_dir(fn dir ->
        input = Path.join(dir, "in.wav")
        output = Path.join(dir, "out.wav")
        File.write!(input, wav)

        case System.cmd(binary(), [input, output | Enum.flat_map(chain, &flags/1)],
               stderr_to_stdout: true
             ) do
          {_, 0} -> {:ok, File.read!(output)}
          {message, _status} -> {:error, {:failed, String.trim(message)}}
        end
      end)
    else
      {:error, {:failed, "effects are not available on this server"}}
    end
  end

  # The command works on files; each run gets a directory of its own, gone
  # again whatever happens inside.
  defp in_scratch_dir(fun) do
    name = "timbre-fx-" <> Base.url_encode64(:crypto.strong_rand_bytes(9), padding: false)
    dir = Path.join(System.tmp_dir!(), name)
    File.mkdir_p!(dir)

    try do
      fun.(dir)
    after
      File.rm_rf(dir)
    end
  end

  defp flags(%{effect: "high_pass", params: %{"cutoff_hz" => hz}}), do: ["--high-pass", "#{hz}"]
  defp flags(%{effect: "low_pass", params: %{"cutoff_hz" => hz}}), do: ["--low-pass", "#{hz}"]

  defp flags(%{effect: "normalize", params: %{"target_peak" => peak}}),
    do: ["--normalize", "#{peak}"]

  defp flags(%{
         effect: "echo",
         params: %{"delay_ms" => delay, "feedback" => feedback, "mix" => mix}
       }),
       do: ["--echo", "#{delay},#{feedback},#{mix}"]

  defp binary, do: Application.fetch_env!(:timbre, __MODULE__)[:binary]
end
