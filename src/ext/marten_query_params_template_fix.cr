# Local copy of Marten commit 6179eb89 ("Fix crashes when rendering request query parameters in
# templates", PR martenframework/marten#448), which is not on Marten's main yet (ADR-0002).
#
# DELETE THIS FILE once #448 is merged: then re-pin `marten` in shard.yml (and
# shard.override.yml) to a main commit that contains it, and drop the require in src/project.cr.
# `Marten::Template::Value#resolve_attribute` below is a copy of the method at b4937ace with the
# three changed lines from 6179eb89; re-check it whenever the Marten pin moves.
# Covered by spec/hedgerow/query_params_template_fix_spec.cr.

module Marten
  module Template
    module CanDefineTemplateAttributes
      # :nodoc:
      # Wrap attribute values before Crystal combines return types from different objects.
      def resolve_template_value(key : String) : Value
        Value.from(resolve_template_attribute(key))
      end
    end

    class Value
      private def resolve_attribute(key)
        object = raw

        attempt_attribute_resolution_after_failed_collection_lookup = false

        if object.responds_to?(:[]) && !object.is_a?(Array) && !object.is_a?(::Bytes) && !object.is_a?(String) &&
           !object.is_a?(Marten::Template::Object)
          begin
            return object[key.to_s]
          rescue KeyError
            attempt_attribute_resolution_after_failed_collection_lookup = true
          end
        elsif object.is_a?(Indexable) && !object.is_a?(Marten::Template::Object) && key.responds_to?(:to_i)
          begin
            return object[key.to_i]
          rescue ArgumentError | IndexError
            attempt_attribute_resolution_after_failed_collection_lookup = true
          end
        elsif object.responds_to?(:resolve_template_attribute)
          return object.resolve_template_value(key.to_s)
        end

        if attempt_attribute_resolution_after_failed_collection_lookup
          res = object.responds_to?(:resolve_template_attribute) ? object.resolve_template_value(key.to_s) : nil
          return res if !res.nil? && !res.raw.nil?
        end

        raise Errors::UnknownVariable.new
      end
    end
  end
end
