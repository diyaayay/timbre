defmodule TimbreWeb.ErrorJSONTest do
  # Pure function under test: no conn, no database, so no sandbox checkout.
  use ExUnit.Case, async: true

  test "renders 404" do
    assert TimbreWeb.ErrorJSON.render("404.json", %{}) == %{errors: %{detail: "Not Found"}}
  end

  test "renders 500" do
    assert TimbreWeb.ErrorJSON.render("500.json", %{}) ==
             %{errors: %{detail: "Internal Server Error"}}
  end
end
