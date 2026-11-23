require "digest/sha256"
require "html"
require "json"
require "lexbor"
require "uri"
require "xml"
require "./sanitizer"

module Fetching
  # RSS 2.0, RSS 1.0, Atom 1.0 and JSON Feed 1.x into one struct (ADR-0008). Takes the text
  # `SafeHTTP::Result#text` decoded and the feed URL after redirects.
  module FeedParser
    class NotAFeed < Exception
    end

    record Feed, title : String, site_url : String?, language : String?, entries : Array(Entry)

    # `content_html` and `summary` are HTML as the feed has them; Phase 1.3 runs them through
    # `Sanitizer.clean(html, base_url)`. `published_at` is nil when the feed has no readable date,
    # and it may lie in the future.
    record Entry, guid : String, url : String?, title : String, author : String?, content_html : String?,
      summary : String?, published_at : Time?, image_url : String?, base_url : String

    MAX_ENTRIES = 200 # ADR-0025
    MAX_GUID    = 512 # ADR-0006
    HTTP        = {"http", "https"}

    # Without the trailing slash: feeds write the media namespace both ways, so hrefs are compared
    # with it chopped off.
    ATOM    = "http://www.w3.org/2005/Atom"
    RSS1    = "http://purl.org/rss/1.0"
    RDF     = "http://www.w3.org/1999/02/22-rdf-syntax-ns#"
    CONTENT = "http://purl.org/rss/1.0/modules/content"
    DC      = "http://purl.org/dc/elements/1.1"
    MEDIA   = "http://search.yahoo.com/mrss"

    # No RECOVER (broken XML is not a feed), no NOENT (entities are not substituted), no network.
    XML_OPTIONS = XML::ParserOptions::NONET | XML::ParserOptions::NOERROR | XML::ParserOptions::NOWARNING

    # One item as its format has it, before URLs, guid and image are worked out.
    private record Item, guid : String?, link : String?, title : String, author : String?, content : String?,
      summary : String?, published : Time?, images : Array(String)

    def self.parse(text : String, feed_url : URI) : Feed
      text = text.lchop('﻿').lstrip
      text.starts_with?('{') ? json(text, feed_url) : xml(text, feed_url)
    end

    private def self.xml(text : String, feed_url : URI) : Feed
      # XXE and billion laughs both need an entity declaration, and no feed needs one. A literal
      # `<!ENTITY` outside a comment or CDATA section can only be one, so a plain search is enough.
      raise NotAFeed.new("entity declaration") if text.includes?("<!ENTITY")
      # The text is UTF-8 already; a declared encoding would make libxml2 decode it a second time.
      text = text.sub(/\A(<\?xml[^>]*?)\s+encoding\s*=\s*(["'])[^"']*\2/, "\\1")
      root = XML.parse(text, XML_OPTIONS).first_element_child || raise NotAFeed.new("no root element")

      case {root.name, namespace(root)}
      when {"rss", nil}
        channel = child(root, "channel", nil) || raise NotAFeed.new("<rss> without <channel>")
        rss(channel, children(channel, "item", nil), nil, feed_url)
      when {"RDF", RDF}
        channel = child(root, "channel", RSS1) || raise NotAFeed.new("RDF without <channel>")
        rss(channel, children(root, "item", RSS1), RSS1, feed_url)
      when {"feed", ATOM}
        atom(root, feed_url)
      else
        raise NotAFeed.new("root element <#{root.name}>")
      end
    rescue error : XML::Error
      raise NotAFeed.new(error.message)
    end

    private def self.rss(channel : XML::Node, items : Array(XML::Node), ns : String?, feed_url : URI) : Feed
      entries = items.map do |item|
        guid = child(item, "guid", ns)
        link = text(child(item, "link", ns))
        # A guid is a permalink unless it says otherwise (RSS 2.0).
        if link.nil? && guid && guid["isPermaLink"]? != "false"
          link = text(guid).try { |value| value if value.matches?(%r{\Ahttps?://}i) }
        end
        description = text(child(item, "description", ns))
        Item.new(
          guid: text(guid), link: link, title: squeeze(text(child(item, "title", ns))),
          author: text(child(item, "creator", DC)) || text(child(item, "author", ns)),
          content: text(child(item, "encoded", CONTENT)) || description, summary: description,
          published: date(text(child(item, "pubDate", ns)) || text(child(item, "date", DC))),
          images: media_images(item) + urls(children(item, "enclosure", ns).select { |e| image?(e) }, "url"))
      end
      language = text(child(channel, "language", ns)) || text(child(channel, "language", DC))
      build(squeeze(text(child(channel, "title", ns))), text(child(channel, "link", ns)), language, entries, feed_url)
    end

    private def self.atom(root : XML::Node, feed_url : URI) : Feed
      feed_author = text(child(child(root, "author", ATOM), "name", ATOM))
      entries = children(root, "entry", ATOM).map do |entry|
        links = children(entry, "link", ATOM)
        Item.new(
          guid: text(child(entry, "id", ATOM)), link: alternate(links), title: atom_title(child(entry, "title", ATOM)),
          author: text(child(child(entry, "author", ATOM), "name", ATOM)) || feed_author,
          content: atom_html(child(entry, "content", ATOM)), summary: atom_html(child(entry, "summary", ATOM)),
          published: date(text(child(entry, "published", ATOM)) || text(child(entry, "updated", ATOM))),
          images: media_images(entry) + urls(links.select { |l| l["rel"]? == "enclosure" && image?(l) }, "href"))
      end
      build(atom_title(child(root, "title", ATOM)), alternate(children(root, "link", ATOM)), root["lang"]?.presence,
        entries, feed_url)
    end

    private def self.json(text : String, feed_url : URI) : Feed
      feed = JSON.parse(text)
      unless string(feed, "version").try(&.starts_with?("https://jsonfeed.org/version/1"))
        raise NotAFeed.new("JSON without a JSON Feed version")
      end
      items = feed.as_h?.try(&.["items"]?).try(&.as_a?) || raise NotAFeed.new("JSON Feed without items")

      feed_author = json_author(feed)
      entries = items.map do |item|
        id = item.as_h?.try(&.["id"]?)
        Item.new(
          guid: id.try { |value| value.as_s? || value.as_i64?.try(&.to_s) }.try(&.strip),
          link: string(item, "url") || string(item, "external_url"), title: squeeze(string(item, "title")),
          author: json_author(item) || feed_author,
          content: string(item, "content_html") || string(item, "content_text").try { |t| HTML.escape(t) },
          summary: string(item, "summary").try { |t| HTML.escape(t) }, # plain text in JSON Feed
          published: date(string(item, "date_published") || string(item, "date_modified")),
          images: [string(item, "image")].compact)
      end
      build(squeeze(string(feed, "title")), string(feed, "home_page_url"), string(feed, "language"), entries, feed_url)
    rescue error : JSON::ParseException
      raise NotAFeed.new(error.message)
    end

    # URLs, guid, image and the 200-newest cut, the same for every format.
    private def self.build(title : String, site : String?, language : String?, items : Array(Item), feed_url : URI) : Feed
      site_url = site.try { |value| Sanitizer.url(value, feed_url, HTTP) }
      fallback = site_url ? URI.parse(site_url) : feed_url
      entries = items.map { |item| entry(item, fallback) }
      # Newest first; an entry without a date counts as newest, because Phase 1.3 dates it when it
      # first sees it. Ties keep the feed's order.
      newest = entries.each_with_index.to_a.sort_by! do |entry, index|
        {-(entry.published_at.try(&.to_unix_ms) || Int64::MAX), index}
      end
      Feed.new(title: title, site_url: site_url, language: language,
        entries: newest.first(MAX_ENTRIES).map(&.[0]))
    end

    # Relative URLs resolve against the entry URL; when it is missing or relative, against the site
    # URL; when that is missing too, against the feed URL (ADR-0008).
    private def self.entry(item : Item, fallback : URI) : Entry
      link = item.link
      url = link.try { |value| Sanitizer.url(value, fallback, HTTP) }
      base = url && URI.parse(link.not_nil!.strip).absolute? ? url : fallback.to_s
      base_uri = URI.parse(base)
      image = item.images.compact_map { |src| Sanitizer.url(src, base_uri, HTTP) }.first? ||
              first_image(item.content).try { |src| Sanitizer.url(src, base_uri, HTTP) }

      # ADR-0006: the feed's id, else the entry URL (as resolved, so `c` and `/c` are one entry),
      # else title and date.
      guid = item.guid.presence || url ||
             "sha256:" + Digest::SHA256.hexdigest("#{item.title}|#{item.published.try(&.to_rfc3339)}")
      guid = "sha256:" + Digest::SHA256.hexdigest(guid) if guid.size > MAX_GUID

      Entry.new(guid: guid, url: url, title: item.title, author: item.author, content_html: item.content,
        summary: item.summary, published_at: item.published, image_url: image, base_url: base)
    end

    # RFC 822 (RSS), RFC 3339 (Atom, JSON Feed, dc:date), or nil.
    private def self.date(value : String?) : Time?
      return unless value
      {Time::Format::RFC_2822, Time::Format::RFC_3339, Time::Format::ISO_8601_DATE_TIME}.each do |format|
        return format.parse(value).to_utc
      rescue Time::Format::Error | ArgumentError
      end
      nil
    end

    private def self.first_image(html : String?) : String?
      return unless html && html.matches?(/<img/i)
      Lexbor.new(html).css("img[src]").each { |img| img.attribute_by("src").presence.try { |src| return src } }
      nil
    end

    # media:thumbnail, then media:content that is an image, anywhere in the item (media:group too).
    private def self.media_images(item : XML::Node) : Array(String)
      media = item.xpath_nodes(".//*").select { |node| namespace(node) == MEDIA }
      urls(media.select(&.name.==("thumbnail")), "url") +
        urls(media.select { |node| node.name == "content" && image?(node) }, "url")
    end

    private def self.image?(node : XML::Node) : Bool
      node["medium"]? == "image" || !!node["type"]?.try(&.starts_with?("image/"))
    end

    private def self.urls(nodes : Array(XML::Node), attribute : String) : Array(String)
      nodes.compact_map(&.[attribute]?)
    end

    private def self.alternate(links : Array(XML::Node)) : String?
      links.find(&.["rel"]?.in?(nil, "alternate")).try(&.["href"]?)
    end

    # Atom text constructs as HTML: `html` as is, `xhtml` the wrapping div's content, `text` escaped.
    private def self.atom_html(node : XML::Node?) : String?
      return unless node
      case node["type"]?
      when "html"  then node.content
      when "xhtml" then node.children.find(&.element?).try(&.children.join(&.to_xml(options: XML::SaveOptions::AS_XML)))
      else              HTML.escape(node.content)
      end.try(&.strip.presence)
    end

    private def self.atom_title(node : XML::Node?) : String
      Sanitizer.text(atom_html(node) || "")
    end

    private def self.json_author(item : JSON::Any) : String?
      authors = item.as_h?.try(&.["authors"]?).try(&.as_a?)
      string(authors.try(&.first?), "name") || string(item.as_h?.try(&.["author"]?), "name")
    end

    private def self.string(any : JSON::Any?, key : String) : String?
      any.try(&.as_h?).try(&.[key]?).try(&.as_s?).try(&.strip).presence
    end

    private def self.children(node : XML::Node?, name : String, ns : String?) : Array(XML::Node)
      return [] of XML::Node unless node
      node.children.select { |child| child.element? && child.name == name && namespace(child) == ns }
    end

    private def self.child(node : XML::Node?, name : String, ns : String?) : XML::Node?
      children(node, name, ns).first?
    end

    private def self.namespace(node : XML::Node) : String?
      node.namespace.try(&.href).try(&.rchop('/'))
    end

    private def self.text(node : XML::Node?) : String?
      node.try(&.content.strip.presence)
    end

    private def self.squeeze(value : String?) : String
      (value || "").gsub(/\s+/, " ").strip
    end
  end
end
