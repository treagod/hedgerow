require "../spec_helper"

describe Accounts::SignInHandler do
  it "renders exactly one inline script, the importmap, with the request's CSP nonce" do
    html = Marten::Spec.client.get("/sign-in").content
    nonce = html.match!(/<meta name="csp-nonce" content="([^"]+)">/)[1]

    scripts = html.scan(/<script[^>]*>/).map(&.[0])
    scripts.reject(&.includes?(" src=")).should eq [%(<script type="importmap" nonce="#{nonce}">)]
    scripts.should contain %(<script type="module" src="/assets/js/application.js">)
    html.should_not match(/https?:\/\//)
  end

  it "answers PUT with 405, which the generic schema handler would otherwise accept" do
    Marten::Spec.client.put("/sign-in").status.should eq 405
  end
end
