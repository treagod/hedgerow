# ADR-0017: keep Marten's path-only request log even when development error pages are enabled.
module Marten::Server
  def self.handlers
    previous_def.map do |handler|
      handler.is_a?(Handlers::DebugLogger) ? Handlers::Logger.new : handler
    end
  end
end
