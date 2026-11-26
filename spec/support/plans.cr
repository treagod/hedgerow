# Spec-only: the SQL and parameters Marten builds for a query set, so the plan specs can ask the
# database how it runs them (Hedgerow::DB::Dialect.full_scan?).
class Marten::DB::Query::SQL::Query(Model)
  def sql_and_parameters
    build_query
  end

  def count_sql_and_parameters
    build_count_query(nil)
  end

  def maximum_sql_and_parameters(field : String)
    build_maximum_query(solve_field_and_column(field).last)
  end

  def update_sql_and_parameters(values : Hash(String, ::DB::Any))
    build_update_query(values)
  end
end

module SpecPlans
  # The SQL of *query*'s first *limit* rows.
  def self.sql(query : Marten::DB::Query::Set, limit : Int32? = nil)
    query = query.all
    query.query.slice(0, limit) if limit
    query.query.sql_and_parameters
  end

  # The SQL of `query.count`.
  def self.count_sql(query : Marten::DB::Query::Set)
    query.all.query.count_sql_and_parameters
  end

  # The SQL of `query.maximum(field)`.
  def self.maximum_sql(query : Marten::DB::Query::Set, field : String)
    query.all.query.maximum_sql_and_parameters(field)
  end

  # The SQL of `query.update(values)`; *values* by column name.
  def self.update_sql(query : Marten::DB::Query::Set, values : Hash(String, ::DB::Any))
    query.all.query.update_sql_and_parameters(values)
  end
end
