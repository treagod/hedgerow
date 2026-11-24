require "../../spec_helper"
require "log/spec"

private def free_list? : Bool
  Hedgerow::DB::Dialect.free_list?
end

private def run_command(klass, args = [] of String) : String
  output = IO::Memory.new
  klass.new(options: args, stdout: output, stderr: output, exit_raises: true).handle
  output.to_s
end

# A feed with *count* entries, each with a read row of *user*, all *age* old.
private def read_rows(user : Accounts::User, feed : Feeds::Feed, count : Int32, age : Time::Span) : Nil
  SpecFeeds.subscribe(user, feed)
  (0...count).step(200).each do |start|
    items = (start...{start + 200, count}.min).map { |n| SpecFeeds.item("i#{n}") }
    Feeds::Ingest.store(feed, SpecFeeds.rss(items.join))
  end
  Feeds::UserEntry.filter(user: user, feed_id: feed.pk).update(read: true, updated_at: Time.utc - age)
end

describe Maintenance::Cleanup do
  it "deletes read rows after 60 days and unread rows after 180, starred rows never" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    ages = {"read-old" => {true, false, 61}, "read-new" => {true, false, 59}, "unread-old" => {false, false, 181},
            "unread-new" => {false, false, 179}, "starred-read" => {true, true, 400}, "starred-unread" => {false, true, 400}}
    ages.each do |guid, (read, starred, days)|
      row = SpecFeeds.user_entry(user, SpecFeeds.entry(feed, guid), read: read, starred: starred)
      Feeds::UserEntry.filter(pk: row.pk).update(updated_at: Time.utc - days.days)
    end

    counts = Maintenance::Cleanup.run
    counts["read"].should eq 1
    counts["unread"].should eq 1
    Feeds::UserEntry.all.map(&.entry!.guid!).sort.should eq %w(read-new starred-read starred-unread unread-new)
  end

  it "takes the periods from HEDGEROW_KEEP_READ_DAYS and HEDGEROW_KEEP_UNREAD_DAYS" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    {"read" => true, "unread" => false}.each do |guid, read|
      row = SpecFeeds.user_entry(user, SpecFeeds.entry(feed, guid), read: read)
      Feeds::UserEntry.filter(pk: row.pk).update(updated_at: Time.utc - 11.days)
    end
    settings = Hedgerow::Settings.new
    Hedgerow::Settings.load_from_env(settings, {"HEDGEROW_KEEP_READ_DAYS" => "20", "HEDGEROW_KEEP_UNREAD_DAYS" => "30"})
    Maintenance::Cleanup.run(settings: settings)
    Feeds::UserEntry.all.count.should eq 2
    Hedgerow::Settings.load_from_env(settings, {"HEDGEROW_KEEP_READ_DAYS" => "10", "HEDGEROW_KEEP_UNREAD_DAYS" => "10"})
    counts = Maintenance::Cleanup.run(settings: settings)
    {counts["read"], counts["unread"]}.should eq({1, 1})
  end

  it "applies each period to its own kind of row" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    settings = Hedgerow::Settings.new
    {"10" => "20", "20" => "10"}.each do |read_days, unread_days|
      Feeds::UserEntry.all.delete(raw: true)
      {"read" => true, "unread" => false}.each do |guid, read|
        row = SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "#{guid}-#{read_days}"), read: read)
        Feeds::UserEntry.filter(pk: row.pk).update(updated_at: Time.utc - 15.days) # between the two periods
      end
      Hedgerow::Settings.load_from_env(settings, {"HEDGEROW_KEEP_READ_DAYS" => read_days, "HEDGEROW_KEEP_UNREAD_DAYS" => unread_days})
      counts = Maintenance::Cleanup.run(settings: settings)
      {counts["read"], counts["unread"]}.should eq(read_days == "10" ? {1, 0} : {0, 1})
      Feeds::UserEntry.all.map(&.entry!.guid!).should eq [read_days == "10" ? "unread-10" : "read-20"]
    end
  end

  it "keeps an unreferenced entry still in the feed, so the next fetch inserts nothing, and deletes one that left" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("stays") + SpecFeeds.item("leaves")), Time.utc - 1.hour)
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("stays")), Time.utc)
    Feeds::UserEntry.all.update(read: true, updated_at: Time.utc - 61.days)

    counts = Maintenance::Cleanup.run
    counts["read"].should eq 2
    counts["entries"].should eq 1
    feed.entries.pluck(:guid).flatten.should eq ["stays"]

    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("stays")))
    feed.entries.count.should eq 1
    Feeds::UserEntry.all.count.should eq 0 # the user does not get it back as new
  end

  it "deletes an unused feed with its entries and keeps a used one" do
    user = SpecAccounts.create_user("user@example.test")
    unused = SpecFeeds.feed("https://unused.test/feed")
    subscribed = SpecFeeds.feed("https://subscribed.test/feed")
    starred_only = SpecFeeds.feed("https://starred.test/feed")
    [unused, subscribed, starred_only].each { |feed| Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a"))) }
    SpecFeeds.subscribe(user, subscribed)
    SpecFeeds.user_entry(user, starred_only.entries.get!, starred: true, read: true) # kept from an unsubscribe

    counts = Maintenance::Cleanup.run
    counts["feeds"].should eq 1
    Feeds::Feed.all.order(:id).pluck(:id).flatten.should eq [subscribed.pk, starred_only.pk]
    Feeds::Entry.filter(feed_id: unused.pk).exists?.should be_false
    Feeds::Entry.all.count.should eq 2
  end

  it "re-checks each row when it deletes it: a row starred or a session renewed after the select stays" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    row = SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "old"), read: true)
    Feeds::UserEntry.filter(pk: row.pk).update(updated_at: Time.utc - 61.days)
    session = Accounts::Session.create!(key_digest: Digest::SHA256.hexdigest("s"), data: "{}", expires_at: Time.utc - 1.second)
    selects = 0
    SpecInterleave.at(:cleanup_selected) do
      case selects += 1
      when 1 then Feeds::UserEntry.get!(pk: row.pk).star!                                        # the read rows
      when 2 then Accounts::Session.filter(pk: session.pk).update(expires_at: Time.utc + 1.hour) # the sessions
      end
    end

    counts = Maintenance::Cleanup.run
    {counts["read"], counts["sessions"]}.should eq({0, 0})
    selects.should eq 2
    Feeds::UserEntry.get!(pk: row.pk).starred.should be_true
    Accounts::Session.filter(pk: session.pk).exists?.should be_true
  end

  it "deletes every unused feed, not only the first 1,000" do
    now = Time.utc
    1001.times { |n| Feeds::Queries.insert_feed("https://unused.test/#{n}", "unused.test/#{n}", "Unused", now, now) }
    Maintenance::Cleanup.run["feeds"].should eq 1001
    Feeds::Feed.all.count.should eq 0
  end

  it "walks on past a batch of unreferenced entries in which nothing could be deleted" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    now = Time.utc
    ids = (0..1000).map { |n| SpecFeeds.entry(feed, "e#{n}", last_seen_at: now - 1.hour).pk! }
    Feeds::Feed.filter(pk: feed.pk).update(last_parsed_at: now)
    first = true
    SpecInterleave.at(:cleanup_entries_selected) do
      # The feed's next document lists the 1,000 entries selected first: none of them may go.
      Feeds::Entry.filter(pk__in: ids.first(1000)).update(last_seen_at: now + 1.minute) if first
      first = false
    end

    Maintenance::Cleanup.run["entries"].should eq 1
    Feeds::Entry.filter(pk: ids.last).exists?.should be_false
    Feeds::Entry.all.count.should eq 1000
  end

  it "deletes expired sessions and invitations" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    now = Time.utc
    {now - 1.second => "old", now + 1.hour => "new"}.each do |expires, name|
      Accounts::Session.create!(key_digest: Digest::SHA256.hexdigest(name), data: "{}", expires_at: expires)
      Accounts::Invitation.create!(token_digest: Digest::SHA256.hexdigest(name), created_by: admin, expires_at: expires)
    end
    counts = Maintenance::Cleanup.run(now)
    {counts["sessions"], counts["invitations"]}.should eq({1, 1})
    Accounts::Session.all.pluck(:key_digest).flatten.should eq [Digest::SHA256.hexdigest("new")]
    Accounts::Invitation.all.pluck(:token_digest).flatten.should eq [Digest::SHA256.hexdigest("new")]
  end

  it "deletes in batches of 1,000 and gives the free pages back on SQLite" do
    user = SpecAccounts.create_user("user@example.test")
    read_rows(user, SpecFeeds.feed, 2200, 61.days)
    Feeds::Ingest.store(SpecFeeds.feed("https://unused.test/feed"), SpecFeeds.rss((1..200).map { |n| SpecFeeds.item("u#{n}", body: "x" * 2000) }.join))
    Feeds::Feed.filter(url_key: "unused.test/feed").get!.entries.filter(guid__startswith: "u1").delete(raw: true)
    Hedgerow::DB::Dialect.free_pages.should be > 0 if free_list? # deleted rows leave free pages behind

    Log.capture("hedgerow.cleanup", :debug) do |logs|
      Maintenance::Cleanup.run["read"].should eq 2200
      logs.next(:debug, "user_entries: 1000").next(:debug, "user_entries: 1000").next(:debug, "user_entries: 200")
    end
    Feeds::UserEntry.all.count.should eq 0
    Hedgerow::DB::Dialect.incremental?.should be_true
    Hedgerow::DB::Dialect.free_pages.should eq 0
  end

  it "registers its commands with bin/manage" do
    commands = Marten::CLI::Manage.registry.to_h { |klass| {klass.command_name, klass} }
    commands["worker"]?.should eq Fetching::WorkerCommand
    commands["vacuum"]?.should eq Maintenance::Vacuum
    commands["resanitize"]?.should eq Feeds::Resanitize
  end

  it "turns a database created without incremental vacuum into one with it" do
    Hedgerow::DB::Dialect.disable_incremental_for_specs!
    Hedgerow::DB::Dialect.incremental?.should eq !free_list? # SQLite: off now
    run_command(Maintenance::Vacuum)
    Hedgerow::DB::Dialect.incremental?.should be_true
  end

  it "runs a full VACUUM with bin/manage vacuum on SQLite and nothing on PostgreSQL" do
    output = run_command(Maintenance::Vacuum)
    if free_list?
      output.should eq "Vacuumed the SQLite database.\n"
      Hedgerow::DB::Dialect.incremental?.should be_true
    else
      output.should eq "PostgreSQL: nothing to do, autovacuum handles it.\n"
    end
  end
end
