# Framework error responses are rendered after application middleware unwinds (ADR-0017).
class Marten::Server::Handlers::Error
  def convert_handler_response(context : ::HTTP::Server::Context, response : Marten::HTTP::Response)
    Hedgerow::SecurityHeaders.apply(context.marten.request, response)
    super
  end
end
