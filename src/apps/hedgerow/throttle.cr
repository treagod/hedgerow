require "digest/sha256"

module Hedgerow
  # Applies every `marten_throttle` rule that matches a request (ADR-0017). ADR-0017 puts two limits
  # on one route (per address and per e-mail, per user and per address); MartenThrottle::Middleware
  # stops at the first matching rule, so this one uses its rules, strategies and cache instead.
  class Throttle < Marten::Middleware
    def call(request : Marten::HTTP::Request, get_response : Proc(Marten::HTTP::Response)) : Marten::HTTP::Response
      settings = Marten.settings.throttle
      return get_response.call unless settings.enabled?

      blocked = nil
      settings.rules.each do |rule|
        next unless rule.matches?(request)

        client = rule.identifier.try(&.call(request)) || "unknown"
        key = "#{settings.cache_namespace}:r:#{rule.name}:#{Digest::SHA256.hexdigest(client)}"
        result = MartenThrottle::Strategy.for(rule.strategy).check(key, rule.limit, rule.window)
        blocked ||= result unless result.allowed?
      end
      return get_response.call unless blocked

      html = Marten.templates.get_template("hedgerow/too_many_requests.html")
        .render(Marten::Template::Context.from(nil, request))
      response = Marten::HTTP::Response.new(html, content_type: "text/html; charset=utf-8", status: 429)
      response.headers["Retry-After"] = blocked.retry_after.to_s
      response
    end
  end
end
