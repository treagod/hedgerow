require "digest/sha256"

module Pwa
  # When this server was compiled: every image build compiles it, so a deploy that changes only a
  # template or a locale (the cached `/offline`) still gets a new cache version.
  BUILD = {{ system("date -u +%Y%m%dT%H%M%SZ").strip.stringify }}

  # Names the service worker's caches (ADR-0021): the build and the asset hash.
  def self.cache_version(build : String = BUILD) : String
    Digest::SHA256.hexdigest("#{build}\n#{asset_hash}")[0, 16]
  end

  # The hash of the asset manifest, or without one (development, test) of the asset files' names,
  # sizes and times.
  def self.asset_hash : String
    manifests = Marten.assets.manifests
    parts = if manifests.empty?
              Dir.glob(Marten.project_source_root.join("src/assets/**/*").to_s).sort.map do |path|
                info = File.info(path)
                "#{path} #{info.size} #{info.modification_time.to_unix_ms}"
              end
            else
              manifests.map { |path| File.read(path) }
            end
    Digest::SHA256.hexdigest(parts.join("\n"))[0, 16]
  end
end
