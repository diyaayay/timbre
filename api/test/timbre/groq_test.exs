defmodule Timbre.GroqTest do
  use ExUnit.Case, async: true

  alias Timbre.Groq

  defp limited(retry_after) do
    headers = if retry_after, do: [{"retry-after", retry_after}], else: []
    Req.Response.new(status: 429, headers: headers)
  end

  describe "retry_short_rate_limit/2" do
    test "waits out a rate limit that clears within a few seconds" do
      assert Groq.retry_short_rate_limit(nil, limited("3")) == {:delay, 3000}
      assert Groq.retry_short_rate_limit(nil, limited("2.7525")) == {:delay, 2753}
    end

    test "does not wait for a long one" do
      assert Groq.retry_short_rate_limit(nil, limited("42")) == false
    end

    test "does not retry without a usable retry-after header" do
      assert Groq.retry_short_rate_limit(nil, limited(nil)) == false
      assert Groq.retry_short_rate_limit(nil, limited("soon")) == false
      assert Groq.retry_short_rate_limit(nil, limited("-1")) == false
    end

    test "does not retry other failures" do
      assert Groq.retry_short_rate_limit(nil, Req.Response.new(status: 500)) == false
      assert Groq.retry_short_rate_limit(nil, %Req.TransportError{reason: :timeout}) == false
    end
  end

  describe "describe/1" do
    test "a rate limit is described without the provider's account detail" do
      body = %{"error" => %{"message" => "Rate limit reached in organization `org_123`"}}

      assert Groq.describe({:ok, %{status: 429, body: body}}) ==
               "the model is rate limited, try again in a few seconds"
    end

    test "other responses carry the provider's message" do
      body = %{"error" => %{"message" => "model not found"}}

      assert Groq.describe({:ok, %{status: 404, body: body}}) ==
               "provider returned 404: model not found"

      assert Groq.describe({:ok, %{status: 500, body: ""}}) ==
               "provider returned 500: unexpected response"
    end

    test "transport failures are described from the exception" do
      assert Groq.describe({:error, %Req.TransportError{reason: :timeout}}) ==
               "request failed: timeout"
    end
  end
end
