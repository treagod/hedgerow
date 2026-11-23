module Hedgerow
  # The `<id:pk>` route parameter: a primary key as Int64. Marten's `<id:int>` is UInt64 and answers
  # 500 above UInt64::MAX; a number no record can have gets the same 404 as a missing record.
  class RecordIdParameter < Marten::Routing::Parameter::Integer
    def loads(value : ::String) : Int64
      value.to_i64? || raise Marten::HTTP::Errors::NotFound.new("Not found")
    end
  end
end

Marten::Routing::Parameter.register "pk", Hedgerow::RecordIdParameter
