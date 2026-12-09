defmodule GorgonWeb.OverlayComponents do
  @moduledoc "Components shared by the overlay pages."
  use Phoenix.Component

  use Phoenix.VerifiedRoutes, endpoint: GorgonWeb.Endpoint, router: GorgonWeb.Router

  @doc "A horse's short name, linking to its page."
  attr :name, :string, required: true

  def horse(assigns) do
    ~H"""
    <span :if={@name == nil}>-</span>
    <.link :if={@name} navigate={~p"/horses/#{@name}"} class="link link-hover font-medium">
      {GorgonWeb.Fmt.short(@name)}
    </.link>
    """
  end
end
