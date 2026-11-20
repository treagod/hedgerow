# Alpine Linux images do not ship /etc/mime.types, so register font and ES module MIME types explicitly.
MIME.register(".woff2", "font/woff2")
MIME.register(".mjs", "text/javascript")
