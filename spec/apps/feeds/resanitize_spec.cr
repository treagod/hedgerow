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
    output.to_s.should eq "Rewrote the content of 2 entries and the full text of 0.\n"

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
    output.to_s.should eq "Rewrote the content of 0 entries and the full text of 0.\n"
    entry.reload.content_html.should eq "<p>new</p>"
  end

  it "rewrites stored full text too, and a refused one is no full text any more (ADR-0010)" do
    feed = SpecFeeds.feed("https://example.test/feed.xml")
    dirty = SpecFeeds.entry(feed, "dirty", url: "https://example.test/posts/1", extraction_status: "ok",
      extracted_html: %(<p onclick="x()">Hi <a href="/about">there</a><script>bad()</script></p>))
    clean = SpecFeeds.entry(feed, "clean", extraction_status: "ok", extracted_html: "<p>Fine</p>")
    refused = SpecFeeds.entry(feed, "refused", extraction_status: "ok", extracted_html: "<p>refuse me</p>")
    Fetching::Sanitizer.after_pass2_for_specs!(->(html : String) { html.includes?("refuse me") ? html + "<p" : html })

    output = IO::Memory.new
    Feeds::Resanitize.new(options: [] of String, stdout: output, stderr: output, exit_raises: true).handle
    output.to_s.should eq "Rewrote the content of 0 entries and the full text of 2.\n"

    dirty.reload.extracted_html.should eq %(<p>Hi <a href="https://example.test/about" rel="noopener noreferrer nofollow" target="_blank">there</a></p>)
    dirty.extraction_status.should eq "ok"
    clean.reload.extracted_html.should eq "<p>Fine</p>"
    refused.reload.extracted_html.should be_nil
    refused.extraction_status.should eq "failed"
  end

  it "leaves the status of full text that became pending again while it ran" do
    feed = SpecFeeds.feed("https://example.test/feed.xml")
    dirty = SpecFeeds.entry(feed, "dirty", url: "https://example.test/posts/1", extraction_status: "ok",
      extracted_html: %(<p onclick="x()">Hi</p>))
    refused = SpecFeeds.entry(feed, "refused", extraction_status: "ok", extracted_html: "<p>refuse me</p>")
    # An ingest marks both pending again (ADR-0007) while the sanitizer works on their text.
    Fetching::Sanitizer.after_pass2_for_specs!(->(html : String) do
      Feeds::Entry.filter(pk__in: [dirty.pk, refused.pk]).update(extraction_status: "pending")
      html.includes?("refuse me") ? html + "<p" : html
    end)

    output = IO::Memory.new
    Feeds::Resanitize.new(options: [] of String, stdout: output, stderr: output, exit_raises: true).handle
    dirty.reload.extracted_html.should eq "<p>Hi</p>"
    dirty.extraction_status.should eq "pending"
    refused.reload.extracted_html.should be_nil
    refused.extraction_status.should eq "pending"
  end
end
