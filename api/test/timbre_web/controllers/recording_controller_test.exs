defmodule TimbreWeb.RecordingControllerTest do
  use TimbreWeb.ConnCase, async: false

  import Timbre.WavFixtures
  alias Timbre.Recordings

  setup %{conn: conn} do
    {:ok, conn: put_req_header(conn, "accept", "application/json")}
  end

  # Writes bytes to a temp file and wraps them the way Plug does for a
  # multipart upload, so the test goes through the real parser path.
  defp upload(bytes, filename \\ "clip.wav") do
    path = Path.join(System.tmp_dir!(), "timbre-#{System.unique_integer([:positive])}.wav")
    File.write!(path, bytes)
    on_exit(fn -> File.rm(path) end)
    %Plug.Upload{path: path, filename: filename, content_type: "audio/wav"}
  end

  describe "POST /api/recordings" do
    test "saves a WAV and returns its metadata", %{conn: conn} do
      conn =
        post(conn, ~p"/api/recordings", %{"title" => "Hello", "file" => upload(one_second_wav())})

      assert %{"data" => data} = json_response(conn, 201)
      assert %{"title" => "Hello", "sample_rate" => 48_000, "duration_ms" => 1_000} = data
      assert data["byte_size"] == byte_size(one_second_wav())
      refute Map.has_key?(data, "data")
      assert [location] = get_resp_header(conn, "location")
      assert location == ~p"/api/recordings/#{data["id"]}"
    end

    test "rejects bytes that are not 16-bit mono WAV", %{conn: conn} do
      conn = post(conn, ~p"/api/recordings", %{"file" => upload("definitely not audio")})
      assert %{"errors" => %{"data" => ["not a RIFF/WAVE file"]}} = json_response(conn, 422)

      conn = post(conn, ~p"/api/recordings", %{"file" => upload(wav([0, 0], channels: 2))})
      assert %{"errors" => %{"data" => [msg]}} = json_response(conn, 422)
      assert msg =~ "expected 16-bit mono PCM"
    end

    test "rejects a request with no file", %{conn: conn} do
      conn = post(conn, ~p"/api/recordings", %{"title" => "no file"})
      assert %{"errors" => %{"file" => ["is required"]}} = json_response(conn, 422)
    end
  end

  describe "GET /api/recordings" do
    test "lists metadata newest first", %{conn: conn} do
      {:ok, _} = Recordings.create_recording(%{"title" => "first", "data" => wav()})
      {:ok, _} = Recordings.create_recording(%{"title" => "second", "data" => wav()})

      assert %{"data" => [%{"title" => "second"}, %{"title" => "first"}]} =
               json_response(get(conn, ~p"/api/recordings"), 200)
    end

    test "is an empty list when nothing is saved", %{conn: conn} do
      assert %{"data" => []} = json_response(get(conn, ~p"/api/recordings"), 200)
    end
  end

  describe "GET /api/recordings/:id and /audio" do
    test "show returns metadata", %{conn: conn} do
      {:ok, rec} = Recordings.create_recording(%{"title" => "x", "data" => one_second_wav()})

      assert %{"data" => %{"id" => id, "duration_ms" => 1_000}} =
               json_response(get(conn, ~p"/api/recordings/#{rec}"), 200)

      assert id == rec.id
    end

    test "audio returns the exact bytes with a WAV content type", %{conn: conn} do
      {:ok, rec} = Recordings.create_recording(%{"data" => one_second_wav()})
      conn = get(conn, ~p"/api/recordings/#{rec}/audio")

      assert conn.status == 200
      assert conn.resp_body == one_second_wav()
      assert get_resp_header(conn, "content-type") == ["audio/wav"]
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ "inline"
    end

    test "unknown ids are 404", %{conn: conn} do
      assert_error_sent 404, fn -> get(conn, ~p"/api/recordings/999999") end
      assert_error_sent 404, fn -> get(conn, ~p"/api/recordings/999999/audio") end
    end
  end

  describe "POST /api/recordings/:id/transcribe" do
    test "accepts the job and marks the recording pending", %{conn: conn} do
      {:ok, rec} = Recordings.create_recording(%{"data" => one_second_wav()})
      conn = post(conn, ~p"/api/recordings/#{rec}/transcribe")
      assert %{"data" => %{"transcription_status" => "pending"}} = json_response(conn, 202)

      await_background_jobs()
      assert Recordings.get_recording!(rec.id).transcription_status == "done"
    end

    test "unknown ids are 404", %{conn: conn} do
      assert_error_sent 404, fn -> post(conn, ~p"/api/recordings/999999/transcribe") end
    end
  end

  describe "DELETE /api/recordings/:id" do
    test "removes the recording", %{conn: conn} do
      {:ok, rec} = Recordings.create_recording(%{"data" => wav()})

      assert delete(conn, ~p"/api/recordings/#{rec}").status == 204
      assert_error_sent 404, fn -> get(conn, ~p"/api/recordings/#{rec}") end
    end
  end

  describe "ids too large to store" do
    @huge "100000000000000000000000000000"

    test "are 404 on every route that takes one", %{conn: conn} do
      assert_error_sent 404, fn -> get(conn, "/api/recordings/#{@huge}") end
      assert_error_sent 404, fn -> get(conn, "/api/recordings/#{@huge}/audio") end
      assert_error_sent 404, fn -> delete(conn, "/api/recordings/#{@huge}") end
      assert_error_sent 404, fn -> post(conn, "/api/recordings/#{@huge}/transcribe") end

      assert_error_sent 404, fn ->
        post(conn, "/api/recordings/#{@huge}/effects/suggest", %{instruction: "echo"})
      end

      assert_error_sent 404, fn ->
        put(conn, "/api/suggestions/#{@huge}/rating", %{rating: "up"})
      end
    end
  end
end
