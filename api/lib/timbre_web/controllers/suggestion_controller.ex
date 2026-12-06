defmodule TimbreWeb.SuggestionController do
  @moduledoc """
  Ratings and totals for effect suggestions. The response to a suggestion
  carries its id; the person who asked can then say whether it helped.
  """
  use TimbreWeb, :controller

  alias Timbre.Suggestions

  action_fallback TimbreWeb.FallbackController

  # Totals only. The requests themselves are other people's words and are
  # not served; `mix timbre.suggestions` reads them on the server.
  def summary(conn, _params) do
    json(conn, %{data: Suggestions.summary()})
  end

  def rate(conn, %{"id" => id} = params) do
    suggestion = Suggestions.get_suggestion!(id)

    with {:ok, rated} <- Suggestions.rate(suggestion, params["rating"]) do
      json(conn, %{data: %{id: rated.id, rating: rated.rating}})
    end
  end
end
