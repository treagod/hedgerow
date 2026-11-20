module Hedgerow
  class HealthHandler < Marten::Handler
    http_method_names :get, :head, :options

    @@connection_override : Marten::DB::Connection::Base? = nil

    def self.with_connection(conn : Marten::DB::Connection::Base, &)
      previous = @@connection_override
      @@connection_override = conn
      yield
    ensure
      @@connection_override = previous
    end

    def get
      conn = @@connection_override || Marten::DB::Connection.default

      if Queries.healthy?(conn)
        respond "ok", content_type: "text/plain; charset=utf-8", status: 200
      else
        respond "unavailable", content_type: "text/plain; charset=utf-8", status: 503
      end
    rescue ex
      Marten::Log.error(exception: ex) { "Health check failed" }
      respond "unavailable", content_type: "text/plain; charset=utf-8", status: 503
    end
  end
end
