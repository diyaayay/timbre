defmodule Timbre.EffectsTest do
  use Timbre.DataCase, async: false

  import Timbre.WavFixtures
  alias Timbre.Effects
  alias Timbre.Recordings

  setup do
    unless Effects.available?() do
      flunk("timbre-fx is not built; run `just build-fx` first")
    end

    {:ok, recording} =
      Recordings.create_recording(%{"title" => "take", "data" => one_second_wav()})

    {:ok, recording: recording}
  end

  defp step(effect, params), do: %{"effect" => effect, "params" => params}

  # 16-bit samples after the 44-byte header.
  defp samples(<<_header::binary-44, data::binary>>),
    do: for(<<s::little-signed-16 <- data>>, do: s)

  defp peak(wav), do: wav |> samples() |> Enum.map(&abs/1) |> Enum.max()

  # A steady tone at about a tenth of full scale.
  defp quiet_tone do
    data =
      for n <- 0..(48_000 - 1), into: <<>> do
        <<round(3000 * :math.sin(2 * :math.pi() * 440 * n / 48_000))::little-signed-16>>
      end

    size = byte_size(data)

    <<"RIFF", 36 + size::little-32, "WAVE", "fmt ", 16::little-32, 1::little-16, 1::little-16,
      48_000::little-32, 96_000::little-32, 2::little-16, 16::little-16, "data", size::little-32,
      data::binary>>
  end

  describe "apply_to/3" do
    test "saves the result as a new recording and leaves the original alone" do
      {:ok, tone} = Recordings.create_recording(%{"title" => "tone", "data" => quiet_tone()})

      assert {:ok, created} = Effects.apply_to(tone, [step("normalize", %{"target_peak" => 0.9})])

      assert created.id != tone.id
      assert created.title == "tone (effects)"
      assert created.sample_rate == tone.sample_rate
      assert created.duration_ms == tone.duration_ms

      # Normalised to 0.9 of full scale; the original is still quiet.
      assert_in_delta peak(created.data), 0.9 * 32_767, 40
      assert Recordings.get_recording!(tone.id).data == tone.data
      assert peak(tone.data) == 3000
    end

    test "runs the stages in their fixed order whatever order they are listed in" do
      {:ok, tone} = Recordings.create_recording(%{"title" => "tone", "data" => quiet_tone()})

      steps = [
        step("normalize", %{"target_peak" => 0.5}),
        step("echo", %{"delay_ms" => 100, "feedback" => 0.5, "mix" => 0.5}),
        step("low_pass", %{"cutoff_hz" => 2000})
      ]

      assert {:ok, created} = Effects.apply_to(tone, steps)
      # Normalize ran last, so the peak is its target despite the echo.
      assert_in_delta peak(created.data), 0.5 * 32_767, 40
    end

    test "takes a title, and numbers a title that is taken", %{recording: rec} do
      steps = [step("normalize", %{"target_peak" => 0.9})]

      assert {:ok, %{title: "bright"}} = Effects.apply_to(rec, steps, title: "  bright ")
      assert {:ok, %{title: "bright 2"}} = Effects.apply_to(rec, steps, title: "bright")
      assert {:ok, %{title: "take (effects)"}} = Effects.apply_to(rec, steps)
      assert {:ok, %{title: "take (effects) 2"}} = Effects.apply_to(rec, steps)
    end

    test "refuses an unusable title without processing anything", %{recording: rec} do
      steps = [step("normalize", %{"target_peak" => 0.9})]

      assert Effects.apply_to(rec, steps, title: "   ") ==
               {:error, {:invalid, "title must not be empty"}}

      assert Effects.apply_to(rec, steps, title: 5) ==
               {:error, {:invalid, "title must be a string"}}

      assert Effects.apply_to(rec, steps, title: String.duplicate("a", 121)) ==
               {:error, {:invalid, "title is too long"}}

      assert length(Recordings.list_recordings()) == 1
    end

    test "refuses unusable steps without saving anything", %{recording: rec} do
      assert {:error, {:invalid, _}} = Effects.apply_to(rec, [])
      assert {:error, {:invalid, _}} = Effects.apply_to(rec, [step("reverb", %{})])
      assert length(Recordings.list_recordings()) == 1
    end
  end

  describe "chain/1" do
    test "puts valid steps in run order" do
      assert {:ok, chain} =
               Effects.chain([
                 step("normalize", %{"target_peak" => 0.95}),
                 step("high_pass", %{"cutoff_hz" => 100})
               ])

      assert Enum.map(chain, & &1.effect) == ["high_pass", "normalize"]
    end

    test "pulls out-of-range values to the nearest bound" do
      assert {:ok, [%{params: %{"cutoff_hz" => 16_000}}]} =
               Effects.chain([step("low_pass", %{"cutoff_hz" => 99_999})])
    end

    test "refuses anything that is not a non-empty list of steps" do
      for bad <- [[], nil, "low_pass", %{}] do
        assert Effects.chain(bad) ==
                 {:error, {:invalid, "steps must be a list with at least one effect"}}
      end

      for bad <- [
            ["low_pass"],
            [%{"effect" => "low_pass"}],
            [%{"params" => %{}}],
            [%{"effect" => 5, "params" => %{}}]
          ] do
        assert Effects.chain(bad) ==
                 {:error, {:invalid, "each step needs an effect name and its params"}}
      end
    end

    test "refuses an unknown effect and a bad value" do
      assert Effects.chain([step("delete_recording", %{})]) ==
               {:error, {:invalid, ~s(unknown effect "delete_recording")}}

      assert Effects.chain([step("low_pass", %{"cutoff_hz" => "bright"})]) ==
               {:error, {:invalid, "low_pass needs a number for cutoff_hz"}}

      assert Effects.chain([step("normalize", [0.9])]) ==
               {:error, {:invalid, ~s(malformed call to "normalize")}}
    end

    test "refuses two effects for one stage, and one effect twice" do
      assert Effects.chain([
               step("high_pass", %{"cutoff_hz" => 100}),
               step("low_pass", %{"cutoff_hz" => 8000})
             ]) == {:error, {:invalid, "high_pass already uses the filter stage"}}

      assert Effects.chain([
               step("normalize", %{"target_peak" => 0.9}),
               step("normalize", %{"target_peak" => 0.5})
             ]) == {:error, {:invalid, "normalize is listed twice"}}
    end
  end

  describe "process/2" do
    test "returns a WAV of the same length and rate" do
      {:ok, chain} = Effects.chain([step("low_pass", %{"cutoff_hz" => 1000})])
      input = quiet_tone()

      assert {:ok, <<"RIFF", _::binary>> = output} = Effects.process(input, chain)
      assert byte_size(output) == byte_size(input)
    end

    test "reports why the command refused its input" do
      {:ok, chain} = Effects.chain([step("normalize", %{"target_peak" => 0.9})])

      assert Effects.process("not audio", chain) ==
               {:error, {:failed, "timbre-fx: not a RIFF/WAVE file"}}
    end

    test "leaves no files behind" do
      {:ok, chain} = Effects.chain([step("normalize", %{"target_peak" => 0.9})])
      before = Path.wildcard(Path.join(System.tmp_dir!(), "timbre-fx-*"))

      Effects.process(quiet_tone(), chain)
      Effects.process("not audio", chain)

      assert Path.wildcard(Path.join(System.tmp_dir!(), "timbre-fx-*")) == before
    end

    test "says so when the command is not installed" do
      original = Application.fetch_env!(:timbre, Effects)
      Application.put_env(:timbre, Effects, binary: "/nonexistent/timbre-fx")
      on_exit(fn -> Application.put_env(:timbre, Effects, original) end)

      refute Effects.available?()

      assert Effects.process(quiet_tone(), []) ==
               {:error, {:failed, "effects are not available on this server"}}
    end
  end
end
