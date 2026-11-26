# Marten's `maximum` and `minimum` parse the database's answer with `String#to_i?`, an Int32, and fall
# back to Float64: the largest id of a `big_int` column above Int32::MAX comes back as a Float, inexact
# from 2^53 on. Hedgerow's ids are Int64 and never reused (ADR-0018); "Mark all read" sends the largest
# one as `up_to` (ADR-0028). This parses an integer answer as Int64 first. Also `none.maximum` answered
# the table's maximum instead of nil (below).
#
# DELETE THIS FILE once Marten parses aggregates as Int64 itself (docs/upstream/marten-aggregate-int64.md),
# and drop the require in src/project.cr. spec/hedgerow/aggregate_int64_spec.cr proves it either way.
class Marten::DB::Query::SQL::Query(Model)
  def maximum(raw_field : String)
    aggregate_as_int64 { build_maximum_query(annotations[raw_field]? || solve_field_and_column(raw_field).last) }
  end

  def minimum(raw_field : String)
    aggregate_as_int64 { build_minimum_query(annotations[raw_field]? || solve_field_and_column(raw_field).last) }
  end

  private def aggregate_as_int64(&)
    sql, parameters = yield
    connection.open do |db|
      result = db.scalar(sql, args: parameters)
      return result unless result
      text = result.to_s
      text.to_i64? || text.to_f
    end
  rescue Marten::DB::Errors::EmptyResults
    nil
  end
end

# `none` (an EmptyQuery) inherits both and ran the query without a filter: the table's largest id.
class Marten::DB::Query::SQL::EmptyQuery(Model)
  def maximum(raw_field : String)
    nil
  end

  def minimum(raw_field : String)
    nil
  end
end
