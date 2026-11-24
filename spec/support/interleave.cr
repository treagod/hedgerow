# Forces two code paths to interleave at a `Hedgerow::Checkpoint`.
module SpecInterleave
  # Runs *first* in a fiber until it reaches the checkpoint *at*, then runs *second* in another
  # fiber. *first* goes on when *second* has finished, or after *patience* when *second* waits for a
  # lock *first* holds (PostgreSQL: a row lock; SQLite: busy_timeout, then `retry_busy`). Raises
  # the first error either side raised.
  def self.run(at : Symbol, first : ->, second : ->, patience : Time::Span = 300.milliseconds) : Nil
    reached = Channel(Nil).new(1)
    resume = Channel(Nil).new(1)
    first_fiber = nil
    paused = false
    Hedgerow::Checkpoint.hook_for_specs!(->(name : Symbol) do
      if name == at && !paused && Fiber.current == first_fiber
        paused = true
        reached.send(nil)
        resume.receive
      end
      nil
    end)

    first_done = Channel(Exception?).new(1)
    first_fiber = spawn { first_done.send(outcome(first)) }
    first_error = nil
    select
    when reached.receive
    when first_error = first_done.receive
      raise first_error || "#{at} was never reached"
    end

    second_done = Channel(Exception?).new(1)
    spawn { second_done.send(outcome(second)) }
    second_error = nil
    second_finished = false
    select
    when second_error = second_done.receive
      second_finished = true
    when timeout(patience)
    end
    resume.send(nil)
    first_error = first_done.receive
    second_error = second_done.receive unless second_finished
    (first_error || second_error).try { |error| raise error }
  ensure
    Hedgerow::Checkpoint.hook_for_specs!(nil)
  end

  # Runs *block* whenever a fiber reaches the checkpoint *at*.
  def self.at(at : Symbol, &block : ->) : Nil
    Hedgerow::Checkpoint.hook_for_specs!(->(name : Symbol) { block.call if name == at; nil })
  end

  private def self.outcome(block : ->) : Exception?
    block.call
    nil
  rescue error
    error
  end
end
