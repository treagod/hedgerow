module Fetching
  # `bin/manage worker`: the fetch loop as its own process (`HEDGEROW_WORKER=external`, ADR-0007).
  class WorkerCommand < Marten::CLI::Manage::Command::Base
    command_name :worker

    def self.help : String
      "Run the feed fetch loop and the daily cleanup in this process (HEDGEROW_WORKER=external)."
    end

    def run
      worker = Worker.new
      Process.on_terminate do
        worker.stop # the fetches in flight finish and release their claims
        exit
      end
      worker.run
    end
  end
end
