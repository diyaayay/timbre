defmodule Timbre.Assistant.EvalTest do
  use ExUnit.Case, async: true

  alias Timbre.Assistant.{Eval, Tools}

  defp plan(steps), do: %{steps: steps, skipped: [], note: nil}
  defp low_pass(hz), do: %{effect: "low_pass", params: %{"cutoff_hz" => hz}}
  defp normalize(peak), do: %{effect: "normalize", params: %{"target_peak" => peak}}

  defp echo(delay, feedback, mix),
    do: %{effect: "echo", params: %{"delay_ms" => delay, "feedback" => feedback, "mix" => mix}}

  describe "cases/0" do
    test "every case is well formed and only names real effects and parameters" do
      specs = Map.new(Tools.specs(), &{&1.function.name, &1.function.parameters.properties})
      names = Enum.map(Eval.cases(), & &1.name)
      assert names == Enum.uniq(names)

      for eval_case <- Eval.cases() do
        assert String.trim(eval_case.instruction) != ""

        for effect <- Map.get(eval_case, :allow, []) do
          assert Map.has_key?(specs, to_string(effect))
        end

        for {effect, ranges} <- eval_case.expect, {param, {min, max}} <- ranges do
          spec = specs[to_string(effect)][to_string(param)]
          assert spec, "#{eval_case.name}: #{effect} has no parameter #{param}"
          assert min <= max
          # A range outside what the tool accepts could never be met.
          assert min >= spec.minimum and max <= spec.maximum
        end
      end
    end
  end

  describe "grade/2" do
    @three %{
      name: "three effects",
      instruction: "…",
      expect: [
        low_pass: [cutoff_hz: {4000, 10_000}],
        echo: [mix: {0.05, 0.4}],
        normalize: [target_peak: {0.8, 1.0}]
      ]
    }

    test "passes when every expected effect is set within range" do
      steps = [low_pass(7000), echo(100, 0.2, 0.3), normalize(0.95)]
      assert Eval.grade(@three, plan(steps)) == :pass
    end

    test "range bounds are inclusive" do
      steps = [low_pass(4000), echo(100, 0.2, 0.4), normalize(1.0)]
      assert Eval.grade(@three, plan(steps)) == :pass
    end

    test "reports an expected effect that is missing" do
      assert Eval.grade(@three, plan([low_pass(7000), normalize(0.95)])) ==
               {:fail, ["echo was not set"]}
    end

    test "reports a parameter outside its range" do
      steps = [low_pass(2000), echo(100, 0.2, 0.9), normalize(0.95)]

      assert Eval.grade(@three, plan(steps)) ==
               {:fail,
                [
                  "low_pass cutoff_hz is 2000, expected 4000 to 10000",
                  "echo mix is 0.9, expected 0.05 to 0.4"
                ]}
    end

    test "reports an effect nobody asked for" do
      eval_case = %{name: "louder", instruction: "…", expect: [normalize: []]}

      assert Eval.grade(eval_case, plan([low_pass(7000), normalize(0.95)])) ==
               {:fail, ["low_pass was not asked for"]}
    end

    test "a case that expects nothing passes only on an empty plan" do
      eval_case = %{name: "unsupported", instruction: "…", expect: []}
      assert Eval.grade(eval_case, plan([])) == :pass

      assert Eval.grade(eval_case, plan([normalize(0.9)])) ==
               {:fail, ["normalize was not asked for"]}
    end

    test "allowed effects may be set or left out" do
      eval_case = %{
        name: "conflict",
        instruction: "…",
        expect: [],
        allow: [:high_pass, :low_pass]
      }

      assert Eval.grade(eval_case, plan([])) == :pass
      assert Eval.grade(eval_case, plan([low_pass(8000)])) == :pass

      assert Eval.grade(eval_case, plan([echo(100, 0.2, 0.3)])) ==
               {:fail, ["echo was not asked for"]}
    end
  end
end
