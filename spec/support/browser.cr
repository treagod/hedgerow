# A Marten spec client that keeps cookies across responses like a browser does (Marten's client
# keeps only the last response's cookies) and connects from a fixed peer address.
class Browser
  getter jar = {} of String => String
  property peer : String? = "198.51.100.7"
  getter! last : Marten::HTTP::Response

  def initialize(csrf : Bool = false)
    @client = ServerClient.new(
      content_type: "application/x-www-form-urlencoded",
      disable_request_forgery_protection: !csrf
    )
  end

  def get(path : String, headers = {} of String => String, secure = false) : Marten::HTTP::Response
    perform(headers) { |h| @client.get(path, headers: h, secure: secure) }
  end

  def post(path : String, data : Hash(String, String) | String = {} of String => String, headers = {} of String => String, secure = false) : Marten::HTTP::Response
    perform(headers) { |h| @client.post(path, data: data, headers: h, secure: secure) }
  end

  def head(path : String, headers = {} of String => String) : Marten::HTTP::Response
    perform(headers) { |h| @client.head(path, headers: h) }
  end

  def session_key : String?
    jar[Marten.settings.sessions.cookie_name]?
  end

  # Signs *user* in by writing a session row, as a successful sign-in would.
  def sign_in_as(user : Accounts::User) : self
    store = Accounts::SessionStore.new(nil)
    store["_auth_user_pk"] = user.pk.to_s
    store["_auth_user_hash"] = user.session_auth_hash
    store.save
    jar[Marten.settings.sessions.cookie_name] = store.session_key.not_nil!
    self
  end

  # Signs in through the form.
  def sign_in(email : String, password = SpecAccounts::PASSWORD) : Marten::HTTP::Response
    post("/sign-in", {"email" => email, "password" => password})
  end

  # The CSRF token of the last page's form.
  def csrf_token : String
    last.content.match!(/name="csrftoken" value="([^"]+)"/)[1]
  end

  private def perform(headers, &)
    @client.cookies.to_stdlib.clear
    jar.each { |name, value| @client.cookies[name] = value }
    h = {} of String => String
    peer.try { |p| h["X-Spec-Peer"] = p }
    headers.each { |k, v| h[k.to_s] = v.to_s }
    response = yield h
    # The client's cookies are now those the server sent, deletions included.
    @set_cookies = @client.cookies.to_stdlib.to_h
    @set_cookies.each_value do |cookie|
      if cookie.expired? || cookie.value.empty?
        jar.delete(cookie.name)
      else
        jar[cookie.name] = cookie.value
      end
    end
    @last = response
  end

  @set_cookies = {} of String => HTTP::Cookie

  # The `Set-Cookie` of *name* in the last response.
  def set_cookie(name : String) : HTTP::Cookie?
    @set_cookies[name]?
  end
end

# Marten's spec client with the error handler in front, as the server runs it: NotFound becomes the
# 404 page, a too-large body the 400 page.
class ServerClient < Marten::Spec::Client
  private def server_handler
    @server_handler ||= ::HTTP::Server.build_middleware([
      Marten::Server::Handlers::Error.new,
      Marten::Server::Handlers::Middleware.new,
      Marten::Server::Handlers::Routing.new,
    ] of ::HTTP::Handler)
  end
end

# Marten's spec client reads `context.marten.response`, which only the routing handler sets. A
# response from a middleware (RequireSignIn's redirect, the 403 and 429 pages) or from the error
# handler left it nil or stale. Spec-only: the server writes the same response either way.
module Marten::Server::Handlers::HandlerResponseConverter
  def convert_handler_response(context : ::HTTP::Server::Context, response : Marten::HTTP::Response)
    context.marten.response = response
    previous_def
  end
end
