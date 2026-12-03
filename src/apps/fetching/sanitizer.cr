require "lexbor"
require "sanitize"
require "uri"

module Fetching
  # The only way content HTML enters the database (ADR-0010). Three passes, one authoritative tree:
  # 1. sanitize (libxml2) applies the allowlist;
  # 2. lexbor, an HTML5 parser, parses that output, applies the allowlist again on its own tree,
  #    rewrites links and images, and serializes; only this serialization is ever stored;
  # 3. the result is parsed once more and must serialize to the identical string.
  module Sanitizer
    # Content that cannot be cleaned safely. Phase 1.3 stores no HTML for it (the reader then shows
    # the plain-text summary with the link to the original).
    class Refused < Exception
    end

    ELEMENTS = %w(p br hr h1 h2 h3 h4 h5 h6 blockquote pre code em strong b i u s del ins sub sup mark small abbr
      cite q kbd samp var time ul ol li dl dt dd figure figcaption img a table thead tbody tfoot tr th td caption
      details summary span div).to_set
    ATTRIBUTES = {
      "a" => %w(href), "img" => %w(src alt width height), "abbr" => %w(title), "time" => %w(datetime),
      "ol" => %w(start), "th" => %w(colspan rowspan), "td" => %w(colspan rowspan), "code" => %w(class), "pre" => %w(class),
    }
    # Removed together with their content.
    DROP           = %w(script style iframe object embed form svg math template noscript base).to_set
    EMBED_HOSTS    = %w(youtube.com www.youtube.com m.youtube.com youtube-nocookie.com www.youtube-nocookie.com youtu.be
      player.vimeo.com vimeo.com).to_set
    # The attribute that holds the URL of a video or frame embed (ADR-0010: replaced by a link).
    EMBED_SOURCES  = {"iframe" => "src", "video" => "src", "embed" => "src", "object" => "data"}
    LANGUAGE_CLASS = /language-[a-z0-9+#-]+/
    LINK_REL       = "noopener noreferrer nofollow"
    SUMMARY_LENGTH = 300

    def self.clean(html : String, base_url : String) : String
      base = URI.parse(base_url)
      # NUL is never content, and libxml2's writer refuses it. HTML5 reads `<?…>` up to the first `>`
      # as a comment, and the sanitize adapter raises on processing instructions.
      input = html.delete('\0').gsub(/<\?[^>]*>/, "")
      return "" if input.blank?

      first = begin
        Pass1.new(base).process(input)
      rescue error
        raise Refused.new("pass 1: #{error.message}")
      end
      # libxml2 writes XML: `<div/>`, `<a href="…"/>`. An HTML5 parser reads `<div/>` as an open tag
      # and would swallow the siblings. Its writer escapes `<` and `>` in text and attribute values,
      # so every `/>` here ends a tag.
      first = first.gsub(%r{<([a-z][a-z0-9]*)([^<>]*?)/>}) do |_, match|
        tag = match[1]
        {"br", "hr", "img"}.includes?(tag) ? "<#{tag}#{match[2]}>" : "<#{tag}#{match[2]}></#{tag}>"
      end

      second = pass2(first, base).strip
      @@after_pass2.try { |hook| second = hook.call(second) }
      round_trip!(second)
      second
    end

    @@after_pass2 : Proc(String, String)? = nil

    # The test exception of ADR-0020: lets a spec change pass 2's result before pass 3 checks it, to
    # show that `clean` refuses unstable HTML. Never outside the test environment.
    def self.after_pass2_for_specs!(hook : Proc(String, String)?, env : Marten::Conf::Env = Marten.env) : Nil
      raise "Fetching::Sanitizer.after_pass2_for_specs! may only be called in the test environment" unless env.test?
      @@after_pass2 = hook
    end

    # Pass 3: *html* must parse and serialize to itself, or it is refused.
    def self.round_trip!(html : String) : Nil
      _, body = fragment(html)
      raise Refused.new("not stable when parsed again") unless body.inner_html == html
    end

    # Plain text: tags stripped, entities decoded, whitespace squeezed.
    def self.text(html : String) : String
      return "" if html.blank?

      _, body = fragment(html.delete('\0'))
      body.scope.to_a.each { |node| node.remove! if DROP.includes?(node.tag_name) }
      body.inner_text(join_with: ' ').gsub(/[\s ]+/, " ").strip
    end

    # The card summary (ADR-0010): plain text, at most 300 characters.
    def self.summary(html : String) : String
      text = text(html)
      text.size <= SUMMARY_LENGTH ? text : text[0, SUMMARY_LENGTH - 1] + "…"
    end

    # The link a known video host's frame is replaced with, or nil.
    def self.embed_url(src : String?, base : URI) : String?
      uri = base.resolve(src.presence.try(&.strip) || return)
      uri.to_s if {"http", "https"}.includes?(uri.scheme.try(&.downcase)) && EMBED_HOSTS.includes?(uri.host.try(&.downcase))
    rescue URI::Error
      nil
    end

    # A fragment parse, as `innerHTML` does it: returns the parser and the body holding the nodes.
    def self.fragment(html : String) : {Lexbor::Parser, Lexbor::Node}
      parser = Lexbor.new("")
      body = parser.body!
      body.inner_html = html
      {parser, body}
    end

    # Pass 2. Descendants come before their ancestors (a reversed pre-order snapshot), and the walk
    # is iterative, so deep nesting cannot overflow the stack. Kept elements are rebuilt with
    # `create_node`, which makes HTML elements with only the attributes set here. Public so a spec
    # can show it holds on its own: pass 1's output differs between libxml2 versions.
    def self.pass2(html : String, base : URI) : String
      parser, body = fragment(html)
      body.scope.to_a.reverse_each do |node|
        if node.is_text?
          crlf(node.tag_text).try { |text| node.tag_text_set(text) }
          next
        end

        tag = node.tag_name
        if DROP.includes?(tag) || (tag == "a" && textless_link?(node))
          node.remove!
        elsif ELEMENTS.includes?(tag) && (attributes = allowed_attributes(tag, node, base))
          rebuild(parser, node, tag == "h1" ? "h2" : tag, attributes)
        elsif tag == "img"
          node.remove!
        else
          unwrap(node)
        end
      end
      body.inner_html
    end

    # The attributes *node* keeps, or nil when the element goes: a link without a usable `href` is
    # unwrapped (its text stays), an image without a usable `src` or a tracking pixel is removed.
    private def self.allowed_attributes(tag : String, node : Lexbor::Node, base : URI) : Hash(String, String)?
      result = {} of String => String
      ATTRIBUTES.fetch(tag) { [] of String }.each do |name|
        value = node.attribute_by(name) || next
        case name
        when "href"
          url(value, base, {"http", "https", "mailto"}).try { |url| result[name] = url }
        when "src"
          url(value, base, {"http", "https"}).try { |url| result[name] = url }
        when "width", "height", "colspan", "rowspan"
          number(value).try { |digits| result[name] = digits }
        when "start"
          number(value, signed: true).try { |digits| result[name] = digits }
        when "class"
          classes = value.split.select { |c| c.matches?(/\A#{LANGUAGE_CLASS}\z/) }
          result[name] = classes.join(' ') unless classes.empty?
        else
          result[name] = crlf(value) || value
        end
      end

      case tag
      when "a"
        return unless result.has_key?("href")
        result["rel"] = LINK_REL
        result["target"] = "_blank"
      when "img"
        return unless result.has_key?("src")
        return if {result["width"]?, result["height"]?}.any? { |size| size && (size.to_i? || 2) <= 1 }
        result["loading"] = "lazy"
        result["decoding"] = "async"
      end
      result
    end

    # An absolute URL with one of *schemes*, resolved against *base*, as a browser would read
    # *value*: tabs and newlines removed, leading and trailing control characters and spaces trimmed.
    def self.url(value : String, base : URI, schemes) : String?
      value = value.gsub(/[\t\n\r]/, "").gsub(/\A[\x00-\x20]+|[\x00-\x20]+\z/, "")
      return if value.empty? # pass 1 empties a URL it refuses; it must not become the base URL

      uri = base.resolve(value)
      scheme = uri.scheme.try(&.downcase)
      return unless scheme && schemes.includes?(scheme)
      return if scheme != "mailto" && uri.host.presence.nil?

      uri.to_s
    rescue URI::Error
      nil
    end

    # A width, height or span as HTML reads it: leading space skipped, the digits up to the first
    # other character ("1px" is 1). Nil for a percentage, which is no pixel count.
    def self.number(value : String, signed : Bool = false) : String?
      value[signed ? /\A\s*(-?\d+)/ : /\A\s*(\d+)/, 1]? unless value.includes?('%')
    end

    # *text* with CR and CRLF turned into LF, or nil when it has no CR. The parser does that to raw
    # text, but `&#13;` (WordPress writes it) puts a CR into the tree, the serializer writes it raw,
    # and the next parse would turn it into LF: pass 3 would refuse the entry.
    private def self.crlf(text : String) : String?
      text.gsub(/\r\n?/, "\n") if text.includes?('\r')
    end

    # A link nothing of which shows: a heading's permalink whose icon (an `svg`) is gone, or nothing
    # inside at all. Its URL would otherwise become its text below, which only an embed (marked by
    # Pass1) should get. Also the text such a permalink got before (stored HTML, `resanitize`): its
    # own URL with a fragment, inside a heading.
    private def self.textless_link?(node : Lexbor::Node) : Bool
      return false if node.attribute_by("data-hedgerow-embed")
      text = node.children.to_a
      return true if text.all? { |child| child.is_text? && child.tag_text.blank? }
      href = node.attribute_by("href") || return false
      href.includes?('#') && text.size == 1 && text.first.is_text? && text.first.tag_text.strip == href &&
        node.parents.any? { |parent| parent.tag_name.matches?(/\Ah[1-6]\z/) }
    end

    private def self.rebuild(parser : Lexbor::Parser, node : Lexbor::Node, tag : String, attributes : Hash(String, String)) : Nil
      element = parser.create_node(tag)
      attributes.each { |name, value| element[name] = value }
      node.children.to_a.each do |child|
        child.remove!
        element.append_child(child)
      end
      # The parser drops one newline right after <pre> and the serializer does not write it back,
      # so leading newlines would not survive pass 3.
      if tag == "pre" && (first = element.child) && first.is_text?
        first.tag_text_set(first.tag_text.lstrip('\n'))
      end
      # A video or frame embed from a known host became an empty link (Pass1); its URL is its text.
      if tag == "a" && element.child.nil?
        element.append_child(parser.create_text_node(attributes["href"]))
      end
      node.insert_before(element)
      node.remove!
    end

    private def self.unwrap(node : Lexbor::Node) : Nil
      node.children.to_a.each do |child|
        child.remove!
        node.insert_before(child)
      end
      node.remove!
    end

    # Pass 1 policy: ADR-0010's allowlist on libxml2's tree.
    private class Pass1 < Sanitize::Policy::HTMLSanitizer
      def initialize(@base : URI)
        super(ELEMENTS.to_h { |tag| {tag, ATTRIBUTES.fetch(tag) { [] of String }.to_set} })
        self.add_rel_nofollow = false
        self.add_rel_noopener = false
        self.uri_sanitizer = Sanitize::URISanitizer.new(Set{"http", "https", "mailto"})
        valid_classes << LANGUAGE_CLASS
      end

      def transform_tag(name : String, attributes : Hash(String, String)) : String | CONTINUE | STOP
        if (source = EMBED_SOURCES[name]?) && (href = Sanitizer.embed_url(attributes[source]?, @base))
          attributes.clear
          attributes["href"] = href
          attributes["data-hedgerow-embed"] = "" # pass 2 gives it its URL as text, and drops it
          return "a"
        end
        return STOP if DROP.includes?(name)
        # A link its author hid from assistive technology (a heading's "#" or icon permalink): it goes
        # with its content.
        return STOP if name == "a" && attributes["aria-hidden"]?.try(&.strip.downcase) == "true"

        # The shard drops "1px"; read it as pass 2 does, so a tracking pixel keeps its size.
        {"width", "height"}.each do |size|
          attributes[size]?.try { |value| (digits = Sanitizer.number(value)) ? (attributes[size] = digits) : attributes.delete(size) }
        end
        result = super
        result == "h1" ? "h2" : result
      end

      # The URL stays as written once its scheme passes; pass 2 resolves and checks it again. The
      # shard's default re-encodes the path, which would change the original URL.
      def transform_uri(tag, attributes, attribute, uri : URI) : String?
        if sanitizer = uri_sanitizer
          uri = sanitizer.sanitize(uri) || return
        end
        uri.to_s
      end
    end
  end
end
