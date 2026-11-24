require "xml"

module Feeds
  # OPML import and export (ADR-0017 limits, ADR-0027 names and limits, ADR-0029 export).
  module Opml
    MAX_OUTLINES = 2000
    MAX_DEPTH    =    3

    # The message is for the user.
    class Error < Exception
      def initialize(key : String, **args)
        super(I18n.t(key, **args))
      end
    end

    record Outline, url : String, name : String?, folder : String?
    record Document, outlines : Array(Outline), folders : Array(String)
    record Report, imported : Int32, skipped : Int32, skipped_folders : Array(String)

    CHUNK = 100 # outlines per write transaction (ADR-0005: short transactions)

    # Subscribes *user* to the feeds of an OPML document without fetching them: a new feed is only
    # due (ADR-0007). Duplicates, invalid URLs and outlines over the subscription limit are skipped;
    # folders over the folder limit are not created and their feeds are imported without one.
    def self.import(user : Accounts::User, data : String | Bytes) : Report
      document = parse(data)
      outlines = document.outlines
      now = Time.utc
      known = user.subscriptions.join(:feed).pluck("feed__url_key").map(&.[0].as(String)).to_set
      fresh = [] of {Outline, String, String}
      outlines.each do |outline|
        url = FeedURL.normalize(outline.url) || next
        key = FeedURL.key(url)
        fresh << {outline, url, key} if known.add?(key)
      end

      folder_ids = {} of String => Int64?
      skipped_folders = [] of String
      document.folders.uniq.each do |name| # empty folders too, so an export comes back whole
        folder, _ = Folder.find_or_create(user, name, now)
        skipped_folders << name unless folder
        folder_ids[name] = folder.try(&.pk!.as(Int64))
      end

      Hedgerow::Checkpoint.reach(:opml_ready)
      user_id = user.pk!.as(Int64)
      imported = 0
      fresh.each_slice(CHUNK) do |chunk|
        count = 0
        Hedgerow::DB::Dialect.retry_busy do
          count = 0
          Feed.transaction do
            # The limit again under the user's lock: another import or form may have added some.
            room = {Subscribe.reserve(user_id), 0}.max
            # Feed locks in url_key order, so two imports that share feeds cannot deadlock.
            chunk.first(room).sort_by(&.[2]).each do |(outline, url, key)|
              Queries.insert_feed(url, key, outline.name || URI.parse(url).host.to_s, now, now)
              feed = Feed.get!(url_key: key)
              # A feed never parsed has a placeholder title: the name is kept, and the first parse
              # clears it if the publisher uses the same title (ADR-0027).
              title = outline.name if feed.last_parsed_at.nil? || outline.name != feed.title
              folder_id = outline.folder.try { |name| folder_ids[name] }
              next unless Subscribe.add_subscription(user_id, feed.pk!.as(Int64), now, folder_id, title)
              count += 1
              # A gone feed gets another try, as "Try again" gives it (owner's decision, 2026-11-23).
              Feed.filter(pk: feed.pk, active: false).update(active: true, failure_count: 0, next_fetch_at: now, updated_at: now) unless feed.active?
            end
          end
        end
        imported += count
      end
      Report.new(imported, outlines.size - imported, skipped_folders)
    end

    # Every subscription with its folder and title (ADR-0029): folders as parent outlines.
    def self.export(user : Accounts::User) : String
      subscriptions = user.subscriptions.join(:feed).order(:id).to_a
      folders = user.folders.order(:position, :name).to_a
      XML.build(indent: "  ", encoding: "UTF-8") do |xml|
        xml.element("opml", version: "2.0") do
          xml.element("head") { xml.element("title") { xml.text I18n.t("feeds.opml.export_title") } }
          xml.element("body") do
            subscriptions.each { |s| outline(xml, s) if s.folder_id.nil? }
            folders.each do |folder|
              xml.element("outline", text: folder.name!, title: folder.name!) do
                subscriptions.each { |s| outline(xml, s) if s.folder_id == folder.pk }
              end
            end
          end
        end
      end
    end

    # The feed outlines of an OPML document, each with the name of its closest folder outline, and
    # the folder outlines in document order.
    def self.parse(data : String | Bytes) : Document
      text = decode(data.to_slice)
      # No OPML needs a DTD; XXE and billion laughs both do (as in FeedParser). Checked on the
      # decoded text, so no encoding hides one, and again on what libxml2 parsed.
      raise Error.new("feeds.opml.invalid") if text.matches?(/<!(DOCTYPE|ENTITY)/i)
      xml = XML.parse(text, Fetching::FeedParser::XML_OPTIONS)
      raise Error.new("feeds.opml.invalid") if xml.children.any?(&.type.dtd_node?)
      root = xml.first_element_child
      body = root.try { |r| elements(r).find(&.name.==("body")) if r.name == "opml" }
      raise Error.new("feeds.opml.invalid") unless body

      document = Document.new([] of Outline, [] of String)
      collect(body, 1, nil, document, 0)
      document
    rescue XML::Error
      raise Error.new("feeds.opml.invalid")
    end

    # The document as UTF-8 without its XML declaration: UTF-16 by its byte order mark or its first
    # character, otherwise the declared encoding, UTF-8 if none.
    private def self.decode(bytes : Bytes) : String
      text = if bytes[0, 2]? == Bytes[0xFF, 0xFE] || (bytes[0]? == '<'.ord && bytes[1]? == 0)
               String.new(bytes, "UTF-16LE")
             elsif bytes[0, 2]? == Bytes[0xFE, 0xFF] || (bytes[0]? == 0 && bytes[1]? == '<'.ord)
               String.new(bytes, "UTF-16BE")
             else
               head = String.new(bytes[0, {bytes.size, 200}.min]).scrub
               declared = head.match(/\A\x{FEFF}?\s*<\?xml[^>]*encoding=["']([A-Za-z0-9._-]+)["']/).try(&.[1])
               declared.nil? || declared.compare("UTF-8", case_insensitive: true) == 0 ? String.new(bytes) : String.new(bytes, declared)
             end
      raise Error.new("feeds.opml.invalid") unless text.valid_encoding?
      text.lchop('\u{FEFF}').sub(/\A\s*<\?xml[^>]*\?>/, "").lstrip
    rescue ArgumentError # an encoding iconv does not know, or bytes that are not in it
      raise Error.new("feeds.opml.invalid")
    end

    # Walks every outline below *node*, below feed outlines too; returns how many it has seen in all.
    # An outline with an `xmlUrl` attribute is a feed (an empty one is skipped on import), any
    # other named outline a folder.
    private def self.collect(node : XML::Node, depth : Int32, folder : String?, document : Document, count : Int32) : Int32
      elements(node).each do |child|
        next unless child.name == "outline"
        raise Error.new("feeds.opml.too_deep", max: MAX_DEPTH) if depth > MAX_DEPTH
        count += 1
        raise Error.new("feeds.opml.too_many", max: MAX_OUTLINES) if count > MAX_OUTLINES
        name = (child["title"]?.presence || child["text"]?.presence).try(&.strip.presence)
        if url = child["xmlUrl"]?
          document.outlines << Outline.new(url.strip, name.try(&.[0, 255]), folder)
          count = collect(child, depth + 1, folder, document, count)
        else
          name = name.try(&.[0, 100])
          document.folders << name if name
          count = collect(child, depth + 1, name || folder, document, count)
        end
      end
      count
    end

    private def self.elements(node : XML::Node) : Array(XML::Node)
      node.children.select(&.element?)
    end

    private def self.outline(xml : XML::Builder, subscription : Subscription) : Nil
      feed = subscription.feed!
      title = subscription.display_title
      attributes = {"type" => "rss", "text" => title, "title" => title, "xmlUrl" => feed.url!}
      feed.site_url.try { |site| attributes["htmlUrl"] = site }
      xml.element("outline", attributes)
    end
  end
end
