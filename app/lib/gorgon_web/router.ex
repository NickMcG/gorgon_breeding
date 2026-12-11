defmodule GorgonWeb.Router do
  use GorgonWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {GorgonWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", GorgonWeb do
    pipe_through :browser

    live "/", NowLive
    live "/plan", PlanLive
    live "/stable", StableLive
    live "/inbox", InboxLive
    live "/inbox/:id", InboxLive, :review
    live "/model", ModelLive
    live "/fold", FoldLive
    live "/wild", WildLive
    live "/wild/:id", WildLive, :card
    live "/strip", StripLive
    live "/horses/:name", HorseLive
    get "/horse-images/*path", HorseImageController, :show
  end

  # Other scopes may use custom stacks.
  # scope "/api", GorgonWeb do
  #   pipe_through :api
  # end
end
