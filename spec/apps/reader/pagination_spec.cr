require "../../spec_helper"

private def titles(content : String) : Array(String)
  content.scan(%r{<h2 class="article-preview-title">([^<]*)</h2>}).map(&.[1])
end

# The page's "Load more" frame: its id and URL (HTML-unescaped), or nil on the last page.
private def more(content : String) : {String, String}?
  match = content.match(%r{<turbo-frame id="(list-after-\d+)" class="app-list-more" loading="lazy" src="([^"]+)">}) || return
  {match[1], HTML.unescape(match[2])}
end

describe "Pagination (ADR-0003)" do
  it "pages through 75 entries with one timestamp by the cursor, without gaps or repeats" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    at = Time.utc - 1.hour
    75.times { |i| SpecFeeds.user_entry(user, SpecFeeds.entry(feed, "t#{i}", at, title: "t#{i}")) }
    browser = Browser.new.sign_in_as(user)

    seen = [] of String
    url = "/unread"
    frame = nil
    loop do
      response = browser.get(url)
      response.status.should eq 200
      content = response.content
      # A later page answers into the frame the previous page's "Load more" named.
      content.should contain %(<turbo-frame id="#{frame}">) if frame
      seen.concat(titles(content))
      next_page = more(content) || break
      frame, url = next_page
      url.should match %r{\A/unread\?before=#{at.to_unix},\d+\z}
    end
    seen.should eq (0...75).map { |i| "t#{74 - i}" } # newest id first; each title once
    seen.size.should eq 75
    # The last page (15 rows) has no "Load more"; neither has a later page that comes up empty.
    browser.get("/unread?before=#{at.to_unix},1").content.should_not contain "Load more"
  end

  it "carries show=all and the open entry along, and the link works without JavaScript" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    subscription = SpecFeeds.subscribe(user, feed)
    now = Time.utc
    entries = (0...35).map { |i| SpecFeeds.entry(feed, "e#{i}", now - i.minutes, title: "e#{i}").tap { |e| SpecFeeds.user_entry(user, e, read: i.odd?) } }
    browser = Browser.new.sign_in_as(user)

    content = browser.get("/feeds/#{subscription.id}/entries/#{entries[0].id}?show=all").content
    _, url = more(content).not_nil!
    url.should match %r{\A/feeds/#{subscription.id}\?before=\d+,\d+&show=all&current=#{entries[0].id}\z}
    content.should contain %(<a class="button button-secondary" href="#{HTML.escape(url)}">Load more</a>)
    # The next page itself: the remaining five rows, read ones too.
    titles(browser.get(url).content).should eq ["e30", "e31", "e32", "e33", "e34"]

    # On a list URL, current= is carried as it came.
    _, url = more(browser.get("/all?current=#{entries[0].id}").content).not_nil!
    url.should end_with "&current=#{entries[0].id}"
    # Fewer rows than a page: no "Load more".
    more(browser.get("/feeds/#{subscription.id}").content).should be_nil
  end

  it "offers Load more only when another row exists, and a page past the end links back to the list" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    now = Time.utc
    entries = (0...60).map { |i| SpecFeeds.entry(feed, "e#{i}", now - i.minutes, title: "e#{i}").tap { |e| SpecFeeds.user_entry(user, e) } }
    browser = Browser.new.sign_in_as(user)

    # 60 rows: two full pages and no third.
    _, url = more(browser.get("/unread").content).not_nil!
    second = browser.get(url).content
    titles(second).size.should eq 30
    more(second).should be_nil
    # Without JavaScript, Mark all read on the second page returns to the list, not to its cursor.
    second.should contain %(<input type="hidden" name="next" value="/unread">)

    # Exactly 30 rows: one page.
    entries[30..].each { |entry| user.user_entries.filter(entry_id: entry.id).update(read: true, updated_at: now) }
    more(browser.get("/unread").content).should be_nil
    # An entry opened from them that sorts after the page still gets a card, on a page of its own.
    content = browser.get("/unread?current=#{entries[45].id}").content
    titles(content).size.should eq 30
    _, url = more(content).not_nil!
    titles(browser.get(url).content).should eq ["e45"]

    # The cursor of a page whose rows were read meanwhile: a note and the way back.
    page = browser.get("/unread?before=#{(now - 1.day).to_unix},1").content
    titles(page).should be_empty
    page.should contain "No more articles here."
    page.should contain %(<a class="button button-secondary" href="/unread">Back to the start of the list</a>)
  end

  it "answers 400 for a malformed cursor" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    {"abc", "1700000000", "1700000000,x", ",1", "1,2,3"}.each do |cursor|
      browser.get("/all?before=#{URI.encode_www_form(cursor)}").status.should eq(400), cursor
    end
  end
end
