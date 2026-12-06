defmodule TimbreWeb.Plugs.RateLimitTest do
  # Changes application config, so it cannot run beside other tests.
  use TimbreWeb.ConnCase, async: false

  import Timbre.WavFixtures
  alias Timbre.Recordings
  alias TimbreWeb.Plugs.RateLimit

  # Long enough that a test cannot straddle the end of a window.
  @hour 3_600_000

  defp limit(bucket, limits) do
    original = Application.fetch_env!(:timbre, Timbre.RateLimit)
    Application.put_env(:timbre, Timbre.RateLimit, Keyword.put(original, bucket, limits))
    on_exit(fn -> Application.put_env(:timbre, Timbre.RateLimit, original) end)
  end

  # A fresh address per test: counts outlive a test, addresses need not.
  defp from(conn, ip), do: put_req_header(conn, "x-forwarded-for", ip)
  defp unique_ip, do: "203.0.113.#{System.unique_integer([:positive])}"

  setup %{conn: conn} do
    {:ok, recording} = Recordings.create_recording(%{"data" => one_second_wav()})
    {:ok, conn: put_req_header(conn, "accept", "application/json"), recording: recording}
  end

  defp suggest(conn, recording),
    do: post(conn, ~p"/api/recordings/#{recording}/effects/suggest", %{instruction: "nothing"})

  test "a client over its limit gets a 429 with retry-after", %{conn: conn, recording: rec} do
    limit(:suggest, per_client: {2, @hour}, total: {10_000, 60_000})
    conn = from(conn, unique_ip())

    assert json_response(suggest(conn, rec), 200)
    assert json_response(suggest(conn, rec), 200)

    refused = suggest(conn, rec)
    assert %{"errors" => %{"detail" => detail}} = json_response(refused, 429)
    assert detail =~ ~r/^too many requests, try again in \d+ (seconds|minutes)$/

    [seconds] = get_resp_header(refused, "retry-after")
    assert String.to_integer(seconds) in 1..3600
  end

  test "one client's limit does not affect another", %{conn: conn, recording: rec} do
    limit(:suggest, per_client: {1, @hour}, total: {10_000, 60_000})
    {first, second} = {unique_ip(), unique_ip()}

    assert json_response(suggest(from(conn, first), rec), 200)
    assert json_response(suggest(from(conn, first), rec), 429)
    assert json_response(suggest(from(conn, second), rec), 200)
  end

  test "the server-wide limit holds across clients", %{conn: conn, recording: rec} do
    # A window length no other test uses for the total, so the count is its own.
    limit(:suggest, per_client: {10_000, 60_000}, total: {2, @hour})

    assert json_response(suggest(from(conn, unique_ip()), rec), 200)
    assert json_response(suggest(from(conn, unique_ip()), rec), 200)
    assert json_response(suggest(from(conn, unique_ip()), rec), 429)
  end

  test "transcription has its own limit", %{conn: conn, recording: rec} do
    limit(:transcribe, per_client: {1, @hour}, total: {10_000, 60_000})
    conn = from(conn, unique_ip())

    assert json_response(post(conn, ~p"/api/recordings/#{rec}/transcribe"), 202)
    await_background_jobs()
    assert json_response(post(conn, ~p"/api/recordings/#{rec}/transcribe"), 429)
  end

  test "applying effects has its own limit", %{conn: conn, recording: rec} do
    limit(:apply, per_client: {1, @hour}, total: {10_000, 60_000})
    conn = from(conn, unique_ip())
    body = %{steps: [%{effect: "normalize", params: %{target_peak: 0.9}}]}

    assert json_response(post(conn, ~p"/api/recordings/#{rec}/effects/apply", body), 201)
    assert json_response(post(conn, ~p"/api/recordings/#{rec}/effects/apply", body), 429)
  end

  test "other routes are not limited", %{conn: conn, recording: rec} do
    limit(:suggest, per_client: {0, 60_000}, total: {0, 60_000})
    limit(:transcribe, per_client: {0, 60_000}, total: {0, 60_000})

    assert json_response(get(conn, ~p"/api/recordings/#{rec}"), 200)
  end

  describe "client_ip/1" do
    test "is the socket's peer when there is no forwarding header", %{conn: conn} do
      assert RateLimit.client_ip(conn) == "127.0.0.1"
    end

    test "is the first forwarded address", %{conn: conn} do
      assert RateLimit.client_ip(from(conn, "203.0.113.7, 10.0.0.1")) == "203.0.113.7"
    end

    test "falls back when the header is empty, and bounds what it keeps", %{conn: conn} do
      assert RateLimit.client_ip(from(conn, " ")) == "127.0.0.1"
      assert RateLimit.client_ip(from(conn, String.duplicate("a", 500))) |> String.length() == 45
    end
  end
end
