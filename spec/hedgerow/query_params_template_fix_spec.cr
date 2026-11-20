require "../spec_helper"

# Upstream specs of Marten commit 6179eb89 (PR #448) for src/ext/marten_query_params_template_fix.cr.
# Delete together with that file once #448 is merged.
describe "Marten query params in templates (6179eb89)" do
  it "returns the last value of a key and falls back to public methods" do
    params = Marten::HTTP::Params::Query.new({"foo" => ["bar"], "xyz" => ["test1", "test2"]})

    params.resolve_template_attribute("foo").should eq "bar"
    params.resolve_template_attribute("xyz").should eq "test2"
    Marten::HTTP::Params::Query.new.resolve_template_attribute("size").should eq 0
    expect_raises(Marten::Template::Errors::UnknownVariable) do
      Marten::HTTP::Params::Query.new.resolve_template_attribute("unknown")
    end
  end

  it "looks up query values before methods with the same name" do
    Marten::HTTP::Params::Query.new({"size" => ["large"]}).resolve_template_attribute("size").should eq "large"
  end

  it "renders missing request query values as empty strings" do
    request = Marten::HTTP::Request.new(::HTTP::Request.new("GET", "/"))
    template = Marten::Template::Template.new("{{ request.query_params.email_address }}")

    Marten.settings.templates.strict_variables?.should be_false
    template.render({"request" => request}).should eq ""
  end

  it "renders and escapes request query values across garbage collections" do
    request = Marten::HTTP::Request.new(::HTTP::Request.new("GET", "/?email_address=%3Cbea%40example.com%3E"))
    template = Marten::Template::Template.new("{{ request.query_params.email_address }}")

    100.times do
      template.render({"request" => request}).should eq "&lt;bea@example.com&gt;"
      GC.collect
    end
  end

  it "raises an unknown variable error when an array method returns nil" do
    expect_raises(Marten::Template::Errors::UnknownVariable) do
      Marten::Template::Value.from([nil] of String?)["first"]
    end
  end
end
