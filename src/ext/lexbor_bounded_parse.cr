require "lexbor"

# Three shapes make lexbor 3.0.0's parser quadratic (docs/upstream/lexbor-quadratic-parse.md):
# - each block start tag looks down the stack of open elements for a <p> in button scope, so N
#   nested elements cost O(N²): 100,000 nested <div> (1.1 MB) parse in 9 s, 5 MB in minutes;
# - each <option> inserted into a <select> runs the selectedness algorithm over all of its options:
#   20,000 take 0.5 s, the 600,000 that fit in 5 MB take minutes;
# - each attribute of a tag is compared with all the earlier ones, twice (the tokenizer drops
#   duplicates, the tree checks the element): 20,000 distinct attributes take 0.5 s.
# `Lexbor::Parser.bounded` refuses all three with a LibError, and a page with more nodes than
# *max_nodes* too (each takes about 200 bytes of memory outside the GC). It counts "<option" before
# parsing; it parses in chunks and stops once more elements are open than *max_depth* or the tag
# being read has more attributes than *max_attributes*; and it sees each token before the tree does.
# Browsers cap the depth too (Blink at 512).
module Lexbor
  lib Lib
    fun html_parser_tree_noi = lxb_html_parser_tree_noi(parser : Void*) : Void*
    fun html_parser_tokenizer_noi = lxb_html_parser_tokenizer_noi(parser : Void*) : HtmlTokenizerT
    fun array_length_noi = lexbor_array_length_noi(array : Void*) : LibC::SizeT

    # The first fields of lxb_html_tokenizer_t in lexbor 3.0.0 (struct lxb_html_tokenizer).
    struct HtmlTokenizerHead
      state : Void*
      state_return : Void*
      callback_token_done : HtmlTokenizerTokenF
      callback_token_ctx : Void*
      tags : Void*
      attrs : Void*
      attrs_mraw : Void*
      mraw : Void*
      token : HtmlTokenT
    end
  end

  class Parser
    # Byte offsets (offsetof) in lexbor 3.0.0 on 64-bit: the document's parser, the tree's document
    # and its stack of open elements. `tree` checks the first two against each other, and the
    # tokenizer's callback context against the tree.
    private PARSER_OFFSET        =  208
    private TREE_DOCUMENT_OFFSET =    8
    private OPEN_OFFSET          =   32
    private CHUNK                = 1024
    private OPTION               = "option".to_slice

    # Sits between lexbor's tokenizer and its tree; ctx is the Guard.
    private GUARD = ->(tkz : Lib::HtmlTokenizerT, token : Lib::HtmlTokenT, ctx : Void*) do
      guard = ctx.as(Guard)
      if guard.refuse?(token)
        Pointer(Lib::HtmlToken).null # the tokenizer stops with an error status
      else
        guard.tree_callback.call(tkz, token, guard.tree)
      end
    end

    private class Guard
      getter tree_callback : Lib::HtmlTokenizerTokenF
      getter tree : Void*
      getter error : String? = nil
      @nodes = 0

      def initialize(@tree_callback, @tree, @max_attributes : Int32, @max_nodes : Int32)
      end

      def refuse?(token : Lib::HtmlTokenT) : Bool
        if Guard.attributes(token, @max_attributes) > @max_attributes
          @error = "a tag with more than #{@max_attributes} attributes"
        elsif (token.value.type_ & Lib::HtmlTokenTypeT::LXB_HTML_TOKEN_TYPE_CLOSE).to_i == 0 && (@nodes += 1) > @max_nodes
          @error = "more than #{@max_nodes} nodes"
        end
        !@error.nil?
      end

      # The attributes of *token*, counted up to one more than *limit*.
      def self.attributes(token : Lib::HtmlTokenT, limit : Int32) : Int32
        count = 0
        attr = token.value.attr_first
        while !attr.null? && count <= limit
          count += 1
          attr = attr.value.next
        end
        count
      end
    end

    def self.bounded(html : String, max_depth : Int32 = 256, max_options : Int32 = 2_000,
                     max_attributes : Int32 = 128, max_nodes : Int32 = 300_000) : self
      bytes = html.to_slice
      options = 0
      position = 0
      # Bytes, not a Regex: PCRE2 raises on invalid UTF-8, which lexbor parses as it is.
      while open = bytes.index('<'.ord.to_u8, position)
        position = open + 1
        next unless (0...OPTION.size).all? { |i| (byte = bytes[position + i]?) && byte | 0x20_u8 == OPTION[i] }
        options += 1
        raise LibError.new("more than #{max_options} <option>") if options > max_options
      end
      new.parse_bounded(bytes, max_depth, max_attributes, max_nodes)
    end

    protected def parse_bounded(slice : Bytes, max_depth : Int32, max_attributes : Int32, max_nodes : Int32) : self
      parse_stream_start
      tree, tkz = tree_and_tokenizer
      head = tkz.as(Lib::HtmlTokenizerHead*)
      guard = Guard.new(head.value.callback_token_done, tree, max_attributes, max_nodes)
      Lib.html_tokenizer_callback_token_done_set(tkz, GUARD, guard.as(Void*))
      offset = 0
      while offset < slice.size
        size = Math.min(CHUNK, slice.size - offset)
        begin
          parse_stream_load_slice(slice[offset, size]) # frees the document when the guard refused
        rescue error : LibError
          raise guard.error.try { |reason| LibError.new(reason) } || error
        end
        offset += size
        reason = if Lib.array_length_noi((tree.as(UInt8*) + OPEN_OFFSET).as(Void**).value) > max_depth
                   "more than #{max_depth} elements open"
                 elsif Guard.attributes(head.value.token, max_attributes) > max_attributes
                   "a tag with more than #{max_attributes} attributes" # one still being read
                 end
        next unless reason
        free
        raise LibError.new(reason)
      end
      parse_stream_finish
      Lib.html_tokenizer_callback_token_done_set(tkz, guard.tree_callback, tree) # for later fragment parses
      self
    end

    private def tree_and_tokenizer : {Void*, Lib::HtmlTokenizerT}
      parser = (@doc.as(Void*).as(UInt8*) + PARSER_OFFSET).as(Void**).value
      tree = Lib.html_parser_tree_noi(parser)
      tkz = Lib.html_parser_tokenizer_noi(parser)
      unless (tree.as(UInt8*) + TREE_DOCUMENT_OFFSET).as(Void**).value == @doc.as(Void*) &&
             tkz.as(Lib::HtmlTokenizerHead*).value.callback_token_ctx == tree
        free
        raise LibError.new("lexbor's struct layout is not the one src/ext/lexbor_bounded_parse.cr expects")
      end
      {tree, tkz}
    end
  end
end
