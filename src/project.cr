# Third-party shards.
require "marten"
# Before the apps: migrations and management commands under src/apps/** subclass marten/cli types.
require "marten/cli"
require "./ext/marten_query_params_template_fix"
require "./ext/marten_request_logging"
require "./ext/marten_error_headers"
require "./ext/marten_template_value_hash"
require "./ext/marten_query_aggregate_int64"
require "./ext/marten_sqlite_add_column"
require "./ext/crystal_iconv_skip_invalid"
require "./ext/crystal_uri_port_overflow"
require "./ext/lexbor_bounded_parse"
require "marten_turbo"
require "marten_stimulus"
require "marten_lucide"
require "marten_auth"
require "marten_throttle"
require "sqlite3"
require "pg"
require "lexbor"
require "sanitize"

# Database dialect and core app settings/config (loaded before settings files).
require "./db/dialect"
require "./apps/hedgerow/settings"
require "./apps/hedgerow/app"
require "./apps/hedgerow/redirect_back"
require "./apps/fetching/safe_http"

# Configuration files.
require "../config/settings/base"
require "../config/settings/development"
require "../config/settings/test"
require "../config/settings/production"
require "../config/initializers/**"

# Application code.
require "./apps/**"

# Routes.
require "../config/routes"
