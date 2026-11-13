# Spike copy of the extractor that ADR-0012 starts from. Not compiled by the app.
# Phase 2.1 moves it to src/apps/extraction/readability.cr.
#
# Port of the article extraction in Mozilla Readability.js
# (https://github.com/mozilla/readability), Copyright (c) 2010 Arc90 Inc,
# Copyright Mozilla. Licensed under the Apache License, Version 2.0; you may not use this
# file except in compliance with the License. You may obtain a copy of the License at
# http://www.apache.org/licenses/LICENSE-2.0
# Modified for Hedgerow: rewritten in Crystal on kostya/lexbor; class and id matching ignores
# utility-CSS tokens; conditional cleaning keeps blocks that hold <pre> or a data table.

require "lexbor"
require "uri"

# Candidate B: Mozilla Readability's algorithm (_grabArticle / _prepArticle) on lexbor.
# Spike quality. Known gaps versus Readability.js: no <br><br> -> <p> conversion,
# no byline/metadata extraction, no multi-page handling, no ad/loading-word check.
module Own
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
  STRIP_TAGS     = Set{:script, :style, :link, :template, :nav, :aside, :footer, :form, :fieldset, :button, :input, :select, :textarea, :dialog, :menu, :svg, :object, :embed, :noscript}
  PHRASING       = Set{:abbr, :audio, :b, :bdo, :br, :button, :cite, :code, :data, :datalist, :dfn, :em, :embed, :i, :img, :input, :kbd, :label, :mark, :math, :meter, :noscript, :object, :output, :progress, :q, :ruby, :samp, :script, :select, :small, :span, :strong, :sub, :sup, :textarea, :time, :var, :wbr, :a, :del, :ins}
  HEADINGS       = Set{:h1, :h2, :h3, :h4, :h5, :h6}
  CHAR_THRESHOLD = 500

  record Flags, strip_unlikely : Bool = true, weight_classes : Bool = true, clean_conditionally : Bool = true
  record Article, title : String, html : String, text_length : Int32

  def self.extract(html : String, base_url : String) : Article?
    attempts = [Flags.new, Flags.new(strip_unlikely: false), Flags.new(strip_unlikely: false, weight_classes: false),
                Flags.new(strip_unlikely: false, weight_classes: false, clean_conditionally: false)]
    best = nil
    attempts.each do |flags|
      article = Extractor.new(html, base_url, flags).run
      next unless article
      best = article if best.nil? || article.text_length > best.text_length
      return article if article.text_length >= CHAR_THRESHOLD
    end
    best
  end

  class Extractor
    @doc : Lexbor::Parser
    @scores = {} of UInt64 => Float64
    @nodes = {} of UInt64 => Node

    def initialize(html : String, @base : String, @flags : Flags)
      @doc = Lexbor::Parser.new(html)
    end

    def run : Article?
      body = @doc.body || return nil
      title = page_title
      prepare(body)
      strip_unlikely(body) if @flags.strip_unlikely
      paragraphs = wrap_phrasing_and_collect(body)
      score(paragraphs)
      container = assemble(body)
      clean(container, title)
      absolutize(container)
      Article.new(title, container.inner_html, text(container).size)
    end

    # --- helpers -----------------------------------------------------------------

    private def key(n : Node) : UInt64
      n.@element.address
    end

    private def el?(n : Node) : Bool
      !(n.is_text? || n.is_comment?) && n.tag_sym != :_em_doctype && n.tag_sym != :_document
    end

    private def text(n : Node) : String
      n.inner_text.gsub(/\s+/, " ").strip
    end

    private def elements(root : Node) : Array(Node)
      root.scope.select { |n| el?(n) }.to_a
    end

    private def tagged(root : Node, tags : Set(Symbol)) : Array(Node)
      root.scope.select { |n| tags.includes?(n.tag_sym) }.to_a
    end

    private def tagged(root : Node, tag : Symbol) : Array(Node)
      root.scope.select { |n| n.tag_sym == tag }.to_a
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

    private def ancestor?(n : Node, tag : Symbol, max_depth = -1, &) : Bool
      depth = 0
      current = n.parent
      while current
        return false if max_depth > 0 && depth > max_depth
        return true if current.tag_sym == tag && yield current
        current = current.parent
        depth += 1
      end
      false
    end

    private def ancestor?(n : Node, tag : Symbol, max_depth = -1) : Bool
      ancestor?(n, tag, max_depth) { true }
    end

    private def link_density(n : Node) : Float64
      total = text(n).size
      return 0.0 if total == 0
      links = tagged(n, :a).sum do |a|
        weight = a["href"]?.try(&.starts_with?('#')) ? 0.3 : 1.0
        text(a).size * weight
      end
      links / total
    end

    private def text_density(n : Node, tags : Set(Symbol)) : Float64
      total = text(n).size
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

    # --- 1. preparation ----------------------------------------------------------

    private def prepare(body : Node)
      unwrap_noscript_images(body)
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

    private def unwrap_noscript_images(body : Node)
      tagged(body, :noscript).each do |ns|
        tmp = @doc.create_node(:div)
        tmp.inner_html = ns.children.all?(&.is_text?) ? ns.inner_text : ns.inner_html
        imgs = tagged(tmp, :img)
        next unless imgs.size == 1 && text(tmp).empty?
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
        img.attributes.dup.each do |name, value|
          next if name.in?("src", "srcset", "alt")
          if value.matches?(/\.(jpg|jpeg|png|webp|avif|gif)\S*\s+\d/i)
            img["srcset"] = value
          elsif value.matches?(/^\s*\S+\.(jpg|jpeg|png|webp|avif|gif)\S*\s*$/i)
            img["src"] = value.strip
          end
        end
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

    private def phrasing?(n : Node) : Bool
      n.is_text? || PHRASING.includes?(n.tag_sym)
    end

    private def blank?(n : Node) : Bool
      (n.is_text? && n.tag_text.blank?) || n.tag_sym == :br || n.is_comment?
    end

    # Divs without block children count as paragraphs; in mixed divs, runs of inline
    # content get wrapped in a real <p>. Returns every element that should be scored.
    private def wrap_phrasing_and_collect(body : Node) : Array(Node)
      tagged(body, :div).each do |div|
        next unless div.scope.any? { |d| DIV_TO_P.includes?(d.tag_sym) }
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
      end
      elements(body).select do |n|
        SCORE_TAGS.includes?(n.tag_sym) || (n.tag_sym == :div && !n.scope.any? { |d| DIV_TO_P.includes?(d.tag_sym) })
      end
    end

    # --- 3. scoring --------------------------------------------------------------

    private def init_score(n : Node) : Float64
      base = case n.tag_sym
             when :div                                    then 5.0
             when :pre, :td, :blockquote                  then 3.0
             when :address, :ol, :ul, :dl, :dd, :dt, :li, :form then -3.0
             when :h1, :h2, :h3, :h4, :h5, :h6, :th       then -5.0
             else                                              0.0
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
          ancestors << current
          current = current.parent
        end
        next if ancestors.empty?
        content = 1.0 + inner.count(",،﹐︐︑⹁⸴⸲，") + Math.min(inner.size // 100, 3)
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
        list << key(current)
        current = current.parent
      end
      list
    end

    private def assemble(body : Node) : Node
      container = @doc.create_node(:div)
      ranked = @scores.to_a.sort_by { |(_, s)| -s }.first(5)
      if ranked.empty?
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

    private def data_table?(table : Node) : Bool
      return false if table["role"]? == "presentation" || table["datatable"]? == "0"
      return true if table.has_key?("summary")
      return true if table.scope.any? { |n| n.tag_sym.in?(:th, :thead, :tfoot, :caption, :col, :colgroup) }
      return false if table.scope.any? { |n| n.tag_sym == :table }
      rows = tagged(table, :tr)
      columns = rows.max_of? { |r| r.children.count { |c| c.tag_sym == :td } } || 0
      rows.size >= 10 || columns > 4 || rows.size * columns > 10
    end

    private def clean(container : Node, title : String)
      elements(container).each do |n|
        n.remove! if SHARE.matches?(match_string(n)) && text(n).size < CHAR_THRESHOLD
      end
      if @flags.clean_conditionally
        {:table, :ul, :div}.each { |tag| clean_conditionally(container, tag) }
      end
      tagged(container, Set{:h1, :h2}).each do |h|
        n = text(h).downcase
        t = title.downcase
        h.remove! if class_weight(h) < 0 || (!n.empty? && (t.starts_with?(n) || n == t))
      end
      tagged(container, :p).each do |para|
        media = para.scope.any? { |n| n.tag_sym.in?(:img, :picture, :iframe, :video, :audio) }
        para.remove! if !media && text(para).empty?
      end
    end

    private def clean_conditionally(container : Node, tag : Symbol)
      list_tag = tag == :ul || tag == :ol
      tagged(container, tag).reverse_each do |node|
        next if tag == :table && data_table?(node)
        next if ancestor?(node, :table) { |t| data_table?(t) }
        next if ancestor?(node, :code) || ancestor?(node, :pre)
        # Deviation from Readability.js (spike finding): a block holding a <pre> is content.
        # The same goes for a data table (Readability dropped one for its link density).
        next if node.scope.any? { |n| n.tag_sym == :pre || (n.tag_sym == :table && data_table?(n)) }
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
        heading_density = text_density(node, HEADINGS)
        density = link_density(node)
        figure_child = ancestor?(node, :figure)
        textish = text_density(node, DIV_TO_P + Set{:span, :li, :td})

        remove = (!figure_child && img > 1 && p / img < 0.5) ||
                 (!is_list && li > p) ||
                 (!is_list && !figure_child && heading_density < 0.9 && content.size < 25 && (img == 0 || img > 2) && density > 0) ||
                 (!is_list && weight < 25 && density > 0.2) ||
                 (weight >= 25 && density > 0.5) ||
                 (embeds.size == 1 && content.size < 75) || embeds.size > 1 ||
                 (img == 0 && textish == 0)

        # Plain galleries (a list whose items are single images) stay.
        if is_list && remove
          simple = node.children.select { |c| el?(c) }.all? { |c| c.children.count { |g| el?(g) } <= 1 }
          remove = false if simple && tagged(node, :li).size == img
        end
        node.remove! if remove
      end
    end

    private def absolutize(container : Node)
      base = URI.parse(@base)
      elements(container).each do |n|
        {"href", "src", "poster"}.each do |attr|
          value = n[attr]?
          next if value.nil? || value.empty? || value.starts_with?('#') || value.starts_with?("data:")
          n[attr] = (base.resolve(value.strip).to_s rescue value)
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
