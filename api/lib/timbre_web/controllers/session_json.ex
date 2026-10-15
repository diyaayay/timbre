defmodule TimbreWeb.SessionJSON do
  def show(%{session: session}) do
    %{data: %{slug: session.slug, status: session.status, recording_id: session.recording_id}}
  end
end
