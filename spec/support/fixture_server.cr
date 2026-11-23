require "compress/gzip"
require "http/server"
require "json"
require "mime"

module HedgerowTest
  # Standalone local fixture HTTP server for specs and Playwright (ADR-0020).
  # Serves `spec/fixtures/` and `/health`, tracking per-path request counts and
  # overlapping concurrent requests so specs can assert fetch frequency and serialization.
  class FixtureServer
    getter port : Int32
    getter fixtures_root : String

    @server : HTTP::Server
    @mutex = Mutex.new
    @counts = Hash(String, Int32).new(0)
    @requests = [] of String
    @in_flight = 0
    @max_concurrency = 0
    @in_flight_by_path = Hash(String, Int32).new(0)
    @max_concurrency_by_path = Hash(String, Int32).new(0)
    @closed = false

    def initialize(
      @fixtures_root : String = File.expand_path("spec/fixtures"),
      host : String = "127.0.0.1",
      port : Int32 = 0,
    )
      @server = HTTP::Server.new do |context|
        handle(context)
      end
      address = @server.bind_tcp(host, port)
      @port = address.port
    end

    def url(path : String = "") : String
      suffix = path.empty? || path.starts_with?("/") ? path : "/#{path}"
      "http://127.0.0.1:#{@port}#{suffix}"
    end

    def start : self
      spawn { @server.listen unless @closed }
      Fiber.yield
      self
    end

    def listen : Nil
      @server.listen
    end

    def close : Nil
      return if @closed
      @closed = true
      @server.close
    end

    def request_count(path : String) : Int32
      @mutex.synchronize { @counts[path] }
    end

    # Request paths in the order they arrived.
    def requests : Array(String)
      @mutex.synchronize { @requests.dup }
    end

    def max_concurrency : Int32
      @mutex.synchronize { @max_concurrency }
    end

    def max_concurrency_for(path : String) : Int32
      @mutex.synchronize { @max_concurrency_by_path[path] }
    end

    def reset_stats! : Nil
      @mutex.synchronize do
        @counts.clear
        @requests.clear
        @in_flight = 0
        @max_concurrency = 0
        @in_flight_by_path.clear
        @max_concurrency_by_path.clear
      end
    end

    private def handle(context : HTTP::Server::Context) : Nil
      path = context.request.path

      if path == "/health"
        context.response.content_type = "text/plain; charset=utf-8"
        context.response.print("ok")
        return
      end

      record_enter(path)
      begin
        serve_dynamic(context, path) || serve_fixture(context, path)
      ensure
        record_leave(path)
      end
    end

    # Routes added as phases need them (PLAN "Test infrastructure"). Returns false for a file path.
    private def serve_dynamic(context : HTTP::Server::Context, path : String) : Bool
      target = context.request.resource # as sent: reading query_params re-encodes the query
      params = context.request.query_params
      response = context.response
      case path
      when %r{\A/redirect/(30[12378])\z}
        response.status_code = $1.to_i
        params["to"]?.try { |to| response.headers["Location"] = to }
      when "/slow"
        sleep params["ms"].to_i.milliseconds
        if to = params["to"]?
          response.status_code = 302
          response.headers["Location"] = to
        else
          response.content_type = "text/plain; charset=utf-8"
          response.print("ok")
        end
      when "/big"
        response.content_type = "application/octet-stream"
        bytes = params["bytes"].to_i
        chunk = Bytes.new(64 * 1024, 'x'.ord.to_u8)
        while bytes > 0
          response.write(chunk[0, {bytes, chunk.size}.min])
          bytes -= chunk.size
        end
      when "/gzip"
        response.content_type = "application/octet-stream"
        response.headers["Content-Encoding"] = "gzip"
        bytes = params["bytes"].to_i
        chunk = Bytes.new(64 * 1024)
        Compress::Gzip::Writer.open(response) do |gzip|
          while bytes > 0
            gzip.write(chunk[0, {bytes, chunk.size}.min])
            bytes -= chunk.size
          end
        end
      when %r{\A/echo(/|\z)}
        response.content_type = "application/json"
        response.headers["X-Request-Target"] = target
        context.request.headers.to_h.transform_values(&.join(", ")).to_json(response)
      else
        return false
      end
      true
    rescue IO::Error
      true # the client hung up (a deadline or size limit in a spec)
    end

    private def serve_fixture(context : HTTP::Server::Context, path : String) : Nil
      relative = URI.decode(path).lchop("/")
      if relative.includes?('\0')
        context.response.status = HTTP::Status::NOT_FOUND
        context.response.content_type = "text/plain; charset=utf-8"
        context.response.print("not found")
        return
      end

      expanded_root = File.expand_path(@fixtures_root)
      candidate = File.expand_path(File.join(expanded_root, relative))

      unless candidate.starts_with?(expanded_root + File::SEPARATOR) && File.file?(candidate)
        context.response.status = HTTP::Status::NOT_FOUND
        context.response.content_type = "text/plain; charset=utf-8"
        context.response.print("not found")
        return
      end

      context.response.content_type = context.request.query_params["content_type"]? ||
                                      MIME.from_filename?(candidate) || "application/octet-stream"
      File.open(candidate) { |file| IO.copy(file, context.response) }
    end

    private def record_enter(path : String) : Nil
      @mutex.synchronize do
        @counts[path] += 1
        @requests << path
        @in_flight += 1
        @max_concurrency = @in_flight if @in_flight > @max_concurrency

        path_in_flight = @in_flight_by_path[path] + 1
        @in_flight_by_path[path] = path_in_flight
        @max_concurrency_by_path[path] = path_in_flight if path_in_flight > @max_concurrency_by_path[path]
      end
    end

    private def record_leave(path : String) : Nil
      @mutex.synchronize do
        @in_flight -= 1 if @in_flight > 0
        @in_flight_by_path[path] -= 1 if @in_flight_by_path[path] > 0
      end
    end
  end
end
