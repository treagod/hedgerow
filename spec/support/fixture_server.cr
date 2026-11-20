require "http/server"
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

    def max_concurrency : Int32
      @mutex.synchronize { @max_concurrency }
    end

    def max_concurrency_for(path : String) : Int32
      @mutex.synchronize { @max_concurrency_by_path[path] }
    end

    def reset_stats! : Nil
      @mutex.synchronize do
        @counts.clear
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
        serve_fixture(context, path)
      ensure
        record_leave(path)
      end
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

      context.response.content_type = MIME.from_filename?(candidate) || "application/octet-stream"
      File.open(candidate) { |file| IO.copy(file, context.response) }
    end

    private def record_enter(path : String) : Nil
      @mutex.synchronize do
        @counts[path] += 1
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
