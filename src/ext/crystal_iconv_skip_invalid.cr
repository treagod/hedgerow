# `String.new(bytes, encoding, invalid: :skip)` (and an IO decoder with `invalid: :skip`) loses valid
# characters. `String.encode` converts through a 1 KB output buffer; when it fills, iconv answers
# E2BIG ("output buffer full"), and `Crystal::Iconv#handle_invalid` skips one input byte on any error.
# So a page in ISO-8859-1 lost a character about every kilobyte of output (the extraction fixture
# `latin1` lost the space in "oder gelegt"), and the spike saw the same with UTF-8. This skips only on
# a real conversion error; E2BIG just means "call again", which the callers' loops already do.
#
# DELETE THIS FILE once Crystal fixes `handle_invalid` (draft: docs/upstream/crystal-iconv-skip-e2big.md),
# and drop the require in src/project.cr. spec/hedgerow/iconv_skip_invalid_spec.cr proves it either way.
struct Crystal::Iconv
  def handle_invalid(inbuf, inbytesleft)
    if @skip_invalid
      if inbytesleft.value > 0 && Errno.value != Errno::E2BIG
        inbuf.value += 1
        inbytesleft.value -= 1
      end
    else
      case Errno.value
      when Errno::EINVAL
        raise ArgumentError.new "Incomplete multibyte sequence"
      when Errno::EILSEQ
        raise ArgumentError.new "Invalid multibyte sequence"
      else
      end
    end
  end
end
