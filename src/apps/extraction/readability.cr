# Port of the article extraction in Mozilla Readability.js 0.6.0
# (https://github.com/mozilla/readability):
#
#   Copyright (c) 2010 Arc90 Inc
#
#   Licensed under the Apache License, Version 2.0 (the "License");
#   you may not use this file except in compliance with the License.
#   You may obtain a copy of the License at
#
#       http://www.apache.org/licenses/LICENSE-2.0
#
#   Unless required by applicable law or agreed to in writing, software
#   distributed under the License is distributed on an "AS IS" BASIS,
#   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#   See the License for the specific language governing permissions and
#   limitations under the License.
#
# Modified for Hedgerow (THIRD_PARTY_NOTICES.md): only _grabArticle, _prepArticle, _prepDocument,
# _replaceBrs, _unwrapNoscriptImages and _fixRelativeUris are ported, rewritten in Crystal on
# kostya/lexbor. Changes against Readability.js:
# - class and id matching ignores utility-CSS tokens, and "mathjax" counts as maybe a candidate;
# - conditional cleaning keeps blocks that hold <pre> or a data table;
# - script, style, link, template, nav, aside, footer, button, input, select, textarea, dialog,
#   menu, svg, object, embed and noscript go before scoring, and so do hidden elements;
# - <noscript> content is not parsed again (lexbor parses without scripting, so it is elements);
# - an image with only a srcset gets its largest candidate as src, and a top-level <form> becomes
#   a <div> also when the whole page is the article (the sanitizer keeps neither srcset nor form);
# - a page over 5 MB, one lexbor refuses (src/ext/lexbor_bounded_parse.cr) or one needing more work
#   than WORK_LIMIT yields no article, and so does one with under 200 characters of text;
# - lazy-image attributes are matched without backtracking regexes.
# Not ported: the title cleanup, byline and metadata, multi-page articles, the ad and loading-word
# check, style cleanup, and removing a <br> before a <p>.

require "lexbor"
require "uri"

