require "../spec_helper"

# src/ext/marten_template_value_hash.cr: a hash or NamedTuple with more than 8 keys renders in a template.
describe "Marten template values as hash keys" do
  it "renders every attribute of a NamedTuple and a Hash with 12 keys" do
    keys = (1..12).map { |n| "k#{n}" }
    hash = keys.to_h { |key| {key, key.upcase} }
    tuple = {k1: "K1", k2: "K2", k3: "K3", k4: "K4", k5: "K5", k6: "K6", k7: "K7", k8: "K8", k9: "K9", k10: "K10", k11: "K11", k12: "K12"}
    source = keys.map { |key| "{{ data.#{key} }}" }.join(",")
    expected = keys.map(&.upcase).join(",")

    Marten::Template::Template.new(source).render({"data" => hash}).should eq expected
    Marten::Template::Template.new(source).render({"data" => tuple}).should eq expected
  end

  it "hashes equal values alike" do
    {"a" => "a", 1 => 1_i64, 1.0 => 1, true => true, nil => nil}.each do |left, right|
      a = Marten::Template::Value.from(left)
      b = Marten::Template::Value.from(right)
      (a == b).should be_true
      a.hash.should eq b.hash
    end
  end
end
