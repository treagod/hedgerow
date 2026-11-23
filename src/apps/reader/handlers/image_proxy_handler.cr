module Reader
  # Fetches an article image for a signed-in reader (ADR-0011); `Accounts::RequireSignIn` answers
  # 404 to everyone else. Anything that is not a valid signature and an allowed image is a 404.
  class ImageProxyHandler < Marten::Handler
    http_method_names :get

    DEADLINE = 10.seconds
    TYPES    = %w(image/jpeg image/png image/gif image/webp image/avif image/svg+xml).to_set
    # An SVG opened directly cannot run script on our origin.
    POLICY = "default-src 'none'; style-src 'unsafe-inline'; sandbox"

    def get
      url = ImageURL.verify(params["sig"].to_s, params["b64"].to_s) || not_found!
      result = Fetching::SafeHTTP.get(url, Time.instant + DEADLINE, HTTP::Headers{"Accept" => "image/*"},
        max_bytes: Fetching::SafeHTTP::IMAGE_BYTES)
      type = result.headers["Content-Type"]?.try(&.split(';').first.strip.downcase)
      not_found! unless result.status == 200 && type && TYPES.includes?(type)

      # ponytail: buffered (up to 10 MB per request), where ADR-0011 says streamed; stream it if
      # memory becomes a problem with many readers.
      response = Marten::HTTP::Response.new(String.new(result.body), content_type: type)
      response.headers["Cache-Control"] = "private, max-age=604800, immutable"
      response.headers["X-Content-Type-Options"] = "nosniff"
      response.headers["Content-Security-Policy"] = POLICY
      response
    rescue Fetching::SafeHTTP::Error
      not_found!
    end

    private def not_found! : NoReturn
      raise Marten::HTTP::Errors::NotFound.new("Not found")
    end
  end
end
