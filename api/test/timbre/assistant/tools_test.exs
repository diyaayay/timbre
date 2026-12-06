defmodule Timbre.Assistant.ToolsTest do
  use ExUnit.Case, async: true

  alias Timbre.Assistant.Tools

  describe "specs/0" do
    test "describes every effect as a function tool with required, bounded parameters" do
      specs = Tools.specs()
      assert Enum.map(specs, & &1.function.name) == ~w(high_pass low_pass echo normalize)

      for %{type: "function", function: f} <- specs do
        assert f.description != ""
        assert f.parameters.type == "object"
        assert f.parameters.additionalProperties == false
        assert Enum.sort(f.parameters.required) == Enum.sort(Map.keys(f.parameters.properties))

        for {_name, prop} <- f.parameters.properties do
          assert prop.type in ["integer", "number"]
          assert prop.minimum < prop.maximum
        end
      end
    end

    test "encodes to JSON, which is how it is sent" do
      assert {:ok, _} = Jason.encode(Tools.specs())
    end
  end

  describe "to_step/2" do
    test "accepts a valid call" do
      assert Tools.to_step("low_pass", %{"cutoff_hz" => 7000}) ==
               {:ok, %{effect: "low_pass", params: %{"cutoff_hz" => 7000}}}

      assert Tools.to_step("echo", %{"delay_ms" => 250, "feedback" => 0.4, "mix" => 0.3}) ==
               {:ok,
                %{effect: "echo", params: %{"delay_ms" => 250, "feedback" => 0.4, "mix" => 0.3}}}
    end

    test "pulls out-of-range numbers to the nearest bound" do
      assert {:ok, %{params: %{"cutoff_hz" => 16_000}}} =
               Tools.to_step("low_pass", %{"cutoff_hz" => 48_000})

      assert {:ok, %{params: %{"cutoff_hz" => 40}}} =
               Tools.to_step("high_pass", %{"cutoff_hz" => -5})

      assert {:ok, %{params: %{"feedback" => 0.9, "mix" => +0.0, "delay_ms" => 800}}} =
               Tools.to_step("echo", %{"delay_ms" => 5000, "feedback" => 3, "mix" => -1})
    end

    test "rounds to the precision the effect uses" do
      assert {:ok, %{params: %{"cutoff_hz" => 121}}} =
               Tools.to_step("high_pass", %{"cutoff_hz" => 120.6})

      assert {:ok, %{params: %{"target_peak" => 0.33}}} =
               Tools.to_step("normalize", %{"target_peak" => 0.3349})
    end

    test "ignores parameters the effect does not have" do
      assert Tools.to_step("normalize", %{"target_peak" => 0.9, "loudness" => "max"}) ==
               {:ok, %{effect: "normalize", params: %{"target_peak" => 0.9}}}
    end

    test "rejects an unknown effect" do
      assert Tools.to_step("delete_recording", %{}) ==
               {:error, ~s(unknown effect "delete_recording")}
    end

    test "rejects a missing or non-numeric parameter" do
      assert Tools.to_step("echo", %{"delay_ms" => 200, "feedback" => 0.2}) ==
               {:error, "echo needs a number for mix"}

      assert Tools.to_step("low_pass", %{"cutoff_hz" => "8000"}) ==
               {:error, "low_pass needs a number for cutoff_hz"}

      assert Tools.to_step("low_pass", %{"cutoff_hz" => nil}) ==
               {:error, "low_pass needs a number for cutoff_hz"}
    end

    test "rejects arguments that are not an object" do
      assert Tools.to_step("normalize", "0.9") == {:error, ~s(malformed call to "normalize")}
    end
  end
end
