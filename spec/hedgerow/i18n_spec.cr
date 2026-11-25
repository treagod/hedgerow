require "../spec_helper"
require "yaml"

private def flatten_yaml_keys(node : YAML::Any, prefix : String = "", keys : Set(String) = Set(String).new) : Set(String)
  if hash = node.as_h?
    hash.each do |k, v|
      segment = k.as_s
      full_key = prefix.empty? ? segment : "#{prefix}.#{segment}"
      flatten_yaml_keys(v, full_key, keys)
    end
  else
    keys << prefix unless prefix.empty?
  end
  keys
end

private def load_locale_keys(path : String, locale : String) : Set(String)
  parsed = YAML.parse(File.read(path))
  root = parsed[locale]? || raise "Missing top-level locale '#{locale}' in #{path}"
  flatten_yaml_keys(root)
end

private def load_framework_english_keys : Set(String)
  keys = Set(String).new
  Dir.glob("lib/marten*/src/*/locales/en.yml").each do |path|
    keys.concat(load_locale_keys(path, "en"))
  end
  keys
end

private def literal_text_outside_translate(template_source : String) : String
  without_blocks = template_source
    .gsub(/<!--[\s\S]*?-->/, "")
    .gsub(/<script\b[^>]*>[\s\S]*?<\/script>/i, "")
    .gsub(/<style\b[^>]*>[\s\S]*?<\/style>/i, "")
    .gsub(/\{#[\s\S]*?#\}/, "")

  attr_literals = [] of String
  without_blocks.scan(/\b(?:aria-label|placeholder|title|alt)\s*=\s*(?:"([^"]*)"|'([^']*)')/i) do |match|
    raw_val = match[1]? || match[2]? || ""
    cleaned = raw_val
      .gsub(/\{%[\s\S]*?%\}/, "")
      .gsub(/\{\{[\s\S]*?\}\}/, "")
      .strip
    attr_literals << cleaned unless cleaned.empty?
  end

  stripped = without_blocks
    .gsub(/\{%[\s\S]*?%\}/, "")
    .gsub(/\{\{[\s\S]*?\}\}/, "")
    .gsub(/<[a-zA-Z\/!](?:[^"'<>]|"[^"]*"|'[^']*')*>/, "") # a quoted value may hold ">" (Stimulus "a->b#c")
    .strip

  ([stripped] + attr_literals).reject(&.empty?).join(" | ")
end

describe "I18n and templates (ADR-0014)" do
  it "keeps src/locales/en.yml and src/locales/de.yml keys in sync (exempting valid framework keys in de.yml)" do
    en_keys = load_locale_keys("src/locales/en.yml", "en")
    de_keys = load_locale_keys("src/locales/de.yml", "de")
    framework_en_keys = load_framework_english_keys
    framework_en_keys.should_not be_empty
    framework_prefixes = ["i18n.", "marten.", "marten_auth."]

    de_framework_keys = de_keys.select { |k| framework_prefixes.any? { |p| k.starts_with?(p) } }.to_set
    de_app_keys = de_keys - de_framework_keys

    missing_in_de = (en_keys - de_app_keys).to_a.sort
    extra_in_de = (de_app_keys - en_keys).to_a.sort
    unknown_framework_keys = (de_framework_keys - framework_en_keys).to_a.sort

    missing_in_de.should be_empty, "Keys in en.yml missing from de.yml: #{missing_in_de.join(", ")}"
    extra_in_de.should be_empty, "Keys in de.yml missing from en.yml: #{extra_in_de.join(", ")}"
    unknown_framework_keys.should be_empty, "Framework keys in de.yml absent from framework en.yml: #{unknown_framework_keys.join(", ")}"
  end

  it "has no literal user-visible text outside {% translate %} in any template" do
    literal_text_outside_translate("<h1>Untranslated</h1>").should eq "Untranslated"
    literal_text_outside_translate("<h1>{% translate \"a.b\" %}</h1>").should be_empty
    literal_text_outside_translate(%(<button aria-label="Close"></button>)).should eq "Close"
    literal_text_outside_translate(%(<input placeholder="Email">)).should eq "Email"
    literal_text_outside_translate(%(<img src="/a.svg" alt="Brand">)).should eq "Brand"
    literal_text_outside_translate(%(<img src="/a.svg" alt="">)).should be_empty
    literal_text_outside_translate(%(<button aria-label="{% translate 'a.b' %}"></button>)).should be_empty
    literal_text_outside_translate(%(<div data-action="turbo:frame-load->list-state#frameLoaded"></div>)).should be_empty

    templates = Dir.glob("src/templates/**/*.html") + Dir.glob("src/apps/*/templates/**/*.html")
    templates.should_not be_empty

    templates.sort.each do |path|
      remaining = literal_text_outside_translate(File.read(path))
      remaining.should be_empty, "Literal text found outside {% translate %} in #{path}: #{remaining.inspect}"
    end
  end

  it "renders theme attributes and theme-color meta tags according to ADR-0013" do
    raw_request = ::HTTP::Request.new("GET", "/sign-in", ::HTTP::Headers{"Host" => "127.0.0.1"})
    request = Marten::HTTP::Request.new(raw_request)
    template = Marten.templates.get_template("layouts/base.html")

    light_html = template.render({"locale" => "en", "theme" => "light", "request" => request})
    light_html.should contain(%(<html lang="en" data-theme="light">))
    light_html.should contain(%(<meta name="theme-color" content="#F7F6F1">))
    light_html.should_not contain("prefers-color-scheme")

    dark_html = template.render({"locale" => "en", "theme" => "dark", "request" => request})
    dark_html.should contain(%(<html lang="en" data-theme="dark">))
    dark_html.should contain(%(<meta name="theme-color" content="#101B16">))
    dark_html.should_not contain("prefers-color-scheme")

    system_html = template.render({"locale" => "en", "theme" => "system", "request" => request})
    system_html.should contain(%(<html lang="en">))
    system_html.should_not contain("data-theme=")
    system_html.should contain(%(media="(prefers-color-scheme: light)" content="#F7F6F1"))
    system_html.should contain(%(media="(prefers-color-scheme: dark)" content="#101B16"))
  end

  it "renders /sign-in in English by default and German via Accept-Language, with nonce'd importmap" do
    en_response = Marten::Spec.client.get("/sign-in")
    en_response.status.should eq 200
    en_response.content.should contain(%(<html lang="en">))
    en_response.content.should contain("Sign in to hedgerow")
    en_response.content.should_not contain("data-theme=")
    en_response.content.should contain(%(media="(prefers-color-scheme: dark)"))

    nonce_match = en_response.content.match(/<meta name="csp-nonce" content="([^"]+)">/)
    nonce_match.should_not be_nil
    nonce = nonce_match.not_nil![1]
    nonce.should_not be_empty
    en_response.content.should contain(%(<script type="importmap" nonce="#{nonce}">))
    en_response.content.should contain(%(<script type="module" src="/assets/js/application.js"></script>))

    de_response = Marten::Spec.client.get("/sign-in", headers: {"Accept-Language" => "de"})
    de_response.status.should eq 200
    de_response.content.should contain(%(<html lang="de">))
    de_response.content.should contain("Bei hedgerow anmelden")
  end
end

private def error_messages(html : String) : Array(String)
  html.scan(/<p class="app-(?:field-error|notice app-notice-error)"[^>]*>(.*?)<\/p>/m)
    .map(&.[1].gsub(/<[^>]+>/, "").strip)
    .reject(&.empty?)
end

# Every form, submitted with invalid input, in the given language.
private def invalid_submissions(language : String) : Array(String)
  Marten.cache.clear # the rate limits count both runs otherwise
  Accounts::User.all.delete
  Accounts::User.create!(email: "admin@example.test", password: SpecAccounts.password_hash, admin: true)
  user = SpecAccounts.create_user("user@example.test")
  subscription = SpecFeeds.subscribe(user, SpecFeeds.feed("https://#{language}.example.test/feed"))
  folder = Feeds::Folder.create!(user: user, name: "Folder")
  Feeds::Folder.create!(user: user, name: "Taken")
  headers = {"Accept-Language" => language}
  forms = {
    "/sign-in"                       => [{"email" => "", "password" => ""}, {"email" => "user@example.test", "password" => "wrong password!"}],
    "/sign-up"                       => [{"email" => "not an e-mail", "password" => "short"}, {"email" => "user@example.test", "password" => "ä" * 37}, {"email" => "", "password" => ""}],
    "/settings/theme"                => [{"theme" => "neon"}, {"theme" => ""}],
    "/settings/locale"               => [{"locale" => "fr"}],
    "/settings/time-zone"            => [{"time_zone" => "Mars/Olympus_Mons"}, {"time_zone" => ""}],
    "/settings/password"             => [{"current_password" => "wrong password!", "new_password" => "a fine new passphrase"}, {"current_password" => "", "new_password" => "short"}],
    "/settings/delete-account"       => [{"password" => "wrong password!"}, {"password" => ""}],
    "/feeds/new"                     => [{"url" => ""}, {"url" => "ftp://example.test/feed"}, {"url" => "http://10.0.0.1/"}],
    "/feeds/#{subscription.pk}/edit" => [{"title" => "x" * 256}, {"folder_id" => "0"}],
    "/folders/new"                   => [{"name" => ""}, {"name" => "Taken"}],
    "/folders/#{folder.pk}/edit"     => [{"name" => "x" * 101}, {"name" => "Taken"}],
    "/opml/import"                   => [{} of String => String],
  }
  previous = Hedgerow.settings.registration
  Hedgerow.settings.registration = "open"
  messages = [] of String
  forms.each do |path, submissions|
    submissions.each do |data|
      browser = path.starts_with?("/sign") ? Browser.new : Browser.new.sign_in_as(user)
      response = browser.post(path, data, headers: headers)
      response.status.should eq(422), "#{path} #{data} answered #{response.status}"
      found = error_messages(response.content)
      found.should_not be_empty, "#{path} #{data} showed no error"
      messages.concat(found)
    end
  end
  messages
ensure
  Hedgerow.settings.registration = previous.not_nil! if previous
end

describe "Form errors in German (ADR-0014)" do
  it "shows no error message under de that equals the English one" do
    english = invalid_submissions("en")
    german = invalid_submissions("de")
    german.size.should eq english.size
    (german & english).should eq([] of String)
    german.join(" ").should_not contain("missing translation")
    english.join(" ").should_not contain("missing translation")
  end
end