# ADR-0012's extractor: Readability's algorithm on lexbor. `extract` returns nil when the page holds
# no article; the pipeline (Phase 2.2) counts that as `failed`.
module Extraction::Readability
  alias Node = Lexbor::Node

  UNLIKELY       = /-ad-|ai2html|banner|breadcrumbs|combx|comment|community|cover-wrap|disqus|extra|footer|gdpr|header|legends|menu|related|remark|replies|rss|shoutbox|sidebar|skyscraper|social|sponsor|supplemental|ad-break|agegate|pagination|pager|popup|yom-remote/i
  MAYBE          = /and|article|body|column|content|main|mathjax|shadow/i
  POSITIVE       = /article|body|content|entry|hentry|h-entry|main|page|pagination|post|text|blog|story/i
  NEGATIVE       = /-ad-|hidden|^hid$| hid$| hid |^hid |banner|combx|comment|com-|contact|footer|gdpr|masthead|media|meta|outbrain|promo|related|scroll|share|shoutbox|sidebar|skyscraper|sponsor|shopping|tags|widget/i
  SHARE          = /(\b|_)(share|sharedaddy)(\b|_)/i
  VIDEO          = /\/\/(www\.)?((dailymotion|youtube|youtube-nocookie|player\.vimeo|v\.qq)\.com|(archive|upload\.wikimedia)\.org|player\.twitch\.tv)/i
  HIDDEN_STYLE   = /display\s*:\s*none|visibility\s*:\s*hidden/i
  UNLIKELY_ROLES = Set{"menu", "menubar", "complementary", "navigation", "alert", "alertdialog", "dialog"}
  DIV_TO_P       = Set{:blockquote, :dl, :div, :img, :ol, :p, :pre, :table, :ul}
  SCORE_TAGS     = Set{:section, :h2, :h3, :h4, :h5, :h6, :p, :td, :pre}
  STRIP_TAGS     = Set{:script, :style, :link, :template, :nav, :aside, :footer, :button, :input, :select, :textarea, :dialog, :menu, :svg, :object, :embed, :noscript}
  PHRASING       = Set{:abbr, :audio, :b, :bdo, :br, :button, :cite, :code, :data, :datalist, :dfn, :em, :embed, :i, :img, :input, :kbd, :label, :mark, :math, :meter, :noscript, :object, :output, :progress, :q, :ruby, :samp, :script, :select, :small, :span, :strong, :sub, :sup, :textarea, :time, :var, :wbr}
  HEADINGS       = Set{:h1, :h2, :h3, :h4, :h5, :h6}
  TITLE_HEADINGS = Set{:h1, :h2}
  EMPTY_CHECKED  = HEADINGS + Set{:div, :section, :header}
  TEXTISH        = DIV_TO_P + Set{:span, :li, :td}
  IMAGE_EXT      = /\.(jpg|jpeg|png|webp|avif|gif)/i
  CHAR_THRESHOLD = 500
  MIN_TEXT       = 200 # ADR-0012: less text than this counts as failed
  # Work for all attempts on one page together, in nodes visited; text and each parse after the first
  # count by bytes, about as fast as a visit. A page that needs more yields no article.
  # ponytail: one fixed limit for every page; raise it if real articles reach it (Phase 2.1 gate record).
  WORK_LIMIT = 10_000_000

  record Flags, strip_unlikely : Bool = true, weight_classes : Bool = true, clean_conditionally : Bool = true
  record Article, title : String, html : String, text_length : Int32

  ATTEMPTS = [Flags.new, Flags.new(strip_unlikely: false), Flags.new(strip_unlikely: false, weight_classes: false),
              Flags.new(strip_unlikely: false, weight_classes: false, clean_conditionally: false)]

  private class TooComplex < Exception
  end

  # Counts work down from the limit, and lets other fibers run about every 10 ms (release build).
  private class Budget
    YIELD_EVERY = 250_000

    def initialize(@left : Int32)
      @yield_at = @left - YIELD_EVERY
    end

    def charge(units : Int32) : Nil
      @left -= units
      raise TooComplex.new if @left < 0
      return if @left > @yield_at
      @yield_at = @left - YIELD_EVERY
      Fiber.yield
    end
  end

  # The article in *html*, the page at *url*, or nil (no article, more than 5 MB, a page lexbor
  # refuses, or more work than *work_limit*). Links and images come out absolute.
  def self.extract(html : String, url : String, work_limit : Int32 = WORK_LIMIT) : Article?
    return if html.bytesize > Fetching::SafeHTTP::FEED_BYTES
    html = html.scrub unless html.valid_encoding? # lexbor keeps invalid bytes, and Regex raises on them
    page = URI.parse(url)
    budget = Budget.new(work_limit)
    best = nil
    ATTEMPTS.each_with_index do |flags, attempt|
      article = begin
        # The first parse is bounded by lexbor's limits; parsing again counts as work.
        budget.charge(html.bytesize) if attempt > 0
        Extractor.new(html, page, flags, budget).run
      rescue TooComplex
        break # what an earlier attempt found still counts
      end
      next unless article
      best = article if best.nil? || article.text_length > best.text_length
      return article if article.text_length >= CHAR_THRESHOLD
    end
    best if best && best.text_length >= MIN_TEXT
  rescue Lexbor::LibError | URI::Error
    nil
  end

  class Extractor
    @doc : Lexbor::Parser
    @scores = {} of UInt64 => Float64
    @nodes = {} of UInt64 => Node
    @data_tables = {} of UInt64 => Bool

    def initialize(html : String, @page : URI, @flags : Flags, @budget : Budget)
      @doc = Lexbor::Parser.bounded(html) # src/ext/lexbor_bounded_parse.cr
    end

    def run : Article?
      body = @doc.body || return nil
      title = page_title
      base = document_base
      prepare(body)
      strip_unlikely(body) if @flags.strip_unlikely
      remove_title_heading(body, title)
      remove_empty(body)
      paragraphs = wrap_phrasing_and_collect(body)
      score(paragraphs)
      container = assemble(body)
      # Readability.js retags a kept <form> sibling; the sanitizer would drop it with its content.
      container.children.select { |c| c.tag_sym == :form }.each { |form| retag(form, :div) }
      clean(container)
      absolutize(container, base)
      Article.new(title, container.inner_html, text(container).size)
    ensure
      # lexbor's memory is not the GC's: free it now, not whenever a collection runs.
      @doc.free
    end

    # --- helpers -----------------------------------------------------------------

    private def key(n : Node) : UInt64
      n.@element.address
    end

    private def charge(units : Int32 = 1) : Nil
      @budget.charge(units)
    end

    # Every node below *root* in document order, one unit of work each. Iterative, and unlike
    # lexbor's Scope it does not first climb the ancestors to find where to stop, which costs
    # O(depth) per call. The block must not change the tree; collect first, then change.
    private def walk(root : Node, &) : Nil
      stop = key(root)
      node = root.child
      while node
        charge
        yield node
        if first = node.child
          node = first
          next
        end
        while node && key(node) != stop && node.next.nil?
          node = node.parent
        end
        node = node.nil? || key(node) == stop ? nil : node.next
      end
    end

    private def any_in?(root : Node, &) : Bool
      walk(root) { |n| return true if yield n }
      false
    end

    private def el?(n : Node) : Bool
      !(n.is_text? || n.is_comment?) && n.tag_sym != :_em_doctype && n.tag_sym != :_document
    end

    # The text nodes below *n*, as lexbor's `inner_text`; their bytes count as work too.
    private def text(n : Node) : String
      raw = String.build { |io| walk(n) { |c| io.write(c.tag_text_slice) if c.is_text? } }
      charge(raw.bytesize)
      raw.gsub(/\s+/, " ").strip
    end

    private def elements(root : Node) : Array(Node)
      list = [] of Node
      walk(root) { |n| list << n if el?(n) }
      list
    end

    private def tagged(root : Node, tags : Set(Symbol)) : Array(Node)
      list = [] of Node
      walk(root) { |n| list << n if tags.includes?(n.tag_sym) }
      list
    end

    private def tagged(root : Node, tag : Symbol) : Array(Node)
      list = [] of Node
      walk(root) { |n| list << n if n.tag_sym == tag }
      list
    end

    # Deviation from Readability.js (spike finding): utility-CSS tokens such as
    # "overflow-hidden", "md:hidden" or "group-[.x]:hidden" describe styling, not meaning.
    # Matched as substrings they made Readability drop every code block on a Tailwind site.
    private def semantic(value : String?) : String
      return "" if value.nil?
      value.split.reject { |t| t.includes?(':') || t.includes?('[') || t.includes?('/') || t.starts_with?("overflow-") }.join(" ")
    end

    private def match_string(n : Node) : String
      "#{semantic(n["class"]?)} #{n["id"]?}"
    end

    # Readability.js _hasAncestorTag: up to *max_depth* levels above the parent, -1 for all.
    private def ancestor?(n : Node, tag : Symbol, max_depth = 3, &) : Bool
      depth = 0
      current = n.parent
      while current
        charge
        return false if max_depth > 0 && depth > max_depth
        return true if current.tag_sym == tag && yield current
        current = current.parent
        depth += 1
      end
      false
    end

    private def ancestor?(n : Node, tag : Symbol, max_depth = 3) : Bool
      ancestor?(n, tag, max_depth) { true }
    end

    # *total* is `text(n).size`, passed in where the caller has it already.
    private def link_density(n : Node, total : Int32 = text(n).size) : Float64
      return 0.0 if total == 0
      links = tagged(n, :a).sum do |a|
        weight = a["href"]?.try { |href| href.size > 1 && href.starts_with?('#') } ? 0.3 : 1.0
        text(a).size * weight
      end
      links / total
    end

    private def text_density(n : Node, tags : Set(Symbol), total : Int32) : Float64
      return 0.0 if total == 0
      tagged(n, tags).sum { |c| text(c).size } / total
    end

    private def class_weight(n : Node) : Float64
      return 0.0 unless @flags.weight_classes
      weight = 0.0
      {semantic(n["class"]?), n["id"]?}.each do |value|
        next if value.nil? || value.empty?
        weight -= 25 if NEGATIVE.matches?(value)
        weight += 25 if POSITIVE.matches?(value)
      end
      weight
    end

    private def page_title : String
      og = @doc.css("meta[property='og:title']").first?.try(&.["content"]?)
      return og.strip if og && !og.strip.empty?
      @doc.css("title").first?.try { |t| text(t) } || ""
    end

    # What relative URLs resolve against, as in a browser: the first <base href>, resolved against
    # the page URL, when it is http or https; otherwise the page URL.
    private def document_base : URI
      href = @doc.css("base[href]").first?.try(&.["href"]?) || return @page
      Fetching::Sanitizer.url(href, @page, {"http", "https"}).try { |url| URI.parse(url) } || @page
    end

    # --- 1. preparation ----------------------------------------------------------

    # Readability.js _unwrapNoscriptImages, _removeScripts and _prepDocument, in that order.
    private def prepare(body : Node)
      unwrap_noscript_images(body)
      tagged(body, Set{:script, :noscript, :style}).each(&.remove!)
      replace_brs(body)
      tagged(body, :font).each { |font| retag(font, :span) }
      fix_lazy_images(body)
      elements(body).each do |n|
        tag = n.tag_sym
        if STRIP_TAGS.includes?(tag)
          n.remove!
        elsif tag == :iframe
          n.remove! unless VIDEO.matches?(n["src"]?.to_s)
        elsif n.has_key?("hidden") || HIDDEN_STYLE.matches?(n["style"]?.to_s) ||
              (n["aria-hidden"]? == "true" && !n["class"]?.to_s.includes?("fallback-image")) ||
              (n["aria-modal"]? == "true" && n["role"]? == "dialog")
          n.remove!
        elsif tag == :img && !%w(src srcset data-src data-srcset).any? { |a| !n[a]?.to_s.empty? }
          n.remove!
        end
      end
    end

    # Readability.js _replaceBrs: two or more <br> in a row end a paragraph. The first <br> of the
    # chain becomes a <p> that takes the phrasing content after it, up to the next chain.
    private def replace_brs(body : Node)
      tagged(body, :br).each do |br| # a <br> removed as part of an earlier chain has no next
        replaced = false
        current = next_node(br.next)
        while current && current.tag_sym == :br
          replaced = true
          sibling = current.next
          current.remove!
          current = next_node(sibling)
        end
        next unless replaced

        para = @doc.create_node(:p)
        br.insert_before(para)
        br.remove!
        current = para.next
        while current
          break if current.tag_sym == :br && next_node(current.next).try(&.tag_sym) == :br
          break unless phrasing?(current)
          sibling = current.next
          current.remove!
          para.append_child(current)
          current = sibling
        end
        while (last = para.last_child) && (last.tag_sym == :br || (last.is_text? && last.tag_text.blank?))
          last.remove!
        end
        parent = para.parent
        retag(parent, :div) if parent && parent.tag_sym == :p
      end
    end

    # Readability.js _nextNode: *n* or the first sibling after it that is not whitespace text or an
    # empty comment.
    private def next_node(n : Node?) : Node?
      while n && (n.is_text? || n.is_comment?) && n.tag_text.blank?
        charge
        n = n.next
      end
      n
    end

    # Readability.js _setNodeTag: the same attributes and children under another tag.
    private def retag(node : Node, tag : Symbol) : Node
      element = @doc.create_node(tag)
      node.attributes.each { |name, value| element[name] = value }
      node.children.to_a.each do |child|
        child.remove!
        element.append_child(child)
      end
      node.insert_before(element)
      node.remove!
      element
    end

    # Readability.js _hasSingleTagInsideElement: *n*'s only element child when it is a *tag* and no
    # text stands beside it.
    private def single_child(n : Node, tag : Symbol) : Node?
      kids = n.children.select { |c| el?(c) }.to_a
      return unless kids.size == 1 && kids[0].tag_sym == tag
      kids[0] unless n.children.any? { |c| c.is_text? && !c.tag_text.blank? }
    end

    # lexbor parses without scripting, so a <noscript> holds elements already, as in jsdom. Parsing
    # its text again would also bypass every limit of the first parse.
    private def unwrap_noscript_images(body : Node)
      tagged(body, :noscript).each do |ns|
        imgs = tagged(ns, :img)
        next unless imgs.size == 1 && text(ns).empty?
        prev = ns.prev
        while prev && !el?(prev)
          prev = prev.prev
        end
        next unless prev
        prev_imgs = prev.tag_sym == :img ? [prev] : tagged(prev, :img)
        next unless prev_imgs.size == 1 && text(prev).empty?
        img = imgs.first
        img.remove!
        prev.insert_before(img)
        prev.remove!
      end
    end

    private def fix_lazy_images(body : Node)
      tagged(body, Set{:img, :source}).each do |img|
        src = img["src"]?.to_s
        img.attribute_remove("src") if src.starts_with?("data:") && !src.starts_with?("data:image/svg") && src.size < 200
        has_real = !img["src"]?.to_s.empty? || !img["srcset"]?.to_s.empty?
        next if has_real && !img["class"]?.to_s.downcase.includes?("lazy")
        # Readability matches /\.(jpg|…)\S*\s+\d/ and /^\s*\S+\.(jpg|…)\S*\s*$/. Those backtrack:
        # a 1 MB attribute like "a.jpg.jpg…" would take hours. The same tests on tokens are linear.
        img.attributes.dup.each do |name, value|
          next if name.in?("src", "srcset", "alt")
          tokens = value.split
          if tokens.each_cons_pair.any? { |url, size| IMAGE_EXT.matches?(url) && size[0].ascii_number? }
            img["srcset"] = value
          elsif tokens.size == 1 && IMAGE_EXT.matches?(tokens[0], 1)
            img["src"] = tokens[0]
          end
        end
      end
      # The sanitizer keeps src, not srcset (ADR-0010): an image with only a srcset gets its largest.
      tagged(body, :img).each do |img|
        srcset = img["srcset"]?.to_s
        next unless img["src"]?.to_s.empty? && !srcset.empty?
        candidates = srcset.split(/,\s+/).map(&.strip.split(/\s+/, 2))
        best = candidates.max_by? { |c| c[1]?.try(&.[/\d+(\.\d+)?/]?).try(&.to_f) || 0.0 }
        best.try { |c| img["src"] = c[0] unless c[0].empty? }
      end
    end

    private def strip_unlikely(body : Node)
      elements(body).each do |n|
        tag = n.tag_sym
        if UNLIKELY_ROLES.includes?(n["role"]?.to_s)
          n.remove!
          next
        end
        next if tag == :a || tag == :body
        ms = match_string(n)
        if UNLIKELY.matches?(ms) && !MAYBE.matches?(ms) && !ancestor?(n, :table) && !ancestor?(n, :code)
          n.remove!
        end
      end
    end

    # --- 2. paragraphs -----------------------------------------------------------

    # Readability.js _isPhrasingContent: <a>, <del> and <ins> only when all they hold is phrasing.
    private def phrasing?(n : Node) : Bool
      charge
      return true if n.is_text? || PHRASING.includes?(n.tag_sym)
      n.tag_sym.in?(:a, :del, :ins) && n.children.all? { |c| phrasing?(c) }
    end

    # Readability.js _headerDuplicatesTitle: the first <h1> or <h2> that repeats the title goes.
    private def remove_title_heading(body : Node, title : String)
      words = title.downcase.split(/\W+/).reject(&.empty?).to_set
      return if words.empty?
      tagged(body, TITLE_HEADINGS).each do |h|
        heading = text(h).downcase.split(/\W+/).reject(&.empty?)
        next if heading.empty?
        # _textSimilarity: the share of the heading's text that is words of the title.
        other = heading.reject { |w| words.includes?(w) }
        next unless 1 - other.join(" ").size / heading.join(" ").size > 0.75
        h.remove!
        return
      end
    end

    # Readability.js _isElementWithoutContent: such blocks go before scoring.
    private def remove_empty(body : Node)
      elements(body).each do |n|
        next unless EMPTY_CHECKED.includes?(n.tag_sym)
        next if any_in?(n) { |c| c.is_text? && !c.tag_text.blank? }
        n.remove! if n.children.count { |c| el?(c) } == tagged(n, Set{:br, :hr}).size
      end
    end

    private def blank?(n : Node) : Bool
      (n.is_text? && n.tag_text.blank?) || n.tag_sym == :br || n.is_comment?
    end

    # Readability.js: in a <div>, runs of phrasing content become <p>. A <div> left holding a single
    # <p> (and links for under a quarter of its text) gives way to it, and one without block
    # descendants becomes a <p>. Returns every element that should be scored.
    private def wrap_phrasing_and_collect(body : Node) : Array(Node)
      tagged(body, :div).each do |div|
        run = [] of Node
        flush = -> do
          if run.any? { |n| !blank?(n) }
            para = @doc.create_node(:p)
            run.first.insert_before(para)
            run.each do |n|
              n.remove!
              para.append_child(n)
            end
          end
          run.clear
        end
        div.children.to_a.each do |child|
          if phrasing?(child) || child.is_comment?
            run << child
          else
            flush.call
          end
        end
        flush.call
        if (para = single_child(div, :p)) && link_density(div) < 0.25
          para.remove!
          div.insert_before(para)
          div.remove!
        elsif !any_in?(div) { |d| DIV_TO_P.includes?(d.tag_sym) }
          retag(div, :p)
        end
      end
      elements(body).select { |n| SCORE_TAGS.includes?(n.tag_sym) }
    end

    # --- 3. scoring --------------------------------------------------------------

    private def init_score(n : Node) : Float64
      base = case n.tag_sym
             when :div                                          then 5.0
             when :pre, :td, :blockquote                        then 3.0
             when :address, :ol, :ul, :dl, :dd, :dt, :li, :form then -3.0
             when :h1, :h2, :h3, :h4, :h5, :h6, :th             then -5.0
             else                                                    0.0
             end
      base + class_weight(n)
    end

    private def score(paragraphs : Array(Node))
      paragraphs.each do |para|
        inner = text(para)
        next if inner.size < 25
        ancestors = [] of Node
        current = para.parent
        while current && el?(current) && ancestors.size < 5
          break unless current.parent.try { |p| el?(p) } # Readability.js does not score <html>
          ancestors << current
          current = current.parent
        end
        next if ancestors.empty?
        content = 2.0 + inner.count(",،﹐︐︑⹁⸴⸲，") + Math.min(inner.size // 100, 3)
        ancestors.each_with_index do |ancestor, level|
          k = key(ancestor)
          unless @scores.has_key?(k)
            @scores[k] = init_score(ancestor)
            @nodes[k] = ancestor
          end
          divider = level == 0 ? 1 : (level == 1 ? 2 : level * 3)
          @scores[k] += content / divider
        end
      end
      @scores.each_key { |k| @scores[k] *= (1 - link_density(@nodes[k])) }
    end

    # --- 4. top candidate and siblings -------------------------------------------

    private def ancestors_of(n : Node) : Array(UInt64)
      list = [] of UInt64
      current = n.parent
      while current
        charge
        list << key(current)
        current = current.parent
      end
      list
    end

    private def assemble(body : Node) : Node
      container = @doc.create_node(:div)
      ranked = @scores.to_a.sort_by { |(_, s)| -s }.first(5)
      # The best candidate being <body> (or <html>, which the ancestor walk also scores) means no
      # candidate, as in Readability.js. Moving body into the container below would make a cycle.
      if ranked.empty? || @nodes[ranked[0][0]].tag_sym.in?(:body, :html)
        body.children.to_a.each do |c|
          c.remove!
          container.append_child(c)
        end
        body.append_child(container)
        return container
      end

      top = @nodes[ranked[0][0]]
      top_score = ranked[0][1]

      # Several strong candidates under one ancestor: that ancestor is the article.
      alternatives = ranked[1..].select { |(_, s)| top_score > 0 && s / top_score >= 0.75 }.map { |(k, _)| ancestors_of(@nodes[k]) }
      if alternatives.size >= 3
        parent = top.parent
        while parent && parent.tag_sym != :body
          if alternatives.count(&.includes?(key(parent))) >= 3
            top = parent
            break
          end
          parent = parent.parent
        end
      end
      @scores[key(top)] ||= init_score(top)

      # Walk up while the score keeps rising.
      last = @scores[key(top)]
      threshold = last / 3
      parent = top.parent
      while parent && parent.tag_sym != :body
        if score = @scores[key(parent)]?
          break if score < threshold
          if score > last
            top = parent
            break
          end
          last = score
        end
        parent = parent.parent
      end

      # An only child says nothing its parent does not.
      parent = top.parent
      while parent && parent.tag_sym != :body && parent.children.count { |c| el?(c) } == 1
        top = parent
        parent = top.parent
      end
      @scores[key(top)] ||= init_score(top)
      top_score = @scores[key(top)]

      sibling_threshold = Math.max(10.0, top_score * 0.2)
      top_class = top["class"]?.to_s
      siblings = top.parent.try(&.children.select { |c| el?(c) }.to_a) || [top]
      keep = siblings.select do |sibling|
        next true if key(sibling) == key(top)
        bonus = (!top_class.empty? && sibling["class"]?.to_s == top_class) ? top_score * 0.2 : 0.0
        score = @scores[key(sibling)]?
        next true if score && score + bonus >= sibling_threshold
        next false unless sibling.tag_sym == :p
        density = link_density(sibling)
        content = text(sibling)
        (content.size > 80 && density < 0.25) ||
          (content.size < 80 && content.size > 0 && density == 0 && content.matches?(/\.( |$)/))
      end
      keep.each do |n|
        n.remove!
        container.append_child(n)
      end
      body.append_child(container)
      container
    end

    # --- 5. cleaning -------------------------------------------------------------

    # Readability.js _markDataTables, once per table.
    private def data_table?(table : Node) : Bool
      @data_tables.fetch(key(table)) { @data_tables[key(table)] = layout_or_data?(table) }
    end

    private def layout_or_data?(table : Node) : Bool
      return false if table["role"]? == "presentation" || table["datatable"]? == "0"
      return true unless table["summary"]?.to_s.empty?
      return true if tagged(table, :caption).first?.try(&.child)
      return true if any_in?(table) { |n| n.tag_sym.in?(:th, :thead, :tfoot, :col, :colgroup) }
      return false if any_in?(table) { |n| n.tag_sym == :table }
      rows = 0
      columns = 0
      tagged(table, :tr).each do |tr|
        rows += span(tr["rowspan"]?)
        columns = Math.max(columns, tagged(tr, :td).sum { |td| span(td["colspan"]?) })
      end
      return false if rows == 1 || columns == 1
      rows >= 10 || columns > 4 || rows * columns > 10
    end

    # A rowspan or colspan as parseInt reads it; missing, 0 or not a number counts 1.
    private def span(value : String?) : Int32
      count = value.try(&.[/\A\s*([+-]?\d+)/, 1]?).try(&.to_i?)
      count.nil? || count == 0 ? 1 : count
    end

    # Readability.js _prepArticle, in its order.
    private def clean(container : Node)
      tagged(container, :table).each { |t| data_table?(t) } # marked before anything is removed
      {:form, :fieldset}.each { |tag| clean_conditionally(container, tag) } if @flags.clean_conditionally
      # Below each top-level block, not the block itself.
      container.children.select { |c| el?(c) }.each do |top|
        elements(top).each do |n|
          n.remove! if SHARE.matches?(match_string(n)) && text(n).size < CHAR_THRESHOLD
        end
      end
      tagged(container, TITLE_HEADINGS).each { |h| h.remove! if class_weight(h) < 0 }
      {:table, :ul, :div}.each { |tag| clean_conditionally(container, tag) } if @flags.clean_conditionally
      tagged(container, :p).each do |para|
        media = any_in?(para) { |n| n.tag_sym.in?(:img, :picture, :iframe, :video, :audio) }
        para.remove! if !media && text(para).empty?
      end
      # A table of one cell is layout: the cell takes its place, as <p> if it holds phrasing only.
      tagged(container, :table).each do |table|
        row = single_child(single_child(table, :tbody) || table, :tr) || next
        cell = single_child(row, :td) || next
        cell = retag(cell, cell.children.all? { |c| phrasing?(c) } ? :p : :div)
        cell.remove!
        table.insert_before(cell)
        table.remove!
      end
    end

    private def clean_conditionally(container : Node, tag : Symbol)
      list_tag = tag == :ul || tag == :ol
      tagged(container, tag).reverse_each do |node|
        next if tag == :table && data_table?(node)
        next if ancestor?(node, :table, -1) { |t| data_table?(t) }
        next if ancestor?(node, :code) || ancestor?(node, :pre, -1)
        # Deviation from Readability.js (spike finding): a block holding a <pre> is content.
        # The same goes for a data table (Readability dropped one for its link density).
        next if any_in?(node) { |n| n.tag_sym == :pre || (n.tag_sym == :table && data_table?(n)) }
        weight = class_weight(node)
        if weight < 0
          node.remove!
          next
        end
        content = text(node)
        next if content.count(',') >= 10

        is_list = list_tag
        unless is_list
          list_length = tagged(node, Set{:ul, :ol}).sum { |l| text(l).size }
          is_list = content.size > 0 && list_length / content.size > 0.9
        end
        embeds = tagged(node, Set{:iframe, :video})
        next if embeds.any? { |e| VIDEO.matches?(e["src"]?.to_s) }

        p = tagged(node, :p).size
        img = tagged(node, :img).size
        li = tagged(node, :li).size - 100
        heading_density = text_density(node, HEADINGS, content.size)
        density = link_density(node, content.size)
        figure_child = ancestor?(node, :figure)
        # Readability.js sums the text of these descendants, but only ever compares the sum with 0.
        textish = any_in?(node) { |c| TEXTISH.includes?(c.tag_sym) && !text(c).empty? }

        remove = (!figure_child && img > 1 && p / img < 0.5) ||
                 (!is_list && li > p) ||
                 (!is_list && !figure_child && heading_density < 0.9 && content.size < 25 && (img == 0 || img > 2) && density > 0) ||
                 (!is_list && weight < 25 && density > 0.2) ||
                 (weight >= 25 && density > 0.5) ||
                 (embeds.size == 1 && content.size < 75) || embeds.size > 1 ||
                 (img == 0 && !textish)

        # Plain galleries (a list whose items are single images) stay.
        if is_list && remove
          simple = node.children.select { |c| el?(c) }.all? { |c| c.children.count { |g| el?(g) } <= 1 }
          remove = false if simple && tagged(node, :li).size == img
        end
        node.remove! if remove
      end
    end

    # Readability.js _fixRelativeUris: a fragment link stays as it is unless a <base href> moved it.
    private def absolutize(container : Node, base : URI)
      keep_fragments = base.to_s == @page.to_s
      elements(container).each do |n|
        {"href", "src", "poster"}.each do |attr|
          value = n[attr]?
          next if value.nil? || value.empty? || (keep_fragments && value.starts_with?('#')) || value.starts_with?("data:")
          # Resolved as the sanitizer will check it; a URL it would drop goes now, not resolved later
          # against the page URL instead of the <base>.
          if url = Fetching::Sanitizer.url(value, base, {"http", "https", "mailto"})
            n[attr] = url
          else
            n.attribute_remove(attr)
          end
        end
        if (srcset = n["srcset"]?) && !srcset.empty?
          n["srcset"] = srcset.split(/,\s+/).map do |part|
            url, _, descriptor = part.strip.partition(/\s+/)
            resolved = (base.resolve(url).to_s rescue url)
            descriptor.empty? ? resolved : "#{resolved} #{descriptor}"
          end.join(", ")
        end
      end
    end
  end
end
