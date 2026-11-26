require "../spec_helper"

private alias M = Marten::DB::Management

# src/ext/marten_sqlite_add_column.cr: on SQLite with foreign keys on, adding a column to a table that
# other rows reference commits and keeps every row. Marten rebuilt the table (copy, DROP TABLE,
# rename); the DROP's implicit delete left deferred foreign key violations, and COMMIT failed with
# "FOREIGN KEY constraint failed" on any database with data (folders.collapsed, Phase 1.5).
describe "Adding a column to a table that other rows reference, and removing it again" do
  it "commits both ways and keeps the rows and their references" do
    connection = Marten::DB::Connection.default
    parent = M::TableState.new("hedgerow", "spec_parents", [
      M::Column::BigInt.new("id", primary_key: true, auto: true),
    ] of M::Column::Base)
    child = M::TableState.new("hedgerow", "spec_children", [
      M::Column::BigInt.new("id", primary_key: true, auto: true),
      M::Column::Reference.new("parent_id", "spec_parents", "id", null: true),
    ] of M::Column::Base)
    M::ProjectState.new([parent, child]) # resolves the reference's target column, as a migration does
    M::SchemaEditor.run_for(connection) do |editor|
      editor.create_table(parent)
      editor.create_table(child)
    end
    connection.open do |db|
      db.exec("INSERT INTO spec_parents (id) VALUES (1), (2)")
      db.exec("INSERT INTO spec_children (id, parent_id) VALUES (1, 1), (2, 2)")
    end

    # A failed COMMIT leaves its transaction open and the table locked: no cleanup is possible then,
    # so the spec stops with the error itself.
    begin
      M::SchemaEditor.run_for(connection) do |editor|
        editor.add_column(parent, M::Column::Bool.new("collapsed", default: false))
        editor.add_column(parent, M::Column::String.new("note", max_size: 20, null: true))
      end
    rescue error
      fail "adding the columns failed: #{error.message}"
    end

    stuck = false # a failed COMMIT leaves its transaction open: then no cleanup is possible
    begin
      connection.open do |db|
        db.query_all("SELECT id, collapsed, note FROM spec_parents ORDER BY id", as: {Int64, Bool, String?}).should eq [{1_i64, false, nil}, {2_i64, false, nil}]
        db.query_all("SELECT parent_id FROM spec_children ORDER BY id", as: Int64).should eq [1, 2]
      end

      # Rolling the migration back (Marten rebuilt the table for that too).
      begin
        M::SchemaEditor.run_for(connection) do |editor|
          editor.remove_column(parent, M::Column::String.new("note", max_size: 20, null: true))
          editor.remove_column(parent, M::Column::Bool.new("collapsed", default: false))
        end
      rescue error
        stuck = true
        fail "removing the columns failed: #{error.message}"
      end
      connection.open do |db|
        db.query_all("SELECT id FROM spec_parents ORDER BY id", as: Int64).should eq [1, 2]
        db.query_all("SELECT parent_id FROM spec_children ORDER BY id", as: Int64).should eq [1, 2]
        db.query_all("SELECT * FROM spec_parents LIMIT 0", as: Int64).should be_empty # one column left: id
      end
    ensure
      unless stuck
        M::SchemaEditor.run_for(connection) do |editor|
          editor.delete_table("spec_children")
          editor.delete_table("spec_parents")
        end
      end
    end
  end
end
