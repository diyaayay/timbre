defmodule Timbre.MCP.Tools do
  @moduledoc """
  The tools Timbre offers to an MCP client, as the protocol describes them:
  a name, what the tool is for, and a JSON Schema for its arguments.

  The descriptions are written for a model deciding which tool to call, so
  each says what comes back and when the tool is the wrong choice.
  """

  @recording_id %{
    type: "integer",
    minimum: 1,
    # The largest id the database can hold.
    maximum: 9_223_372_036_854_775_807,
    description: "The recording's id, as returned by list_recordings."
  }

  @tools [
    %{
      name: "list_recordings",
      title: "List recordings",
      description:
        "List the saved recordings, newest first: id, title, duration, sample rate " <>
          "and whether a transcript exists. Returns no audio and no transcript " <>
          "text; use get_recording for the transcript.",
      inputSchema: %{type: "object", additionalProperties: false},
      annotations: %{readOnlyHint: true, openWorldHint: false}
    },
    %{
      name: "get_recording",
      title: "Get a recording",
      description:
        "Get one recording's details, including its transcript, summary and " <>
          "generated title if it has been transcribed. Returns no audio.",
      inputSchema: %{
        type: "object",
        properties: %{id: @recording_id},
        required: ["id"],
        additionalProperties: false
      },
      annotations: %{readOnlyHint: true, openWorldHint: false}
    },
    %{
      name: "transcribe_recording",
      title: "Transcribe a recording",
      description:
        "Start transcribing a recording with a speech model, followed by a " <>
          "title and a short summary. Runs in the background and returns at " <>
          "once; call get_recording afterwards to read the result. Running it " <>
          "again replaces the earlier transcript.",
      inputSchema: %{
        type: "object",
        properties: %{id: @recording_id},
        required: ["id"],
        additionalProperties: false
      },
      # Sends the audio to an outside model, and overwrites a transcript.
      annotations: %{
        readOnlyHint: false,
        destructiveHint: true,
        idempotentHint: true,
        openWorldHint: true
      }
    },
    %{
      name: "suggest_effects",
      title: "Suggest audio effects",
      description:
        "Turn a plain-language description of a sound (\"cut the hiss and add " <>
          "a light echo\") into settings for Timbre's effects: a high-pass or " <>
          "low-pass filter, an echo and peak normalisation. Returns the " <>
          "settings as a list of steps and changes no audio; pass the steps " <>
          "to apply_effects to hear the result.",
      inputSchema: %{
        type: "object",
        properties: %{
          id: @recording_id,
          instruction: %{
            type: "string",
            minLength: 1,
            maxLength: 500,
            description: "The sound wanted, in plain language."
          }
        },
        required: ["id", "instruction"],
        additionalProperties: false
      },
      annotations: %{readOnlyHint: true, openWorldHint: true}
    },
    %{
      name: "apply_effects",
      title: "Apply audio effects",
      description:
        "Apply effects to a recording and save the result as a new recording; " <>
          "the original is left as it was. Takes steps in the shape " <>
          "suggest_effects returns, so its steps can be passed straight in, or " <>
          "write them by hand: high_pass or low_pass with cutoff_hz (40 to " <>
          "16000), echo with delay_ms (40 to 800), feedback (0 to 0.9) and mix " <>
          "(0 to 1), normalize with target_peak (0.1 to 1). At most one filter, " <>
          "one echo and one normalize; they always run in that order. Returns " <>
          "the new recording's id.",
      inputSchema: %{
        type: "object",
        properties: %{
          id: @recording_id,
          steps: %{
            type: "array",
            minItems: 1,
            maxItems: 3,
            description: "The effects to apply, each with its parameters.",
            items: %{
              type: "object",
              properties: %{
                effect: %{type: "string", enum: ~w(high_pass low_pass echo normalize)},
                params: %{type: "object"}
              },
              required: ["effect", "params"]
            }
          },
          title: %{
            type: "string",
            minLength: 1,
            maxLength: 120,
            description:
              "A title for the new recording. Without one, the original's " <>
                "title is used with \"(effects)\" added."
          }
        },
        required: ["id", "steps"],
        additionalProperties: false
      },
      # Adds a recording; never changes or removes one.
      annotations: %{
        readOnlyHint: false,
        destructiveHint: false,
        idempotentHint: false,
        openWorldHint: false
      }
    }
  ]

  @names Enum.map(@tools, & &1.name)

  @doc "Every tool, in a fixed order, as `tools/list` returns them."
  def list, do: @tools

  @doc "Whether a tool with this name exists."
  def known?(name), do: name in @names

  @doc "One tool's definition. Raises for a name that is not `known?/1`."
  def fetch!(name), do: Enum.find(@tools, &(&1.name == name)) || raise(KeyError, key: name)
end
