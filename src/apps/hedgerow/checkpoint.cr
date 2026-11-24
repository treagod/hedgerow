module Hedgerow
  # Named points inside write paths where a spec can stop a fiber, so it can force the interleaving
  # of two requests that a race needs (ADR-0020). Outside specs `reach` does nothing.
  module Checkpoint
    @@hook : Proc(Symbol, Nil)? = nil

    def self.reach(name : Symbol) : Nil
      @@hook.try &.call(name)
    end

    def self.hook_for_specs!(hook : Proc(Symbol, Nil)?) : Nil
      raise "Checkpoint hooks exist for specs only" unless Marten.env.test?
      @@hook = hook
    end
  end
end
