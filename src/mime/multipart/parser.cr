module MIME::Multipart
  # Parses multipart MIME messages.
  #
  # ### Example
  #
  # ```
  # require "mime/multipart"
  #
  # multipart = "--aA40\r\nContent-Type: text/plain\r\n\r\nbody\r\n--aA40--"
  # parser = MIME::Multipart::Parser.new(IO::Memory.new(multipart), "aA40")
  #
  # while parser.has_next?
  #   parser.next do |headers, io|
  #     headers["Content-Type"] # => "text/plain"
  #     io.gets_to_end          # => "body"
  #   end
  # end
  # ```
  #
  # Please note that the IO object yielded by `#next` is only valid until the
  # block returns.
  class Parser
    # Creates a new `Multipart::Parser` which parses *io* with multipart
    # boundary *boundary*.
    def initialize(@io : IO, @boundary : String)
      @state = State::PREAMBLE
      @dash_boundary = "--#{@boundary}"
      @delimiter = "\r\n#{@dash_boundary}"
    end

    # Parses the next body part and yields headers as `HTTP::Headers` and the
    # body text as an `IO`.
    #
    # This method yields once instead of returning the values, because the IO
    # object yielded to the block is only valid while the block is executing.
    # The IO object will be closed as soon as the block returns. To store the
    # content of the body part for longer than the block, the IO must be read
    # into memory.
    #
    # ```
    # require "mime/multipart"
    #
    # multipart = "--aA40\r\nContent-Type: text/plain\r\n\r\nbody\r\n--aA40--"
    # parser = MIME::Multipart::Parser.new(IO::Memory.new(multipart), "aA40")
    # parser.next do |headers, io|
    #   headers["Content-Type"] # => "text/plain"
    #   io.gets_to_end          # => "body"
    # end
    # ```
    def next(&)
      raise Multipart::Error.new "Multipart parser already finished parsing" if @state.finished?
      raise Multipart::Error.new "Multipart parser is in an errored state" if @state.errored?

      if @state.preamble?
        # Discard preamble
        preamble_io = IO::Delimited.new(@io, read_delimiter: @dash_boundary)
        preamble_io.skip_to_end

        fail("no parts") if close_delimiter?
        @state = State::BODY_PART
      end

      if @state.body_part?
        body_io = IO::Delimited.new(@io, read_delimiter: @delimiter)
        headers = parse_headers(body_io)

        begin
          yield headers, body_io
        rescue ex
          # The parser can't be used after this, so there is no need to read the
          # rest of the part. Doing so could block, or fail and hide *ex*.
          @state = State::ERRORED
          body_io.close
          raise ex
        ensure
          # Also runs when the block is left with `break`
          unless @state.errored?
            body_io.skip_to_end
            body_io.close

            @state = State::FINISHED if close_delimiter?
          end
        end
      end
    rescue ex
      @state = State::ERRORED
      raise ex
    end

    # True if `#next` can be called legally.
    def has_next? : Bool
      !@state.finished? && !@state.errored?
    end

    private def parse_headers(io)
      headers = HTTP::Headers.new

      while line = io.gets(chomp: false)
        if line == "\r\n"
          # Finished parsing
          return headers
        end

        name, value = HTTP.parse_header(line)
        headers.add(name, value)
      end

      headers
    end

    # This method is used directly after reading a boundary, to determine if
    # it's a close delimiter or not.
    #
    # If it's not a close delimiter, it eats the transport padding and crlf
    # after a delimiter.
    private def close_delimiter?
      transport_padding_crlf = @io.gets("\r\n")
      fail("EOF reading delimiter") unless transport_padding_crlf

      if transport_padding_crlf != "\r\n"
        return true if transport_padding_crlf.starts_with?("--")

        fail("EOF reading delimiter padding") unless transport_padding_crlf.ends_with?("\r\n")

        0.upto(transport_padding_crlf.bytesize - 3) do |i| # 3 constant to ignore "\r\n" at end
          byte = transport_padding_crlf.to_unsafe[i]
          fail("padding contained non-whitespace character") unless byte.in?(' '.ord, '\t'.ord)
        end
      end

      false
    end

    private def fail(msg)
      raise Multipart::Error.new "Failed to parse multipart message: " + msg
    end
  end
end
