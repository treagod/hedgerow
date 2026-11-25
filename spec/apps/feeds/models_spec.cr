require "../../spec_helper"

# Saved past model validation, so the database constraint itself answers; SQLite and PostgreSQL
# both name it a unique constraint.
private def expect_unique_violation(record : Marten::Model) : Nil
  expect_raises(Exception, /unique/i) { record.save!(validate: false) }
end

describe "Feed models (ADR-0005, ADR-0006, ADR-0018)" do
  it "has migrations that match the models, on this database" do
    Marten::DB::Management::Migrations::Diff.new.detect.should be_empty
    introspector = Marten::DB::Management::Introspector.for(Marten::DB::Connection.default)
    tables = introspector.table_names
    %w(feeds entries folders subscriptions user_entries).each { |table| tables.should contain(table) }
    introspector.index_names("entries", "published_at").should_not be_empty
    introspector.unique_constraint_names("feeds", "url_key").should_not be_empty

    # The composite indexes and constraints of docs/ARCHITECTURE.md; the empty diff above proves
    # the migrations created them.
    Feeds::Feed.db_indexes.map { |i| {i.name, i.fields.map(&.db_column!)} }.should eq [{"feeds_due_idx", ["active", "next_fetch_at"]}]
    Feeds::UserEntry.db_indexes.map { |i| {i.name, i.fields.map(&.db_column!)} }.should eq [
      {"user_entries_unread_idx", ["user_id", "read", "published_at"]},
      {"user_entries_starred_idx", ["user_id", "starred", "published_at"]},
      {"user_entries_feed_idx", ["user_id", "feed_id", "published_at"]},
      {"user_entries_changed_idx", ["user_id", "updated_at"]},
      {"user_entries_recent_idx", ["user_id", "published_at", "id"]},
      {"user_entries_unread_feed_idx", ["user_id", "read", "feed_id"]},
    ]
    {Feeds::Entry => ["feed_id", "guid"], Feeds::Folder => ["user_id", "name"], Feeds::Subscription => ["user_id", "feed_id"],
     Feeds::UserEntry => ["user_id", "entry_id"]}.each do |model, columns|
      model.db_unique_constraints.map(&.fields.map(&.db_column!)).should eq [columns]
    end
    # And as the database has them, column order included.
    {"feeds" => [["active", "next_fetch_at"], ["url_key"]], "entries" => [["feed_id", "guid"], ["published_at"]],
     "folders" => [["user_id", "name"]], "subscriptions" => [["user_id", "feed_id"]],
     "user_entries" => [["user_id", "read", "published_at"], ["user_id", "starred", "published_at"],
                        ["user_id", "feed_id", "published_at"], ["user_id", "updated_at"], ["user_id", "entry_id"]],
    }.each do |table, expected|
      live = Hedgerow::DB::Dialect.index_columns(table).values
      expected.each { |columns| live.should contain(columns) }
    end
  end

  it "enforces the unique constraints" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    entry = SpecFeeds.entry(feed, "a")
    folder = Feeds::Folder.create!(user: user, name: "News")
    SpecFeeds.subscribe(user, feed)
    SpecFeeds.user_entry(user, entry)

    now = Time.utc
    expect_unique_violation Feeds::Feed.new(url: "http://example.test/feed.xml/", url_key: feed.url_key, title: "x",
      next_fetch_at: now, locked_until: Feeds::Feed::EPOCH)
    expect_unique_violation Feeds::Entry.new(feed: feed, guid: "a", title: "a", summary_text: "", content_hash: "x",
      published_at: now, last_seen_at: now)
    expect_unique_violation Feeds::Folder.new(user: user, name: "News")
    expect_unique_violation Feeds::Subscription.new(user: user, feed: feed)
    expect_unique_violation Feeds::UserEntry.new(user: user, entry: entry, feed_id: entry.feed_id, published_at: entry.published_at)
    folder.pk.should_not be_nil
  end

  it "never hands out a deleted id again, on every table of ADR-0018" do
    user = SpecAccounts.create_user("user@example.test")
    builders = {
      "feeds"         => ->(n : Int32) { SpecFeeds.feed("https://example.test/#{n}").as(Marten::Model) },
      "entries"       => ->(n : Int32) { SpecFeeds.entry(SpecFeeds.feed("https://entries.test/#{n}"), "e#{n}").as(Marten::Model) },
      "folders"       => ->(n : Int32) { Feeds::Folder.create!(user: user, name: "f#{n}").as(Marten::Model) },
      "subscriptions" => ->(n : Int32) { SpecFeeds.subscribe(user, SpecFeeds.feed("https://subs.test/#{n}")).as(Marten::Model) },
      "user_entries"  => ->(n : Int32) { SpecFeeds.user_entry(user, SpecFeeds.entry(SpecFeeds.feed("https://ue.test/#{n}"), "u#{n}")).as(Marten::Model) },
    }
    builders.each do |table, build|
      first = build.call(1)
      second = build.call(2)
      second.delete
      third = build.call(3)
      third.pk!.as(Int64).should be > second.pk!.as(Int64), table
      third.pk!.as(Int64).should be > first.pk!.as(Int64), table
    end
  end

  it "changes read and star state only through UserEntry methods that touch updated_at" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    (1..3).each { |n| SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "e#{n}")) }
    user.user_entries.update(updated_at: Time.utc - 1.day) # auto_now sets it on create
    rows = user.user_entries.order(:id).to_a
    row = rows.first
    before = row.updated_at!

    row.mark_read!.should be_true
    row.read?.should be_true
    row.updated_at!.should be > before
    touched = row.updated_at!
    row.mark_read!.should be_false # no change, no new updated_at
    row.reload.updated_at.should eq touched

    row.star!.should be_true
    row.starred?.should be_true
    row.starred_at.should_not be_nil
    row.star!.should be_false
    row.unstar!.should be_true
    row.starred_at.should be_nil
    row.mark_unread!.should be_true
    row.read?.should be_false

    up_to = rows[1].pk!.as(Int64)
    Feeds::UserEntry.mark_all_read!(user.user_entries.all, up_to).should eq 2
    rows.map(&.reload.read?).should eq [true, true, false]
    rows[2].updated_at!.should be < Time.utc - 1.hour
  end

  it "leaves every loaded copy of a row in the state the database holds, with its relations" do
    user = SpecAccounts.create_user("user@example.test")
    SpecFeeds.user_entry(user, SpecFeeds.entry(SpecFeeds.feed, "e"))
    # Two requests that loaded the same unread row: the second update finds it already read.
    first, second = Array.new(2) { user.user_entries.join(:entry).get! }
    first.mark_read!.should be_true
    second.mark_read!.should be_false
    second.read?.should be_true
    second.star!.should be_true
    first.star!.should be_false
    first.starred?.should be_true
    first.updated_at.should eq first.reload.updated_at # what the database holds
    first.unstar!.should be_true
    second.unstar!.should be_false
    second.starred?.should be_false
    second.starred_at.should be_nil

    # A change keeps the entry loaded with the row (a reload would drop it: one more query to render it).
    row = user.user_entries.join(:entry).get!
    row.mark_unread!.should be_true
    row.get_related_object_variable(:entry).should_not be_nil
  end
end
