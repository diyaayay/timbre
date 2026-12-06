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

  describe "check/2" do
    setup do
      original = Application.fetch_env!(:timbre, RateLimit)
      on_exit(fn -> Application.put_env(:timbre, RateLimit, original) end)

      # Hour-long windows, so a test cannot straddle the end of one.
      limit = fn bucket, per_client, total ->
        limits = [per_client: {per_client, 3_600_000}, total: {total, 3_600_000}]
        Application.put_env(:timbre, RateLimit, Keyword.put(original, bucket, limits))
        bucket
      end

      {:ok, limit: limit}
    end

    test "limits each client on its own", %{limit: limit} do
      bucket = limit.(:"bucket_#{System.unique_integer([:positive])}", 1, 100)

      assert RateLimit.check(bucket, "a") == :ok
      assert {:error, seconds} = RateLimit.check(bucket, "a")
      assert seconds in 1..3600
      assert RateLimit.check(bucket, "b") == :ok
    end

    test "limits all clients together", %{limit: limit} do
      bucket = limit.(:"bucket_#{System.unique_integer([:positive])}", 100, 2)

      assert RateLimit.check(bucket, "a") == :ok
      assert RateLimit.check(bucket, "b") == :ok
      assert {:error, _} = RateLimit.check(bucket, "c")
    end

    test "a client over its own limit does not use up the shared one", %{limit: limit} do
      bucket = limit.(:"bucket_#{System.unique_integer([:positive])}", 1, 2)

      assert RateLimit.check(bucket, "a") == :ok
      for _ <- 1..5, do: assert({:error, _} = RateLimit.check(bucket, "a"))
      assert RateLimit.check(bucket, "b") == :ok
    end
  end

  test "wait/1 words the delay in the unit that fits" do
    assert RateLimit.wait(41) == "41 seconds"
    assert RateLimit.wait(600) == "10 minutes"
    assert RateLimit.wait(13 * 3600) == "13 hours"
  end
end
