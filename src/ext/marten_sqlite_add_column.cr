# Marten's SQLite schema editor adds and removes every column by rebuilding the table (create
# `new_<table>`, copy the rows, DROP TABLE, rename). With foreign keys on (Hedgerow's SQLite URLs set
# `foreign_keys=true`), the DROP's implicit delete leaves a deferred violation for every row another
# table references, the rename does not clear them, and COMMIT fails with "FOREIGN KEY constraint
# failed": on any database with data, `add_column :folders, :collapsed` could not migrate, nor roll
# back. SQLite adds and drops such columns itself (`ALTER TABLE … ADD COLUMN` / `DROP COLUMN`, no data
# copied), as Marten does on PostgreSQL; this uses that whenever SQLite allows it
# (https://www.sqlite.org/lang_altertable.html) and rebuilds only otherwise.
#
# DELETE THIS FILE once Marten does this on SQLite (docs/upstream/marten-sqlite-add-column.md), and drop
# the require in src/project.cr. spec/hedgerow/sqlite_add_column_spec.cr proves it either way.
class Marten::DB::Management::SchemaEditor::SQLite
  def add_column(table : Marten::DB::Management::TableState, column : Marten::DB::Management::Column::Base) : Nil
    if sqlite_can_add?(column)
      super # Core: ALTER TABLE … ADD COLUMN, and a deferred CREATE INDEX for an indexed column
    else
      previous_def
    end
  end

  def remove_column(table : Marten::DB::Management::TableState, column : Marten::DB::Management::Column::Base) : Nil
    if sqlite_can_drop?(table, column)
      execute("ALTER TABLE #{quote(table.name)} DROP COLUMN #{quote(column.name)}")
      @deferred_statements.reject! { |s| s.references_column?(table.name, column.name) }
    else
      previous_def
    end
  end

  # SQLite's ADD COLUMN takes no PRIMARY KEY or UNIQUE, no NOT NULL without a default, and, with foreign
  # keys on, no REFERENCES (its default would have to be NULL). Marten's defaults are literals.
  private def sqlite_can_add?(column : Marten::DB::Management::Column::Base) : Bool
    plain?(column) && (column.null? || !column.default.nil?)
  end

  # SQLite's DROP COLUMN refuses a key, a unique or indexed column and one a foreign key names.
  private def sqlite_can_drop?(table : Marten::DB::Management::TableState, column : Marten::DB::Management::Column::Base) : Bool
    plain?(column) && !column.index? &&
      table.indexes.none?(&.column_names.includes?(column.name)) &&
      table.unique_constraints.none?(&.column_names.includes?(column.name))
  end

  private def plain?(column : Marten::DB::Management::Column::Base) : Bool
    !column.primary_key? && !column.unique? && !column.is_a?(Marten::DB::Management::Column::Reference)
  end
end
