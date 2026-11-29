require "../../spec_helper"

private alias Runner = Marten::DB::Management::Migrations::Runner

private BEFORE = "202611251913001_add_collapsed_to_folders_table"

private def exec(sql : String, *args) : Nil
  conn = Marten::DB::Connection.default
  number = 0
  conn.open(&.exec(sql.gsub("?") { conn.parameter_id_for_ordered_argument(number += 1) }, args: args.to_a.map(&.as(::DB::Any))))
end

# The Stage 2 migration on a database that has entries and subscriptions (Phase 2.2): every new NOT
# NULL column needs a default the database fills in, on SQLite and PostgreSQL.
describe "Migration 202611281200001 (full text)" do
  it "adds the extraction and full_text columns to existing rows, with their defaults" do
    conn = Marten::DB::Connection.default
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed("https://news.example/feed.xml")
    Runner.new(conn).execute(Marten.apps.get("feeds"), BEFORE)
    begin
      Hedgerow::DB::Dialect.index_columns("entries").has_key?("entries_extraction_idx").should be_false # rolled back
      expect_raises(Exception) { exec("SELECT extraction_status FROM entries") }
      now = Time.utc
      exec("INSERT INTO entries (feed_id, guid, url, title, content_html, summary_text, content_hash, published_at, last_seen_at, created_at, updated_at) " \
           "VALUES (?, 'old', 'https://news.example/old', 'Old', '<p>Old.</p>', 'Old.', 'x', ?, ?, ?, ?)", feed.id, now, now, now, now)
      exec("INSERT INTO subscriptions (user_id, feed_id, created_at, updated_at) VALUES (?, ?, ?, ?)", user.id, feed.id, now, now)
    ensure
      Runner.new(conn).execute
    end

    entry = Feeds::Entry.get!(guid: "old")
    entry.extraction_status.should eq "none"
    entry.extraction_attempts.should eq 0
    entry.extraction_locked_until.should eq Feeds::Feed::EPOCH
    entry.extracted_html.should be_nil
    entry.extracted_at.should be_nil
    Feeds::Subscription.get!(feed_id: feed.id).full_text.should eq "auto"

    # The default compares with times Marten writes (SQLite compares them as text).
    Feeds::Entry.filter(pk: entry.pk).update(extraction_status: "pending")
    Extraction::Pipeline.claim(entry.id!.to_i64).should_not be_nil
    Hedgerow::DB::Dialect.index_columns("entries")["entries_extraction_idx"].should eq ["extraction_status", "extraction_locked_until", "id"]
  end
end
