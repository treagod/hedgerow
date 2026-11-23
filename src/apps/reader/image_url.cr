require "base64"
require "crypto/subtle"
require "openssl/hmac"

module Reader
  # Same-origin, signed URLs for article images (ADR-0011). Stored HTML keeps the original URLs;
  # pages sign them when they render, so a new secret key gives working URLs for the same HTML.
  module ImageURL
    PURPOSE         = "hedgerow/image-proxy/v1"
    SIGNATURE_BYTES = 16

    def self.sign(url : String) : String
      Marten.routes.reverse("image_proxy", sig: signature(url), b64: Base64.urlsafe_encode(url, padding: false))
    end

    # The original URL if *sig* signs it and it is http or https, else nil.
    def self.verify(sig : String, b64 : String) : String?
      url = Base64.decode_string(b64)
      return unless Crypto::Subtle.constant_time_compare(sig, signature(url))
      url if url.matches?(%r{\Ahttps?://}i) # the rest is SafeHTTP's to judge
    rescue Base64::Error
      nil
    end

    # Every http(s) `img src` in *html* (sanitized content) pointed at the proxy.
    def self.rewrite(html : String) : String
      _, body = Fetching::Sanitizer.fragment(html)
      body.scope.nodes(:img).each do |img|
        src = img.attribute_by("src") || next
        img["src"] = sign(src) if src.matches?(%r{\Ahttps?://}i)
      end
      body.inner_html
    end

    private def self.signature(url : String) : String
      key = OpenSSL::HMAC.digest(:sha256, Marten.settings.secret_key, PURPOSE)
      Base64.urlsafe_encode(OpenSSL::HMAC.digest(:sha256, key, url)[0, SIGNATURE_BYTES], padding: false)
    end
  end
end
