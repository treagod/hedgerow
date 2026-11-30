require "json"
require "lexbor"

module Extraction
  # A page that declares itself not free (ADR-0012): schema.org `isAccessibleForFree` false anywhere
  # in its JSON-LD (the article, an `@graph`, a `hasPart`), its Microdata (`itemprop`) or its RDFa
  # (`property`). Such a page shows no extracted text, even when its HTML holds the article.
  module Paywall
    # The declaration in JSON-LD that is not valid JSON (a trailing comma, a CDATA wrapper, comments).
    CLOSED_TEXT = /"isAccessibleForFree"\s*+:\s*+\[?\s*+(?:false|"(?:https?:\/\/schema\.org\/)?false")/i

    # A page lexbor cannot parse within its limits (src/ext/lexbor_bounded_parse.cr) declares nothing
    # here; `Readability.extract` parses with the same limits and finds no article in it either.
    def self.declared?(html : String) : Bool
      doc = Lexbor::Parser.bounded(html)
      doc.css("script").any? do |script|
        next false unless script["type"]?.try(&.strip.downcase) == "application/ld+json"
        json = script.inner_text
        begin
          closed?(JSON.parse(json))
        rescue JSON::ParseException
          CLOSED_TEXT.matches?(json.scrub) # Regex raises on invalid UTF-8
        end
      end || doc.css("[itemprop*=isAccessibleForFree], [property*=isAccessibleForFree]").any? do |node|
        # A token may carry a vocabulary: `schema:isAccessibleForFree`, `https://schema.org/isAccessibleForFree`.
        names = "#{node["itemprop"]?} #{node["property"]?}".split
        next false unless names.any? { |name| name.split(/[\/:#]/).last == "isAccessibleForFree" }
        [node["content"]?, node["href"]?, node.inner_text].any? { |value| value && false?(JSON::Any.new(value)) }
      end
    rescue Lexbor::LibError
      false
    ensure
      doc.try &.free
    end

    # JSON.parse stops at 512 levels of nesting, so this recursion is bounded.
    private def self.closed?(json : JSON::Any) : Bool
      if hash = json.as_h?
        return true if hash["isAccessibleForFree"]?.try { |value| false?(value) }
        hash.each_value.any? { |child| closed?(child) }
      elsif array = json.as_a?
        array.any? { |child| closed?(child) }
      else
        false
      end
    end

    # false, "False", "https://schema.org/False", {"@value": false} or [false].
    private def self.false?(value : JSON::Any) : Bool
      if string = value.as_s?
        string.strip.downcase.in?("false", "https://schema.org/false", "http://schema.org/false")
      elsif hash = value.as_h?
        hash["@value"]?.try { |inner| false?(inner) } || false
      elsif array = value.as_a?
        array.any? { |inner| false?(inner) }
      else
        value.as_bool? == false
      end
    end
  end
end
