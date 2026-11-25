# `Marten::Template::Value` defines `==` by its raw value but no `hash`, so it hashes by identity.
# Crystal's Hash finds a key by `==` alone only while it holds 8 entries or fewer; above that it looks
# keys up by hash and misses, so a template hash or NamedTuple with 9 keys or more renders every
# attribute empty, without an error. This gives `Value` the hash that agrees with its `==`.
#
# DELETE THIS FILE once Marten defines `Value#hash` itself (reported upstream), and drop the require
# in src/project.cr. spec/hedgerow/template_value_hash_spec.cr proves it either way.
module Marten
  module Template
    class Value
      def hash(hasher)
        @raw.hash(hasher)
      end
    end
  end
end
