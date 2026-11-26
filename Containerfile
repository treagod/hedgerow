# syntax=docker/dockerfile:1

FROM docker.io/crystallang/crystal:1.21.0-alpine AS build

WORKDIR /app
ENV SKIP_MARTEN_CLI_PRECOMPILATION=true
ENV XDG_CACHE_HOME=/app/cache

RUN apk add --no-cache sqlite-dev sqlite-static gmp-static

COPY shard.yml shard.lock shard.override.yml ./
RUN shards install --production --skip-postinstall && \
    crystal lib/lexbor/src/ext/build_ext.cr

COPY config ./config
COPY src ./src
COPY manage.cr LICENSE THIRD_PARTY_NOTICES.md ./

RUN mkdir -p bin && \
    crystal build --release --static src/server.cr -o bin/server && \
    crystal build --release --static manage.cr -o bin/manage

RUN MARTEN_ENV=production \
    HEDGEROW_SECRET_KEY=build-only \
    HEDGEROW_ALLOWED_HOSTS=build.example \
    /app/bin/manage lucide sync && \
    MARTEN_ENV=production \
    HEDGEROW_SECRET_KEY=build-only \
    HEDGEROW_ALLOWED_HOSTS=build.example \
    /app/bin/manage collectassets --fingerprint --no-input && \
    MARTEN_ENV=production \
    HEDGEROW_SECRET_KEY=build-only \
    HEDGEROW_ALLOWED_HOSTS=build.example \
    /app/bin/manage collectartifacts --no-input --dest-path /app/artifacts

# Rewrite relative url("../...") references in collected stylesheets to fingerprinted manifest URLs
# so @font-face (and any future CSS assets) match <link rel="preload"> with zero 404s or duplicate downloads.
RUN crystal eval ' \
  require "json"; require "digest/md5"; \
  manifest = Hash(String, String).from_json(File.read("src/manifest.json")); \
  manifest.keys.each do |css_key| \
    next unless css_key.starts_with?("css/") && css_key.ends_with?(".css"); \
    old_rel = manifest[css_key]; \
    old_path = File.join("assets", old_rel); \
    next unless File.exists?(old_path); \
    css = File.read(old_path); \
    rewritten = css.gsub(/url\((["\x27]?)\.\.\/([^"\x27)]+)\1\)/) do |match, m| \
      quote = m[1]; \
      asset_key = m[2]; \
      if fp = manifest[asset_key]?; \
        "url(#{quote}../#{fp}#{quote})"; \
      elsif asset_key.starts_with?("fonts/"); \
        raise("Missing font in manifest: #{asset_key}"); \
      else; \
        match; \
      end; \
    end; \
    next if rewritten == css; \
    digest = Digest::MD5.hexdigest(rewritten)[0, 12]; \
    base = css_key.rchop(".css"); \
    new_rel = "#{base}.#{digest}.css"; \
    new_path = File.join("assets", new_rel); \
    File.delete(old_path) if old_path != new_path && File.exists?(old_path); \
    File.write(new_path, rewritten); \
    manifest[css_key] = new_rel; \
  end; \
  File.write("src/manifest.json", manifest.to_json) \
'

FROM docker.io/library/alpine:3.22.8

WORKDIR /app
ENV MARTEN_ENV=production
ENV XDG_CACHE_HOME=/app/cache

RUN apk add --no-cache ca-certificates tzdata && \
    adduser -D -u 10001 -H -s /sbin/nologin hedgerow && \
    mkdir -p /app/data && \
    chown 10001:10001 /app/data

COPY --from=build /app/bin /app/bin
COPY --from=build /app/assets /app/assets
COPY --from=build /app/cache/marten-lucide /app/cache/marten-lucide
# Templates and locales of every app and of Marten, plus the Stimulus controllers the importmap's
# pin_all_from reads (Hedgerow::App#artifact_dirs), at their build paths under /app: the build and
# runtime stages share WORKDIR /app, so Marten finds them without setting root_path.
COPY --from=build /app/artifacts/ /app/
COPY --from=build /app/src/manifest.json /app/src/manifest.json
COPY --from=build /app/LICENSE /app/THIRD_PARTY_NOTICES.md /app/

VOLUME ["/app/data"]
USER 10001
EXPOSE 8000

CMD ["/app/bin/server"]
