require "../../spec_helper"

private def page(json_ld : String, type : String = "application/ld+json") : String
  %(<html><head><script type="#{type}">#{json_ld}</script></head><body><p>Article text.</p></body></html>)
end

describe Extraction::Paywall do
  it "reads isAccessibleForFree false as a paywall, as a boolean or as a string" do
    Extraction::Paywall.declared?(page(%({"@type": "NewsArticle", "isAccessibleForFree": false}))).should be_true
    Extraction::Paywall.declared?(page(%({"@type": "NewsArticle", "isAccessibleForFree": "False"}))).should be_true
    Extraction::Paywall.declared?(page(%({"@type": "NewsArticle", "isAccessibleForFree": "false"}))).should be_true
  end

  it "finds it inside @graph, a top-level array and a hasPart" do
    graph = %({"@context": "https://schema.org", "@graph": [{"@type": "WebSite", "name": "Example"},
      {"@type": "Article", "headline": "Closed", "isAccessibleForFree": false}]})
    Extraction::Paywall.declared?(page(graph)).should be_true
    Extraction::Paywall.declared?(page(%([{"@type": "Organization"}, {"@type": "Article", "isAccessibleForFree": "False"}]))).should be_true
    part = %({"@type": "Article", "isAccessibleForFree": true,
      "hasPart": {"@type": "WebPageElement", "isAccessibleForFree": false, "cssSelector": ".paywall"}})
    Extraction::Paywall.declared?(page(part)).should be_true
  end

  it "does not read true, a missing property or a page without JSON-LD as a paywall" do
    Extraction::Paywall.declared?(page(%({"@type": "NewsArticle", "isAccessibleForFree": true}))).should be_false
    Extraction::Paywall.declared?(page(%({"@type": "NewsArticle", "isAccessibleForFree": "True"}))).should be_false
    Extraction::Paywall.declared?(page(%({"@type": "NewsArticle", "headline": "Open"}))).should be_false
    Extraction::Paywall.declared?("<html><body><p>No structured data.</p></body></html>").should be_false
  end

  it "reads only JSON-LD scripts" do
    Extraction::Paywall.declared?(page(%({"isAccessibleForFree": false}), type: "application/json")).should be_false
    Extraction::Paywall.declared?(page(%({"isAccessibleForFree": false}), type: " Application/LD+JSON ")).should be_true
    broken = page(%({"isAccessibleForFree": true,))
    Extraction::Paywall.declared?(broken + page(%({"isAccessibleForFree": false}))).should be_true
  end

  it "finds the declaration in JSON-LD that does not parse" do
    Extraction::Paywall.declared?(page(%({"@type": "NewsArticle", "isAccessibleForFree": false,}))).should be_true
    Extraction::Paywall.declared?(page(%(//<![CDATA[\n{"isAccessibleForFree" : "False"}\n//]]>))).should be_true
    Extraction::Paywall.declared?(page(%(/* x */ {"isAccessibleForFree": true,}))).should be_false
  end

  it "reads the schema.org forms of false" do
    [%("https://schema.org/False"), %("http://schema.org/False"), %({"@value": false}), %([false])].each do |value|
      Extraction::Paywall.declared?(page(%({"isAccessibleForFree": #{value}}))).should be_true, value
    end
    Extraction::Paywall.declared?(page(%({"isAccessibleForFree": [true]}))).should be_false
  end

  it "survives JSON-LD nested too deep to parse, and HTML nested too deep for lexbor" do
    Extraction::Paywall.declared?(page("[" * 100_000 + "]" * 100_000)).should be_false
    Extraction::Paywall.declared?(page(%({"isAccessibleForFree": false})) + "<div>" * 100_000).should be_false
  end
end
