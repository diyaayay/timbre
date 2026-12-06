defmodule Timbre.Repo do
  use Ecto.Repo,
    otp_app: :timbre,
    adapter: Ecto.Adapters.SQLite3

  @max_id 9_223_372_036_854_775_807

  @doc """
  Whether a row could have this id. SQLite ids are 64-bit; a larger number
  is not a miss to the adapter but an error, so callers check first and
  treat it as the miss it is. Anything that is not a whole number is left
  for Ecto to reject.
  """
  def possible_id?(id) when is_integer(id), do: id >= 1 and id <= @max_id

  def possible_id?(id) when is_binary(id) do
    case Integer.parse(id) do
      {integer, ""} -> possible_id?(integer)
      _ -> true
    end
  end

  def possible_id?(_id), do: true
end
