require "../spec_helper"

# ADR-0009: every outbound request goes through Fetching::SafeHTTP.
describe "Outbound HTTP" do
  files = Dir.glob("src/**/*", match: File::MatchOptions::DotFiles).select { |path| File.file?(path) }

  it "scans every file under src/, not only Crystal sources" do
    %w(.cr .html .js .yml).each { |ext| files.any?(&.ends_with?(ext)).should be_true, "no #{ext} file scanned" }
  end

  it "uses HTTP::Client only in Fetching::SafeHTTP" do
    offenders = files.reject(&.==("src/apps/fetching/safe_http.cr")).select do |path|
      File.read(path).includes?("HTTP::Client")
    end
    offenders.should be_empty
  end
end
