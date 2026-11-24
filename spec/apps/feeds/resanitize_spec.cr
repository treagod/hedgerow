require "../../spec_helper"

describe Feeds::Resanitize do
  it "rewrites stored content with the current sanitizer and drops what it refuses" do
    feed = SpecFeeds.feed("https://example.test/feed.xml")
    dirty = SpecFeeds.entry(feed, "dirty", url: "https://example.test/posts/1",
      content_html: %(<p onclick="x()">Hi <a href="/about">there</a><script>bad()</script></p>))
    clean = SpecFeeds.entry(feed, "clean", content_html: Fetching::Sanitizer.clean("<p>Fine</p>", feed.url!))
    refused = SpecFeeds.entry(feed, "refused", content_html: "<p>refuse me</p>")
    empty = SpecFeeds.entry(feed, "empty")
    Fetching::Sanitizer.after_pass2_for_specs!(->(html : String) { html.includes?("refuse me") ? html + "<p" : html })

    output = IO::Memory.new
    Feeds::Resanitize.new(options: [] of String, stdout: output, stderr: output, exit_raises: true).handle
    output.to_s.should eq "Rewrote the content of 2 entries.\n"

    dirty.reload.content_html.should eq %(<p>Hi <a href="https://example.test/about" rel="noopener noreferrer nofollow" target="_blank">there</a></p>)
    clean.reload.content_html.should eq "<p>Fine</p>"
    refused.reload.content_html.should be_nil
    empty.reload.content_html.should be_nil
  end

  it "leaves content alone that a fetch changed while it ran" do
    feed = SpecFeeds.feed("https://example.test/feed.xml")
    entry = SpecFeeds.entry(feed, "e", content_html: %(<p onclick="x()">old</p>), content_hash: "old")
    Fetching::Sanitizer.after_pass2_for_specs!(->(html : String) do
      Feeds::Entry.filter(pk: entry.pk).update(content_html: "<p>new</p>", content_hash: "new") if html.includes?("old")
      html
    end)

    output = IO::Memory.new
    Feeds::Resanitize.new(options: [] of String, stdout: output, stderr: output, exit_raises: true).handle
    output.to_s.should eq "Rewrote the content of 0 entries.\n"
    entry.reload.content_html.should eq "<p>new</p>"
  end
end
