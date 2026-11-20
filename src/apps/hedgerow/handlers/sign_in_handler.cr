module Hedgerow
  # Phase 1.0 placeholder handler rendering the auth layout shell (form arrives in Phase 1.1).
  class SignInHandler < Marten::Handlers::Template
    template_name "hedgerow/sign_in.html"

    before_render :add_theme_context

    private def add_theme_context
      context[:theme] = "system"
    end
  end
end
