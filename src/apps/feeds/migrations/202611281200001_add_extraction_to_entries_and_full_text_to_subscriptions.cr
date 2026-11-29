# Stage 2 (ADR-0007, ADR-0012). Every new NOT NULL column has a default, so the migration runs on a
# database with entries and subscriptions; spec/apps/extraction/migration_spec.cr proves it.

class Migration::Feeds::V202611281200001 < Marten::Migration
  depends_on :feeds, "202611251913001_add_collapsed_to_folders_table"

  def plan
    add_column :entries, :extracted_html, :text, null: true
    add_column :entries, :extraction_status, :string, max_size: 16, default: "none"
    add_column :entries, :extraction_locked_until, :date_time, default: Time.unix(0)
    add_column :entries, :extraction_attempts, :int, default: 0
    add_column :entries, :extracted_at, :date_time, null: true
    add_index :entries, :entries_extraction_idx, [:extraction_status, :extraction_locked_until, :id]
    add_column :subscriptions, :full_text, :string, max_size: 8, default: "auto"
  end
end
