require "../../spec_helper"

describe "Account deletion (ADR-0029)" do
  it "deletes nothing for a wrong password" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    user = SpecAccounts.create_user("user@example.test", admin: true)
    invitation, _ = Accounts::Invitation.issue(user)
    browser = Browser.new.sign_in_as(user)
    second = Browser.new.sign_in_as(user)
    response = browser.post("/settings/delete-account", {"password" => "not my password"})
    response.status.should eq 422
    response.content.should contain("The password is wrong.")
    Accounts::User.filter(pk: user.pk).exists?.should be_true
    Accounts::Session.filter(user: user).count.should eq 2
    Accounts::Invitation.filter(pk: invitation.pk).exists?.should be_true
    second.get("/settings").status.should eq 200
  end

  it "deletes the user and their sessions and invitations, signs out and clears site data" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    other_admin = SpecAccounts.create_user("admin2@example.test", admin: true)
    invited = SpecAccounts.create_user("invited@example.test")
    created, _ = Accounts::Invitation.issue(admin)
    used, _ = Accounts::Invitation.issue(other_admin)
    used.use!(admin).should be_true

    phone = Browser.new.sign_in_as(admin)
    laptop = Browser.new.sign_in_as(admin)
    response = laptop.post("/settings/delete-account", {"password" => SpecAccounts::PASSWORD})
    response.status.should eq 302
    response.headers["Location"].should eq "/sign-in"
    response.headers["Clear-Site-Data"].should eq %("cache", "storage")
    laptop.session_key.should be_nil

    Accounts::User.filter(pk: admin.pk).exists?.should be_false
    Accounts::Session.filter(user_id: admin.pk).count.should eq 0
    Accounts::Invitation.filter(pk: created.pk).exists?.should be_false
    used.reload.used_by_id.should be_nil
    phone.get("/settings").status.should eq 302
    Accounts::User.filter(pk: invited.pk).exists?.should be_true
  end

  it "leaves no row with the user's id in any table" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    user = SpecAccounts.create_user("user@example.test", admin: true)
    Accounts::Invitation.issue(user)
    used, _ = Accounts::Invitation.issue(admin)
    used.use!(user)
    Browser.new.sign_in_as(user)
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed, folder: Feeds::Folder.create!(user: user, name: "News"))
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a") + SpecFeeds.item("b")))
    Feeds::UserEntry.filter(user: user).order(:id).first!.star!

    # Every reference to a user, in every app, so a table added later is checked too.
    references = Marten.apps.app_configs.flat_map(&.models).flat_map do |model|
      model.fields.select(Marten::DB::Field::ManyToOne).select(&.related_model.==(Accounts::User)).map { |field| {model, field} }
    end
    references.map { |(model, field)| "#{model.db_table}.#{field.db_column!}" }.should contain("user_entries.user_id")
    rows = ->(model : Marten::DB::Model.class, column : String) do
      Marten::DB::Connection.default.open(&.scalar("SELECT COUNT(*) FROM #{model.db_table} WHERE #{column} = #{user.pk}").as(Int64))
    end
    references.each do |(model, field)|
      field.on_delete.should_not eq(Marten::DB::Deletion::Strategy::DO_NOTHING), "#{model.db_table}.#{field.db_column!}"
      rows.call(model, field.db_column!).should be > 0 # the check below is not vacuous
    end

    Browser.new.sign_in_as(user).post("/settings/delete-account", {"password" => SpecAccounts::PASSWORD}).status.should eq 302
    references.each { |(model, field)| rows.call(model, field.db_column!).should eq(0), "#{model.db_table}.#{field.db_column!}" }
    Feeds::Feed.filter(pk: feed.pk).exists?.should be_true # shared, removed by the cleanup once unused
  end

  it "keeps the account when the password was reset after it was checked" do
    SpecAccounts.create_user("admin@example.test", admin: true)
    user = SpecAccounts.create_user("user@example.test")
    checked_hash = user.password.not_nil!
    Accounts::User.get!(pk: user.pk).replace_password("a brand new passphrase").should be_true

    Accounts::DeleteUser.call(user, checked_hash).should be_false
    Accounts::User.filter(pk: user.pk).exists?.should be_true
    Accounts::DeleteUser.call(user, user.reload.password).should be_true
    Accounts::User.filter(pk: user.pk).exists?.should be_false
  end

  it "refuses the last admin and says why" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    browser = Browser.new.sign_in_as(admin)
    message = "You are the last admin."
    page = browser.get("/settings").content
    page.should contain(message)
    page.should_not contain(%(action="/settings/delete-account"))

    response = browser.post("/settings/delete-account", {"password" => SpecAccounts::PASSWORD})
    response.status.should eq 422
    response.content.should contain(message)
    Accounts::User.filter(pk: admin.pk).exists?.should be_true
  end

  it "runs the same deletion for the admin's delete user" do
    admin = SpecAccounts.create_user("admin@example.test", admin: true)
    user = SpecAccounts.create_user("user@example.test", admin: true)
    created, _ = Accounts::Invitation.issue(user)
    victim = Browser.new.sign_in_as(user)

    Browser.new.sign_in_as(admin).post("/admin/users/#{user.pk}/delete").status.should eq 302
    Accounts::User.filter(pk: user.pk).exists?.should be_false
    Accounts::Session.filter(user_id: user.pk).count.should eq 0
    Accounts::Invitation.filter(pk: created.pk).exists?.should be_false
    victim.get("/settings").status.should eq 302

    Accounts::DeleteUser.call(admin).should be_false
    Accounts::User.filter(pk: admin.pk).exists?.should be_true
  end
end
