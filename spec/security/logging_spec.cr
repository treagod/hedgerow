require "../spec_helper"

# Exercise the same logging and request handlers that bin/server uses.
class LoggingClient < Marten::Spec::Client
  private def server_handler
    @server_handler ||= ::HTTP::Server.build_middleware(Marten::Server.handlers)
  end
end

describe "Request logging (ADR-0017)" do
  [false, true].each do |debug|
    it "logs only method, path, status and duration with debug=#{debug}" do
      previous_debug = Marten.settings.debug
      Marten.settings.debug = debug
      admin = SpecAccounts.create_user("admin@example.test", admin: true)
      _, token = Accounts::Invitation.issue(admin)
      client = LoggingClient.new(content_type: "application/x-www-form-urlencoded")
      key = Browser.new.sign_in_as(admin).session_key.not_nil!
      client.cookies["hedgerow_session"] = key

      backend = Log::MemoryBackend.new
      Log.builder.bind("*", :trace, backend)
      begin
        client.post("/sign-up", data: {"email" => "new@example.test", "password" => "password-in-the-body", "invite" => token},
          query_params: {"invite" => token}, headers: {"Authorization" => "Bearer header-secret"}).status.should eq 302
      ensure
        Log.builder.unbind("*", :trace, backend)
      end

      lines = backend.entries.map(&.message)
      lines.any?(/\A"POST \/sign-up" \d{3} - [\d.]+ms\z/).should be_true, lines.inspect
      {token, "password-in-the-body", key, "header-secret", "invite", "hedgerow_session="}.each do |secret|
        lines.join("\n").should_not contain(secret)
      end
    ensure
      Marten.settings.debug = previous_debug == true
    end
  end
end
