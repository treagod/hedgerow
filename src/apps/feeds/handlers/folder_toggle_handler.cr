module Feeds
  # Collapses or expands a folder in the sidebar and remembers it (`collapsed=1|0`, the state wanted,
  # so sending it twice is harmless). A form, so it works without JavaScript; with Turbo only the
  # sidebar frame changes.
  class FolderToggleHandler < Marten::Handler
    include Accounts::SignedIn
    include Hedgerow::RedirectBack
    http_method_names :post

    # One UPDATE of the two columns, as the rename does: saving the loaded folder would write its old
    # name over a rename from another tab.
    def post
      folder = user.folders.filter(pk: params["id"])
      raise Marten::HTTP::Errors::NotFound.new("Not found") unless folder.exists?
      collapsed = {"1" => true, "0" => false}[request.data["collapsed"]?.to_s]?
      raise Marten::HTTP::Errors::SuspiciousOperation.new("collapsed must be 1 or 0") if collapsed.nil?
      Hedgerow::Checkpoint.reach(:folder_toggling)
      folder.update(collapsed: collapsed, updated_at: Time.utc)
      redirect(back_or("/"))
    end
  end
end
