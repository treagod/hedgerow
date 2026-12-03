require "../../spec_helper"

describe "Settings (ADR-0013, 0014, 0026)" do
  it "renders data-theme for light and dark, and both theme-color metas for system" do
    {"light" => "#F7F6F1", "dark" => "#101B16"}.each do |theme, color|
      user = SpecAccounts.create_user("#{theme}@example.test", theme: theme)
      html = Browser.new.sign_in_as(user).get("/settings").content
      html.should contain(%(<html lang="en" data-theme="#{theme}">))
      html.should contain(%(<meta name="theme-color" content="#{color}">))
      html.should_not contain("prefers-color-scheme")
    end

    user = SpecAccounts.create_user("system@example.test")
    html = Browser.new.sign_in_as(user).get("/settings").content
    html.should contain(%(<html lang="en">))
    html.should_not contain("data-theme=")
    html.should contain(%(media="(prefers-color-scheme: light)" content="#F7F6F1"))
    html.should contain(%(media="(prefers-color-scheme: dark)" content="#101B16"))
  end

  it "stores the theme from the form and refuses an unknown one" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    response = browser.post("/settings/theme", {"theme" => "dark"})
    response.status.should eq 302
    response.headers["Location"].should eq "/settings?saved=1"
    user.reload.theme.should eq "dark"
    page = browser.get("/settings?saved=1").content
    page.should contain(%(data-theme="dark"))
    page.should contain("Saved.")

    browser.post("/settings/theme", {"theme" => "neon"}).status.should eq 422
    user.reload.theme.should eq "dark"
  end

  it "answers 204 to the theme controller's background save, and leaves a signed-out one to sign-in" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    background = {"X-Hedgerow-Background" => "1"}
    response = browser.post("/settings/theme", {"theme" => "dark", "next" => "/unread"}, headers: background)
    response.status.should eq 204
    user.reload.theme.should eq "dark"

    response = Browser.new.post("/settings/theme", {"theme" => "light"}, headers: background)
    response.status.should eq 302
    response.headers["Location"].should eq "/sign-in"
    user.reload.theme.should eq "dark"
  end

  it "returns to the page the sidebar's theme form sits on, but only to a local path" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    response = browser.post("/settings/theme", {"theme" => "dark", "next" => "/feeds/3/entries/9?show=all"})
    response.headers["Location"].should eq "/feeds/3/entries/9?show=all"
    {"//evil.example/", "https://evil.example/", "/\\evil.example", "unread", "/a\nb"}.each do |target|
      response = browser.post("/settings/theme", {"theme" => "light", "next" => target})
      response.headers["Location"].should eq "/settings?saved=1"
    end
  end

  it "renders in the shell with the sidebar; the theme switch is one submit button per theme" do
    user = SpecAccounts.create_user("user@example.test", theme: "dark")
    browser = Browser.new.sign_in_as(user)
    page = browser.get("/settings").content
    page.should contain(%(<turbo-frame id="sidebar"))
    page.should contain(%(href="/settings" aria-current="page"))
    page.should contain(%(<input type="hidden" name="next" value="/settings">))
    page.should contain(%(name="theme" value="dark" aria-pressed="true"))
    page.should contain(%(name="theme" value="light" aria-pressed="false"))
    page.should contain(%(href="/opml/export"))

    # A form re-rendered after a POST is no page to return to (its URL only takes POST).
    page = browser.post("/settings/password", {"current_password" => "wrong", "new_password" => "x" * 12}).content
    page.should contain(%(<turbo-frame id="sidebar"))
    page.should_not contain(%(name="next"))
  end

  it "mirrors the theme into the hedgerow_theme cookie for the signed-out pages" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    user = SpecAccounts.create_user("user@example.test", theme: "dark")
    browser = Browser.new.sign_in_as(user)
    browser.get("/settings")
    cookie = browser.set_cookie("hedgerow_theme").not_nil!
    cookie.value.should eq "dark"
    cookie.http_only.should be_true
    cookie.samesite.should eq HTTP::Cookie::SameSite::Lax
    cookie.secure.should be_false
    cookie.path.should eq "/"
    cookie.expires.not_nil!.should be_close(Time.utc + 365.days, 1.minute)

    # Unchanged theme: no new cookie.
    browser.get("/settings")
    browser.set_cookie("hedgerow_theme").should be_nil

    browser.post("/sign-out")
    page = browser.get("/sign-in").content
    page.should contain(%(<html lang="en" data-theme="dark">))

    stranger = Browser.new
    stranger.jar["hedgerow_theme"] = "neon"
    stranger.get("/sign-in").content.should_not contain("data-theme=")
  end

  it "renders German for locale de and for Accept-Language: de without a stored locale" do
    german = SpecAccounts.create_user("de@example.test", locale: "de")
    html = Browser.new.sign_in_as(german).get("/settings").content
    html.should contain(%(<html lang="de">))
    html.should contain("Einstellungen")

    browser_language = SpecAccounts.create_user("browser@example.test")
    html = Browser.new.sign_in_as(browser_language).get("/settings", headers: {"Accept-Language" => "de"}).content
    html.should contain(%(<html lang="de">))

    english = SpecAccounts.create_user("en@example.test", locale: "en")
    html = Browser.new.sign_in_as(english).get("/settings", headers: {"Accept-Language" => "de"}).content
    html.should contain(%(<html lang="en">))
  end

  it "stores the locale from the form, empty meaning the browser's" do
    user = SpecAccounts.create_user("user@example.test")
    browser = Browser.new.sign_in_as(user)
    browser.post("/settings/locale", {"locale" => "de"}).status.should eq 302
    user.reload.locale.should eq "de"
    browser.get("/settings").content.should contain("Einstellungen")
    browser.post("/settings/locale", {"locale" => ""}).status.should eq 302
    user.reload.locale.should be_nil
    browser.post("/settings/locale", {"locale" => "fr"}).status.should eq 422
  end

  it "turns the single-key shortcuts off and on again, and lists them (WCAG 2.1.4)" do
    user = SpecAccounts.create_user("user@example.test")
    user.keyboard_shortcuts?.should be_true
    browser = Browser.new.sign_in_as(user)
    page = browser.get("/settings").content
    page.should contain %(<input type="checkbox" name="shortcuts" value="1" aria-describedby="shortcuts-hint" checked>)
    page.should contain %(<dt><kbd>j</kbd></dt><dd>Next article</dd>)
    reader = browser.get("/unread").content
    reader.should contain %(data-controller="list-state keyboard")
    reader.should contain "keydown@document->keyboard#press"
    reader.should contain %(id="keyboard-help")

    # Unchecked, the box sends nothing: off. The reader then has no keys and no help for them.
    browser.post("/settings/shortcuts", {} of String => String).status.should eq 302
    user.reload.keyboard_shortcuts?.should be_false
    reader = browser.get("/unread").content
    reader.should contain %(data-controller="list-state")
    reader.should_not contain "keyboard#press"
    reader.should_not contain %(id="keyboard-help")
    browser.get("/settings").content.should contain %(aria-describedby="shortcuts-hint">)

    browser.post("/settings/shortcuts", {"shortcuts" => "1"}).status.should eq 302
    user.reload.keyboard_shortcuts?.should be_true
    browser.get("/unread").content.should contain "keydown@document->keyboard#press"
  end

  it "stores a valid IANA time zone and refuses an unknown one" do
    user = SpecAccounts.create_user("user@example.test")
    user.time_zone.should eq "UTC"
    browser = Browser.new.sign_in_as(user)
    page = browser.get("/settings").content
    page.should contain("<option selected>UTC</option>")
    page.should contain("<option>Europe/Berlin</option>")

    browser.post("/settings/time-zone", {"time_zone" => "Europe/Berlin"}).status.should eq 302
    user.reload.time_zone.should eq "Europe/Berlin"

    {"Mars/Olympus_Mons", "../../etc/passwd", "Local", ""}.each do |zone|
      response = browser.post("/settings/time-zone", {"time_zone" => zone})
      response.status.should eq 422
    end
    browser.last.content.should contain(%(aria-invalid="true"))
    user.reload.time_zone.should eq "Europe/Berlin"
    browser.post("/settings/time-zone", {"time_zone" => "Mars/Olympus_Mons"}).content.should contain("Choose a time zone from the list.")
  end
end
