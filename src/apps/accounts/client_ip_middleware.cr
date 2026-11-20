module Accounts
  module ClientIP
    # First middleware: from a peer outside `HEDGEROW_TRUSTED_PROXIES`, `X-Forwarded-For` and
    # `X-Forwarded-Proto` are removed before Marten reads them (ADR-0017, ADR-0024).
    class Middleware < Marten::Middleware
      class_property? warned = false # once per process; specs reset it

      def call(request : Marten::HTTP::Request, get_response : Proc(Marten::HTTP::Response)) : Marten::HTTP::Response
        peer = request.remote_ip_address
        unless peer && ClientIP.trusted?(peer, Hedgerow.settings.trusted_proxies)
          if request.headers.delete("X-Forwarded-For") && !Middleware.warned?
            Middleware.warned = true
            Marten::Log.warn do
              "Ignoring X-Forwarded-For from #{peer || "an unknown peer"}: not listed in HEDGEROW_TRUSTED_PROXIES"
            end
          end
          request.headers.delete("X-Forwarded-Proto")
        end
        get_response.call
      end
    end
  end
end
