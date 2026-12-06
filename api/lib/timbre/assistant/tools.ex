defmodule Timbre.Assistant.Tools do
  @moduledoc """
  The audio effects a model may ask for, described as function tools, and the
  check that turns one tool call into a step the browser can run.

  The effects themselves run in the browser (Rust compiled to WebAssembly),
  so nothing here touches audio. This module is the contract: which tools
  exist, what each parameter means, and the range it must fall in. The ranges
  match the sliders in the effects panel, so anything a model can ask for a
  person could have set by hand.
  """

  # {parameter, type, min, max, description}
  @tools [
    %{
      name: "high_pass",
      description:
        "Remove low-frequency content below the cutoff: rumble, hum, handling noise, " <>
          "wind. Speech stays intact with a cutoff of 80 to 120 Hz. " <>
          "Only one of high_pass and low_pass can be used on a clip.",
      params: [
        {"cutoff_hz", :integer, 40, 16_000, "Cutoff frequency in Hz."}
      ]
    },
    %{
      name: "low_pass",
      description:
        "Remove high-frequency content above the cutoff: hiss, harsh sibilance. " <>
          "A cutoff of 6000 to 9000 Hz tames hiss without muffling speech; lower " <>
          "values sound muffled, like a phone line or a voice through a wall. " <>
          "Only one of high_pass and low_pass can be used on a clip.",
      params: [
        {"cutoff_hz", :integer, 40, 16_000, "Cutoff frequency in Hz."}
      ]
    },
    %{
      name: "echo",
      description:
        "Add repeating echoes. Short delays (60 to 120 ms) with low feedback sound " <>
          "like a small room; long delays (300 ms and up) are distinct repeats.",
      params: [
        {"delay_ms", :integer, 40, 800, "Gap between repeats in milliseconds."},
        {"feedback", :float, 0.0, 0.9,
         "How much of each repeat feeds the next. 0 is a single repeat; 0.9 rings for a long time."},
        {"mix", :float, 0.0, 1.0,
         "Balance between the original and the echoes. 0 is the original only; 0.3 is subtle; 1 is echoes only."}
      ]
    },
    %{
      name: "normalize",
      description:
        "Scale the whole clip so its loudest sample reaches the target peak. " <>
          "Makes a quiet recording louder without changing its character. Runs last. " <>
          "Use it only when the user asks for a change in level; it is not a " <>
          "finishing step to add after other effects.",
      params: [
        {"target_peak", :float, 0.1, 1.0,
         "Peak level as a fraction of full scale. 0.95 is a good default."}
      ]
    }
  ]

  # The effect chain has one filter, one echo and one normalize stage, and
  # always runs them in this order.
  @stages %{
    "high_pass" => :filter,
    "low_pass" => :filter,
    "echo" => :echo,
    "normalize" => :normalize
  }

  @doc "The stages of the effect chain, in the order they run."
  def stages, do: [:filter, :echo, :normalize]

  @doc "The stage an effect occupies. Two effects with one stage cannot be combined."
  def stage(effect), do: Map.fetch!(@stages, effect)

  @doc "The tools in the OpenAI function-calling format."
  def specs do
    for tool <- @tools do
      %{
        type: "function",
        function: %{
          name: tool.name,
          description: tool.description,
          parameters: %{
            type: "object",
            properties:
              Map.new(tool.params, fn {name, type, min, max, description} ->
                {name,
                 %{
                   type: json_type(type),
                   minimum: min,
                   maximum: max,
                   description: description
                 }}
              end),
            required: Enum.map(tool.params, &elem(&1, 0)),
            additionalProperties: false
          }
        }
      }
    end
  end

  @doc """
  Check one tool call and turn it into a step.

  The arguments come from a model, so they are treated like any other
  untrusted input. An unknown tool, a missing parameter or a value that is
  not a number is an error. A number outside the range is pulled to the
  nearest bound instead: "as much echo as possible" should give the most the
  effect allows, not a failure.
  """
  def to_step(name, args) when is_binary(name) and is_map(args) do
    case Enum.find(@tools, &(&1.name == name)) do
      nil ->
        {:error, "unknown effect #{inspect(name)}"}

      tool ->
        with {:ok, params} <- cast_params(tool, args) do
          {:ok, %{effect: name, params: params}}
        end
    end
  end

  def to_step(name, _args), do: {:error, "malformed call to #{inspect(name)}"}

  defp cast_params(tool, args) do
    Enum.reduce_while(tool.params, {:ok, %{}}, fn {name, type, min, max, _}, {:ok, acc} ->
      case cast(Map.get(args, name), type, min, max) do
        {:ok, value} -> {:cont, {:ok, Map.put(acc, name, value)}}
        :error -> {:halt, {:error, "#{tool.name} needs a number for #{name}"}}
      end
    end)
  end

  defp cast(value, :integer, min, max) when is_number(value),
    do: {:ok, value |> round() |> clamp(min, max)}

  defp cast(value, :float, min, max) when is_number(value),
    do: {:ok, (value / 1) |> clamp(min, max) |> Float.round(2)}

  defp cast(_value, _type, _min, _max), do: :error

  defp clamp(value, min, max), do: value |> max(min) |> min(max)

  defp json_type(:integer), do: "integer"
  defp json_type(:float), do: "number"
end
