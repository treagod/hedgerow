require "uri"

module Hedgerow
  # The response headers of ADR-0017 and the HTTPS rules of ADR-0024, in one middleware.
  class SecurityHeaders < Marten::Middleware
    HSTS = "max-age=31536000"

    def call(request : Marten::HTTP::Request, get_response : Proc(Marten::HTTP::Response)) : Marten::HTTP::Response
      enforce = Hedgerow.settings.enforce_https?
      response = if enforce && !request.secure? && request.path != "/health"
                   https_required(request)
                 else
                   get_response.call
                 end

      self.class.apply(request, response)
      response
    end

    # A response that brings its own policy keeps it (the image proxy's sandbox, ADR-0011).
    def self.apply(request : Marten::HTTP::Request, response : Marten::HTTP::Response) : Nil
      headers = response.headers
      unless headers.has_key?("Content-Security-Policy")
        headers["Content-Security-Policy"] = policy(request.content_security_policy_nonce)
      end
      headers["X-Content-Type-Options"] = "nosniff"
      headers["Referrer-Policy"] = "same-origin"
      headers["X-Frame-Options"] = "DENY"
      headers["Cross-Origin-Opener-Policy"] = "same-origin"
      headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()"
      if Hedgerow.settings.enforce_https? && (peer = request.remote_ip_address) &&
         Accounts::ClientIP.trusted?(peer, Hedgerow.settings.trusted_proxies) && request.secure?
        headers["Strict-Transport-Security"] = HSTS
      end
    end

    # The ADR-0017 policy; with `ASSETS_URL` on another host, its origin joins script-src,
    # style-src, font-src and img-src.
    def self.policy(nonce : String) : String
      a = assets_origin.try { |origin| " #{origin}" }
      "default-src 'self'; script-src 'self'#{a} 'nonce-#{nonce}'; style-src 'self'#{a} 'nonce-#{nonce}'; " \
      "img-src 'self'#{a} data:; font-src 'self'#{a}; connect-src 'self'; manifest-src 'self'; " \
      "worker-src 'self'; frame-src 'none'; frame-ancestors 'none'; object-src 'none'; base-uri 'none'; " \
      "form-action 'self'"
    end

    private def self.assets_origin : String?
      uri = URI.parse(Marten.settings.assets.url)
      return unless (scheme = uri.scheme) && (host = uri.host)

      port = uri.port
      "#{scheme}://#{host}#{":#{port}" if port}"
    end

    # The fix page for plain HTTP in production. Standalone and unstyled: its stylesheet would be
    # refused over plain HTTP as well.
    private def https_required(request) : Marten::HTTP::Response
      html = Marten.templates.get_template("hedgerow/https_required.html")
        .render(Marten::Template::Context.from(nil, request))
      Marten::HTTP::Response::Forbidden.new(html, content_type: "text/html; charset=utf-8")
    end
  end
end
