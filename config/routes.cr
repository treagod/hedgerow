Marten.routes.draw do
  path "/health", Hedgerow::HealthHandler, name: "health"
  path "/sign-in", Hedgerow::SignInHandler, name: "sign_in"

  if (Marten.env.development? || Marten.env.test?) && Marten.settings.assets.url.starts_with?("/")
    path "#{Marten.settings.assets.url}<path:path>", Marten::Handlers::Defaults::Development::ServeAsset, name: "assets"
  end
end
