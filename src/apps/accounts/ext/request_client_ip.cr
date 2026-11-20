class Marten::HTTP::Request
  @client_ip_address : String? = nil

  # The client address per ADR-0017; use this, never `remote_ip_address`.
  def client_ip_address : String?
    @client_ip_address ||= Accounts::ClientIP.resolve(
      remote_ip_address,
      headers["X-Forwarded-For"]?,
      Hedgerow.settings.trusted_proxies
    )
  end
end
