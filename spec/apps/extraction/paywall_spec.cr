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

  it "reads Microdata: a meta's content or an element's text, false in any case, true not" do
    article = ->(property : String) { %(<html><body><article itemscope itemtype="https://schema.org/NewsArticle">#{property}<p>Article text.</p></article></body></html>) }
    Extraction::Paywall.declared?(article.call(%(<meta itemprop="isAccessibleForFree" content="false">))).should be_true
    Extraction::Paywall.declared?(article.call(%(<meta itemprop="isAccessibleForFree" content=" FALSE ">))).should be_true
    Extraction::Paywall.declared?(article.call(%(<span itemprop="isAccessibleForFree">False</span>))).should be_true
    Extraction::Paywall.declared?(article.call(%(<link itemprop="isAccessibleForFree" href="https://schema.org/False">))).should be_true
    Extraction::Paywall.declared?(article.call(%(<meta itemprop="headline isAccessibleForFree" content="false">))).should be_true
    Extraction::Paywall.declared?(article.call(%(<meta itemprop="isAccessibleForFree" content="true">))).should be_false
    Extraction::Paywall.declared?(article.call(%(<span itemprop="isAccessibleForFree">True</span>))).should be_false
  end

  it "reads RDFa, with or without a vocabulary prefix" do
    rdfa = ->(property : String) { %(<html><body><article vocab="https://schema.org/" typeof="NewsArticle">#{property}<p>Article text.</p></article></body></html>) }
    Extraction::Paywall.declared?(rdfa.call(%(<meta property="isAccessibleForFree" content="False">))).should be_true
    Extraction::Paywall.declared?(rdfa.call(%(<span property="schema:isAccessibleForFree">false</span>))).should be_true
    Extraction::Paywall.declared?(rdfa.call(%(<meta property="https://schema.org/isAccessibleForFree" content="false">))).should be_true
    Extraction::Paywall.declared?(rdfa.call(%(<meta property="isAccessibleForFree" content="true">))).should be_false
  end

  it "reads the property inside any itemscope, as in JSON-LD, but not another property's false" do
    nested = %(<html><body><article itemscope itemtype="https://schema.org/NewsArticle"><p>Article text.</p>) +
             %(<div itemprop="hasPart" itemscope itemtype="https://schema.org/WebPageElement">) +
             %(<meta itemprop="isAccessibleForFree" content="false"><meta itemprop="cssSelector" content=".paywall"></div></article></body></html>)
    Extraction::Paywall.declared?(nested).should be_true
    unrelated = %(<html><body><article itemscope itemtype="https://schema.org/NewsArticle"><meta itemprop="isAccessibleForFree" content="true">) +
                %(<p>Article text.</p><div itemscope itemtype="https://schema.org/Product"><meta itemprop="isFamilyFriendly" content="false">) +
                %(<span itemprop="name">false</span></div></article></body></html>)
    Extraction::Paywall.declared?(unrelated).should be_false
  end

  it "does not read a page that only mentions the word" do
    page = %(<html><body><p>Publishers set isAccessibleForFree to false for paywalled articles.</p>) +
           %(<p class="isAccessibleForFree" title="isAccessibleForFree">false</p><pre>itemprop="isAccessibleForFree" content="false"</pre></body></html>)
    Extraction::Paywall.declared?(page).should be_false
  end

  it "survives JSON-LD nested too deep to parse, and HTML nested too deep for lexbor" do
    Extraction::Paywall.declared?(page("[" * 100_000 + "]" * 100_000)).should be_false
    Extraction::Paywall.declared?(page(%({"isAccessibleForFree": false})) + "<div>" * 100_000).should be_false
  end
end
