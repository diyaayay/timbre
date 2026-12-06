defmodule Timbre.Assistant.GroqTest do
  use ExUnit.Case, async: true

  alias Timbre.Assistant.Groq

  defp call(name, json) do
    %{
      "id" => "call_" <> name,
      "type" => "function",
      "function" => %{"name" => name, "arguments" => json}
    }
  end

  describe "parse_message/1" do
    test "decodes each call's JSON arguments, in order" do
      message = %{
        "content" => nil,
        "tool_calls" => [
          call("low_pass", ~s({"cutoff_hz": 7000})),
          call("normalize", ~s({"target_peak": 0.95}))
        ]
      }

      assert Groq.parse_message(message) ==
               {:ok,
                %{
                  calls: [
                    %{id: "call_low_pass", name: "low_pass", arguments: %{"cutoff_hz" => 7000}},
                    %{
                      id: "call_normalize",
                      name: "normalize",
                      arguments: %{"target_peak" => 0.95}
                    }
                  ],
                  note: nil
                }}
    end

    test "a plain-text answer has no calls and carries the text" do
      assert Groq.parse_message(%{"content" => "  I cannot change the pitch.  "}) ==
               {:ok, %{calls: [], note: "I cannot change the pitch."}}
    end

    test "arguments that are not JSON fail the whole reply" do
      message = %{
        "tool_calls" => [
          call("normalize", ~s({"target_peak": 0.95})),
          call("echo", "{delay_ms: 250")
        ]
      }

      assert Groq.parse_message(message) ==
               {:error, "the model returned arguments that are not JSON"}
    end

    test "a call without a function is malformed" do
      assert Groq.parse_message(%{"tool_calls" => [%{"id" => "call_1"}]}) ==
               {:error, "the model returned a malformed tool call"}
    end
  end

  describe "parse_usage/1" do
    test "reads the token counts" do
      assert Groq.parse_usage(%{
               "prompt_tokens" => 812,
               "completion_tokens" => 41,
               "total_tokens" => 853
             }) == %{prompt_tokens: 812, completion_tokens: 41}
    end

    test "is nil when the counts are missing or not numbers" do
      assert Groq.parse_usage(nil) == nil
      assert Groq.parse_usage(%{"prompt_tokens" => 812}) == nil
      assert Groq.parse_usage(%{"prompt_tokens" => "many", "completion_tokens" => 1}) == nil
    end
  end
end
