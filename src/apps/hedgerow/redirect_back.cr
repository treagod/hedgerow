module Hedgerow
  # "/unread", not "//host", "/\host" or "https://host" (browsers read a backslash as a slash).
  def self.local_path?(path : String) : Bool
    path.starts_with?('/') && !path.starts_with?("//") && !path.matches?(/[\\\x00-\x1f\x7f]/)
  end

  # A form's `next`, the page it came from: followed only to a path on this site.
  module RedirectBack
    private def back_or(default : String) : String
      path = request.data["next"]?.to_s
      Hedgerow.local_path?(path) ? path : default
    end
  end
end
