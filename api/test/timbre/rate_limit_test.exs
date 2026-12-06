defmodule Timbre.RateLimitTest do
  # The sweep test clears rows by expiry, whoever wrote them.
  use ExUnit.Case, async: false

  alias Timbre.RateLimit

  # Each test counts against its own key, so they cannot see each other.
  defp key, do: {:test, make_ref()}

  test "allows up to the limit, then refuses with the time left in the window" do
    key = key()
    now = 600_000

    assert RateLimit.hit(key, 2, 60_000, now) == :ok
    assert RateLimit.hit(key, 2, 60_000, now + 1_000) == :ok
    assert RateLimit.hit(key, 2, 60_000, now + 15_000) == {:error, 45}
  end

  test "starts again in the next window" do
    key = key()

    assert RateLimit.hit(key, 1, 60_000, 600_000) == :ok
    assert {:error, _} = RateLimit.hit(key, 1, 60_000, 659_999)
    assert RateLimit.hit(key, 1, 60_000, 660_000) == :ok
  end

  test "counts keys separately" do
    {a, b} = {key(), key()}

    assert RateLimit.hit(a, 1, 60_000, 0) == :ok
    assert RateLimit.hit(b, 1, 60_000, 0) == :ok
    assert {:error, _} = RateLimit.hit(a, 1, 60_000, 0)
  end

  test "never reports a wait of zero seconds" do
    key = key()

    assert RateLimit.hit(key, 0, 60_000, 59_999) == {:error, 1}
  end

  test "concurrent hits are each counted" do
    key = key()

    results =
      1..50
      |> Task.async_stream(fn _ -> RateLimit.hit(key, 20, 60_000, 0) end, max_concurrency: 50)
      |> Enum.map(fn {:ok, result} -> result end)

    assert Enum.count(results, &(&1 == :ok)) == 20
  end

  test "sweep drops finished windows and keeps the current one" do
    key = key()
    # Well before the real clock, so rows counted in real time are kept.
    now = 10_000_000

    RateLimit.hit(key, 1, 60_000, now)
    RateLimit.sweep(now + 1_000)
    assert {:error, _} = RateLimit.hit(key, 1, 60_000, now + 1_000)

    RateLimit.sweep(now + 60_000)
    assert :ets.match_object(RateLimit, {{key, :_}, :_, :_}) == []
  end
end
