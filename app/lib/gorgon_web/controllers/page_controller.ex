defmodule GorgonWeb.PageController do
  use GorgonWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
