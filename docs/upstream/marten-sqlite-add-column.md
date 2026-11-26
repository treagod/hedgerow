# SQLite: adding or removing a column of a referenced table fails with "FOREIGN KEY constraint failed"

## Problem

`Marten::DB::Management::SchemaEditor::SQLite#add_column` always rebuilds the table: it creates
`new_<table>`, copies the rows, drops the old table and renames the new one, inside the migration's
transaction. When the connection has foreign keys on (`foreign_keys=true` in the URL, as SQLite
recommends) and another table has rows that reference the table, the `DROP TABLE` runs an implicit
`DELETE FROM`, which records a deferred foreign key violation per referencing row (Marten's foreign
keys are `DEFERRABLE INITIALLY DEFERRED`). Renaming `new_<table>` into place does not clear them, so
`COMMIT` fails:

```
Unhandled exception: FOREIGN KEY constraint failed (SQLite3::Exception)
  from lib/db/src/db/transaction.cr:49:7 in 'commit'
  from lib/db/src/db/begin_transaction.cr:33:13 in 'migrate_forward'
  from lib/marten/src/marten/db/management/migrations/runner.cr:159:15 in 'execute'
```

Every migration test on an empty database passes, so this shows up only on a real database, in
production on the first upgrade that adds a column to such a table.

`remove_column` rebuilds the same way, so rolling such a migration back fails too. `change_column`
and the unique-constraint operations rebuild as well and fail the same way on a referenced table with
data.

## Repro

```crystal
class Folder < Marten::Model
  field :id, :big_int, primary_key: true, auto: true
end

class Subscription < Marten::Model
  field :id, :big_int, primary_key: true, auto: true
  field :folder, :many_to_one, to: Folder, null: true
end

# DATABASE_URL=sqlite://./db.sqlite3?foreign_keys=true
# one Folder and one Subscription pointing to it, then a migration with
#   add_column :folders, :collapsed, :bool, default: false
# fails at COMMIT.
```

## Expected

The column is added and the rows and references stay. Two ways:

- Use `ALTER TABLE … ADD COLUMN` (the shared `Core#add_column`, as on PostgreSQL) whenever SQLite
  allows it: not a primary key, not unique, not a reference while foreign keys are on, and nullable
  or with a default. Likewise `ALTER TABLE … DROP COLUMN` (SQLite 3.35+) for a column that is no key,
  not unique or indexed and not a reference. Django's SQLite backend does the same; it also avoids
  copying the table.
- For the operations that must rebuild, follow SQLite's procedure
  (https://www.sqlite.org/lang_altertable.html#otheralter): turn foreign keys off for the
  connection before the transaction (`PRAGMA foreign_keys=OFF` has no effect inside one), rebuild,
  run `PRAGMA foreign_key_check`, commit, and turn them on again.

## Workaround in Hedgerow

`src/ext/marten_sqlite_add_column.cr` takes the first way for `add_column` and `remove_column`;
`spec/hedgerow/sqlite_add_column_spec.cr` adds two columns to a table with referencing rows and
removes them again; each step failed with "FOREIGN KEY constraint failed" before its part of the
patch. The other rebuilding operations are not patched: Hedgerow's migrations avoid them on
referenced SQLite tables for now.
