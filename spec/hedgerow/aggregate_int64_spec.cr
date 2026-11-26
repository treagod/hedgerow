require "../spec_helper"

# src/ext/marten_query_aggregate_int64.cr: `maximum` and `minimum` of a big_int column are exact Int64.
describe "Marten aggregates of big_int columns" do
  it "answers the largest and smallest id as an exact Int64, above Int32::MAX and 2^53" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    small = SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "small"))
    big = 2_i64 ** 53 + 1 # a Float64 cannot hold it: Marten's own parse answers 2^53
    Feeds::UserEntry.create!(id: big, user: user, entry: SpecFeeds.entry(feed, "big"), feed_id: feed.id, published_at: Time.utc)

    maximum = user.user_entries.all.maximum(:id)
    maximum.should be_a(Int64)
    maximum.should eq big
    user.user_entries.all.minimum(:id).should eq small.id
    user.user_entries.all.minimum(:id).should be_a(Int64)
    user.user_entries.all.filter(id: 0).maximum(:id).should be_nil
    user.user_entries.all.none.maximum(:id).should be_nil
  end
end
