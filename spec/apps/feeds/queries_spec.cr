require "../../spec_helper"

describe "Sidebar counts" do
  it "counts the user's unread rows per feed and sums them per folder and for Unread" do
    user = SpecAccounts.create_user("user@example.test")
    other = SpecAccounts.create_user("other@example.test")
    news = SpecFeeds.feed("https://news.example/feed.xml", title: "News")
    blog = SpecFeeds.feed("https://blog.example/feed.xml", title: "Blog")
    quiet = SpecFeeds.feed("https://quiet.example/feed.xml", title: "Quiet", failure_count: 10)
    folder = Feeds::Folder.create!(user: user, name: "Reading")
    SpecFeeds.subscribe(user, news, folder: folder)
    SpecFeeds.subscribe(user, blog, folder: folder)
    SpecFeeds.subscribe(user, quiet)
    SpecFeeds.subscribe(other, news)
    3.times { |i| SpecFeeds.user_entry(user, SpecFeeds.entry(news, "n#{i}")) }
    SpecFeeds.user_entry(user, SpecFeeds.entry(news, "read"), read: true, starred: true)
    SpecFeeds.user_entry(user, SpecFeeds.entry(blog, "b"))
    SpecFeeds.user_entry(other, SpecFeeds.entry(news, "theirs"))

    Feeds::Queries.unread_counts(user.id!.to_i64).should eq({news.id!.to_i64 => 3_i64, blog.id!.to_i64 => 1_i64})

    sidebar = Feeds::Sidebar.build(user, user.subscriptions.join(:feed).to_a, "/feeds/1/entries/7?show=all")
    sidebar[:scopes].map { |s| {s[:kind], s[:count]} }.should eq [{"unread", 4}, {"starred", 1}, {"today", 0}, {"all", 0}]
    sidebar[:folders].map { |f| {f[:name], f[:count], f[:feeds].map(&.[:title])} }.should eq [{"Reading", 4, ["Blog", "News"]}]
    sidebar[:feeds].map { |f| {f[:title], f[:count], f[:problem]} }.should eq [{"Quiet", 0, true}]
    sidebar[:folders][0][:feeds].map(&.[:problem]).should eq [false, false]
  end

  it "marks the list the page belongs to as current" do
    user = SpecAccounts.create_user("user@example.test")
    subscription = SpecFeeds.subscribe(user, SpecFeeds.feed)
    sidebar = Feeds::Sidebar.build(user, user.subscriptions.join(:feed).to_a, "/feeds/#{subscription.id}/entries/7?show=all")
    sidebar[:feeds].map(&.[:current]).should eq [true]
    sidebar[:scopes].map(&.[:current]).should eq [false, false, false, false]
    Feeds::Sidebar.build(user, [] of Feeds::Subscription, "/starred")[:scopes].map(&.[:current]).should eq [false, true, false, false]
  end
end
