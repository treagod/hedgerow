# Crystal 1.21's URI parser adds up the port's digits with checked Int32 arithmetic, so a port of ten
# or more digits ("http://example.test:99999999999/") raises OverflowError instead of URI::Error.
# Callers that rescue URI::Error crash on it: the sanitize shard's first pass refused a whole article
# for one such link, `Fetching::Sanitizer.url` raised out of the feed parser for one entry link, and
# extraction and robots raised where they promise nil or false. Such a port is a URI::Error here.
#
# DELETE THIS FILE once Crystal fixes `URI::Parser#parse_port` (draft:
# docs/upstream/crystal-uri-port-overflow.md), and drop the require in src/project.cr.
# spec/hedgerow/uri_port_overflow_spec.cr proves it either way.
class URI
  struct Parser
    private def parse_port
      previous_def
    rescue OverflowError
      raise URI::Error.new("Invalid URI: bad port at character #{@ptr}")
    end
  end
end
