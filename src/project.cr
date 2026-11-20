# Third-party shards.
require "marten"
require "./ext/marten_query_params_template_fix"
require "marten_turbo"
require "marten_stimulus"
require "marten_lucide"
require "sqlite3"
require "pg"

# Database dialect and core app settings/config (loaded before settings files).
require "./db/dialect"
require "./apps/hedgerow/settings"
require "./apps/hedgerow/app"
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
