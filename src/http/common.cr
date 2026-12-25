require "mime/media_type"
{% if !flag?(:without_zlib) %}
  require "compress/zlib"
  require "compress/gzip"
{% end %}

module HTTP
  # Default maximum permitted size (in bytes) of the request line in an HTTP request.
  MAX_REQUEST_LINE_SIZE = 8192 # 8 KB

  # Default maximum permitted combined size (in bytes) of the headers in an HTTP request.
  MAX_HEADERS_SIZE = 16_384 # 16 KB

  # :nodoc:
  enum BodyType
    OnDemand
    Prohibited
    Mandatory
  end

  SUPPORTED_VERSIONS = {"HTTP/1.0", "HTTP/1.1"}

  # :nodoc:
  record EndOfRequest
  # :nodoc:
  record HeaderLine, name : String, value : String, bytesize : Int32

  # :nodoc:
  def self.parse_headers_and_body(io, body_type : BodyType = BodyType::OnDemand, decompress = true, *, max_headers_size : Int32 = MAX_HEADERS_SIZE, &) : HTTP::Status?
    headers = Headers.new

    max_size = max_headers_size
    while header_line = read_header_line(io, max_size)
      case header_line
      when EndOfRequest
        body = nil

        if body_type.prohibited?
          body = nil
        elsif transfer_encoding = headers["Transfer-Encoding"]?
          # RFC 9112, Section 6.1: Transfer-Encoding is defined as overriding the
          # Content-Length header that must be ignored.
          case transfer_encoding
          when "chunked"
            body = ChunkedContent.new(io)
          else
            # Reject unrecognized transfer encodings
            return HTTP::Status::NOT_IMPLEMENTED
          end
        elsif content_length = content_length(headers)
          body = FixedLengthContent.new(io, content_length)
        elsif body_type.mandatory?
          body = UnknownLengthContent.new(io)
        end

        if body.is_a?(Content) && expect_continue?(headers)
          body.expects_continue = true
        end

        if decompress && body
          encoding = headers["Content-Encoding"]?
          {% if flag?(:without_zlib) %}
            case encoding
            when Nil
              # nothing
            else
              # not a format we support
              return HTTP::Status::UNSUPPORTED_MEDIA_TYPE
            end
          {% else %}
            case encoding
            when Nil
              # nothing
            when "gzip", "x-gzip"
              body = Compress::Gzip::Reader.new(body, sync_close: true)
              headers.delete("Content-Encoding")
              headers.delete("Content-Length")
            when "deflate"
              body = Compress::Zlib::Reader.new(body, sync_close: true)
              headers.delete("Content-Encoding")
              headers.delete("Content-Length")
            else
              # not a format we support
              return HTTP::Status::UNSUPPORTED_MEDIA_TYPE
            end
          {% end %}
        end

        check_content_type_charset(body, headers)

        yield headers, body
        return
      else # HeaderLine
        max_size -= header_line.bytesize
        return HTTP::Status::REQUEST_HEADER_FIELDS_TOO_LARGE if max_size < 0

        return HTTP::Status::BAD_REQUEST unless headers.add?(header_line.name, header_line.value)
      end
    end
  end

  private def self.read_header_line(io, max_size) : HeaderLine | EndOfRequest | Nil
    # Optimization: check if we have a peek buffer
    if peek = io.peek
      # peek.empty? means EOF (so bad request)
      return nil if peek.empty?

      # See if we can find \n
      index = peek.index('\n'.ord.to_u8)
      if index
        end_index = index

        # Also check (and discard) \r before that
        if index > 0 && peek[index - 1] == '\r'.ord.to_u8
          end_index -= 1
        end

        # Check if we just have "\n" or "\r\n" (so end of request)
        if end_index == 0
          io.skip(index + 1)
          return EndOfRequest.new
        end

        return HeaderLine.new name: "", value: "", bytesize: index + 1 if index > max_size

        name, value = parse_header(peek[0, end_index])
        io.skip(index + 1) # Must skip until after \n
        return nil if name.empty?
        return HeaderLine.new name: name, value: value, bytesize: index + 1
      end
    end

    line = io.gets(max_size + 1, chomp: true)
    return nil unless line
    if line.bytesize > max_size
      return HeaderLine.new name: "", value: "", bytesize: max_size
    end

    if line.empty?
      return EndOfRequest.new
    end

    name, value = parse_header(line)
    return nil if name.empty?
    HeaderLine.new name: name, value: value, bytesize: line.bytesize
  end

  private def self.check_content_type_charset(body, headers)
    return unless body

    content_type = headers["Content-Type"]?
    return unless content_type

    mime_type = MIME::MediaType.parse?(content_type)
    return unless mime_type

    charset = mime_type["charset"]?
    return if !charset || charset == "utf-8"

    body.set_encoding(charset, invalid: :skip)
  end

  # :nodoc:
  def self.parse_header(line : String) : {String, String}
    parse_header(line.to_slice)
  end

  # :nodoc:
  def self.parse_header(slice : Bytes) : {String, String}
    # This is basically
    #
    # ```
    # line = "Server: nginx"
    # name, value = line.split ':', 2
    # {name, value.lstrip(" \t")} # => {"Server", "nginx"}
    # ```
    #
    # except that it's faster because we only create 2 strings
    # instead of 3 (two from the split and one for the lstrip),
    # and there's no need for the array returned by split.

    cstr = slice.to_unsafe
    bytesize = slice.size

    # Get the colon index and name
    colon_index = slice.index(':'.ord.to_u8) || 0
    name = header_name(slice[0, colon_index])

    # Get where the header value starts (skip only HTTP optional whitespace)
    middle_index = colon_index + 1
    while middle_index < bytesize && cstr[middle_index].in?(' '.ord, '\t'.ord)
      middle_index += 1
    end

    # Get where the header value ends (chomp line)
    right_index = bytesize
    if middle_index >= right_index
      return {name, ""}
    elsif right_index > 1 && cstr[right_index - 2] == '\r'.ord.to_u8 && cstr[right_index - 1] == '\n'.ord.to_u8
      right_index -= 2
    elsif right_index > 0 && cstr[right_index - 1] == '\n'.ord.to_u8
      right_index -= 1
    end

    value = String.new(slice[middle_index, right_index - middle_index])

    {name, value}
  end

  private COMMON_HEADERS = %w(
    Accept-Encoding
    Accept-Language
    Accept-encoding
    Accept-language
    Allow
    Cache-Control
    Cache-control
    Connection
    Content-Disposition
    Content-Encoding
    Content-Language
    Content-Length
    Content-Type
    Content-disposition
    Content-encoding
    Content-language
    Content-length
    Content-type
    ETag
    Etag
    Expires
    Host
    Last-Modified
    Last-modified
    Location
    Referer
    User-Agent
    User-agent
    accept-encoding
    accept-language
    allow
    cache-control
    connection
    content-disposition
    content-encoding
    content-language
    content-length
    content-type
    etag
    expires
    host
    last-modified
    location
    referer
    user-agent
  )
    .to_h { |header| {header.to_slice, header} }

  # :nodoc:
  def self.header_name(slice : Bytes) : String
    # Check if the header name is a common one.
    # If so we avoid having to allocate a string for it.
    if slice.size < 20 && (name = COMMON_HEADERS[slice]?)
      name
    else
      String.new(slice)
    end
  end

  # :nodoc:
  def self.serialize_headers_and_body(io : IO, headers : HTTP::Headers, body : String?, body_io : IO?, version : String, *, expecting_body = false) : Nil
    if body
      serialize_headers_and_string_body(io, headers, body)
    elsif body_io
      content_length = content_length(headers)
      if content_length
        headers.serialize(io)
        io << "\r\n"
        copied = IO.copy(body_io, io)
        if copied != content_length
          raise ArgumentError.new("Content-Length header is #{content_length} but body had #{copied} bytes")
        end
      elsif body_io.is_a?(IO::Memory)
        headers.serialize(io)
        slice = body_io.to_slice + body_io.pos
        io << "Content-Length: " << slice.bytesize << "\r\n\r\n"
        io.write slice
      elsif Client::Response.supports_chunked?(version)
        headers["Transfer-Encoding"] = "chunked"
        headers.serialize(io)
        io << "\r\n"
        serialize_chunked_body(io, body_io)
      else
        body = body_io.gets_to_end
        serialize_headers_and_string_body(io, headers, body)
      end
    else
      headers.serialize(io)
      if expecting_body && !headers.has_key?("Content-Length") && !headers.has_key?("Transfer-Encoding")
        # A user agent should send Content-Length for a method that defines a
        # meaning for content, even when it's empty (RFC 9110, section 8.6)
        io << "Content-Length: 0\r\n"
      end
      io << "\r\n"
    end
  end

  def self.serialize_headers_and_string_body(io : IO, headers : HTTP::Headers, body : String) : Nil
    headers["Content-Length"] = body.bytesize.to_s
    headers.serialize(io)
    io << "\r\n"
    io << body
  end

  @[Deprecated("Use `HTTP::Headers#serialize` instead.")]
  def self.serialize_headers(io, headers)
    headers.serialize(io)
    io << "\r\n"
  end

  def self.serialize_chunked_body(io : IO, body : IO) : Nil
    buf = uninitialized UInt8[8192]
    while (buf_length = body.read(buf.to_slice)) > 0
      buf_length.to_s(io, 16)
      io << "\r\n"
      io.write(buf.to_slice[0, buf_length])
      io << "\r\n"
    end
    io << "0\r\n\r\n"
  end

  # :nodoc:
  def self.content_length(headers : HTTP::Headers) : UInt64?
    length_headers = headers.get? "Content-Length"
    return nil unless length_headers
    first_header = length_headers[0]
    if length_headers.size > 1 && length_headers.any? { |header| header != first_header }
      raise ArgumentError.new("Multiple Content-Length headers received did not match: #{length_headers}")
    end
    unless first_header[0]?.in?('-', '+')
      length = first_header.to_u64?(whitespace: false)
    end
    raise ArgumentError.new("Invalid Content-Length: #{first_header}") unless length
    length
  end

  # :nodoc:
  def self.validate_content_length(length : Int64) : Int64
    raise ArgumentError.new("Invalid Content-Length: #{length}") if length < 0

    length
  end

  # :nodoc:
  def self.keep_alive?(message) : Bool
    keep_alive = message.version != "HTTP/1.0"

    message.headers.get?("Connection").try &.each do |value|
      value.downcase.split(',') do |token|
        case token.strip(" \t")
        when "close", "upgrade"
          return false
        when "keep-alive"
          keep_alive = true
        end
      end
    end

    keep_alive
  end

  def self.expect_continue?(headers : HTTP::Headers) : Bool
    headers["Expect"]?.try(&.downcase) == "100-continue"
  end

  # Parse a time string using the formats specified by [RFC 2616](https://tools.ietf.org/html/rfc2616#section-3.3.1)
  #
  # ```
  # require "http"
  #
  # HTTP.parse_time("Sun, 14 Feb 2016 21:00:00 GMT")  # => "2016-02-14 21:00:00Z"
  # HTTP.parse_time("Sunday, 14-Feb-16 21:00:00 GMT") # => "2016-02-14 21:00:00Z"
  # HTTP.parse_time("Sun Feb 14 21:00:00 2016")       # => "2016-02-14 21:00:00Z"
  # ```
  #
  # Uses `Time::Format::HTTP_DATE` as parser.
  def self.parse_time(time_str : String) : Time?
    Time::Format::HTTP_DATE.parse(time_str)
  rescue Time::Format::Error
  end

  # Format a `Time` object as a `String` using the format specified as `sane-cookie-date`
  # by [RFC 6265](https://tools.ietf.org/html/rfc6265#section-4.1.1) which is
  # according to [RFC 2616](https://tools.ietf.org/html/rfc2616#section-3.3.1) a
  # [RFC 1123](https://tools.ietf.org/html/rfc1123#page-55) format with explicit
  # timezone `GMT` (interpreted as `UTC`).
  #
  # ```
  # require "http"
  #
  # HTTP.format_time(Time.utc(2016, 2, 15)) # => "Mon, 15 Feb 2016 00:00:00 GMT"
  # ```
  #
  # Uses `Time::Format::HTTP_DATE` as formatter.
  def self.format_time(time : Time) : String
    Time::Format::HTTP_DATE.format(time)
  end

  # Dequotes an [RFC 2616](https://tools.ietf.org/html/rfc2616#page-17)
  # quoted-string.
  #
  # ```
  # require "http"
  #
  # quoted = %q(\"foo\\bar\")
  # HTTP.dequote_string(quoted) # => %q("foo\bar")
  # ```
  def self.dequote_string(str : String) : String
    data = str.to_slice
    quoted_pair_index = data.index('\\'.ord)
    return str unless quoted_pair_index

    String.build do |io|
      while quoted_pair_index
        io.write(data[0, quoted_pair_index])
        io << data[quoted_pair_index + 1].unsafe_chr

        data += quoted_pair_index + 2
        quoted_pair_index = data.index('\\'.ord)
      end
      io.write(data)
    end
  end

  # Encodes a string to an [RFC 2616](https://tools.ietf.org/html/rfc2616#page-17)
  # quoted-string. Encoded string is written to *io*. May raise when *string*
  # contains an invalid character.
  #
  # ```
  # require "http"
  #
  # string = %q("foo\ bar")
  # io = IO::Memory.new
  # HTTP.quote_string(string, io)
  # io.rewind
  # io.gets_to_end # => %q(\"foo\\\ bar\")
  # ```
  def self.quote_string(string : String, io : IO) : Nil
    # Escaping rules: https://evolvis.org/pipermail/evolvis-platfrm-discuss/2014-November/000675.html

    string.each_char do |char|
      case char
      when '\t', ' ', '"', '\\'
        io << '\\'
      when '\u{00}'..'\u{1F}', '\u{7F}'
        raise ArgumentError.new("String contained invalid character #{char.inspect}")
      else
        # output byte as is
      end
      io << char
    end
  end

  # Encodes a string to an [RFC 2616](https://tools.ietf.org/html/rfc2616#page-17)
  # quoted-string. May raise when *string* contains an invalid character.
  #
  # ```
  # require "http"
  #
  # string = %q("foo\ bar")
  # HTTP.quote_string(string) # => %q(\"foo\\\ bar\")
  # ```
  def self.quote_string(string : String) : String
    String.build do |io|
      quote_string(string, io)
    end
  end

  # :nodoc:
  VALID_TOKEN_CHAR_MAP = {% if compare_versions(Crystal::VERSION, "1.11.0") >= 0 %}
    {%
      table = (0x00..0xFF).map { 0_u8 }
      table['!'.ord] = 1_u8
      table['#'.ord] = 1_u8
      table['$'.ord] = 1_u8
      table['%'.ord] = 1_u8
      table['&'.ord] = 1_u8
      table['\''.ord] = 1_u8
      table['*'.ord] = 1_u8
      table['+'.ord] = 1_u8
      table['-'.ord] = 1_u8
      table['.'.ord] = 1_u8
      table['^'.ord] = 1_u8
      table['_'.ord] = 1_u8
      table['`'.ord] = 1_u8
      table['|'.ord] = 1_u8
      table['~'.ord] = 1_u8
      ('0'.ord..'9'.ord).each do |i|
        table[i] = 1_u8
      end
      ('A'.ord..'Z'.ord).each do |i|
        table[i] = 1_u8
      end
      ('a'.ord..'z'.ord).each do |i|
        table[i] = 1_u8
      end
    %}
    {% if compare_versions(Crystal::VERSION, "1.16.0") >= 0 %}
      Slice(UInt8).literal({{ table.splat }})
    {% else %}
      Slice.new({{table}}.to_unsafe, {{table.size}})
    {% end %}
  {% else %}
                           table = Slice(UInt8).new(256)
                           table[0x21] = 1
                           table[0x23] = 1
                           table[0x24] = 1
                           table[0x25] = 1
                           table[0x26] = 1
                           table[0x27] = 1
                           table[0x2a] = 1
                           table[0x2b] = 1
                           table[0x2d] = 1
                           table[0x2e] = 1
                           table[0x5e] = 1
                           table[0x5f] = 1
                           table[0x60] = 1
                           table[0x7c] = 1
                           table[0x7e] = 1
                           (0x30..0x39).each do |i|
                             table[i] = 1
                           end
                           (0x41..0x5a).each do |i|
                             table[i] = 1
                           end
                           (0x61..0x7a).each do |i|
                             table[i] = 1
                           end
                           table
                         {% end %}

  # :nodoc:
  def self.valid_token?(string : String) : Bool
    !string.empty? && !string.to_slice.any? { |c| VALID_TOKEN_CHAR_MAP[c] == 0 }
  end

  # :nodoc:
  def self.validate_token(string : String, message = "Invalid HTTP token") : String
    unless valid_token?(string)
      raise ArgumentError.new(message)
    end

    string
  end

  # :nodoc:
  def self.validate_version(version : String) : String
    if HTTP::SUPPORTED_VERSIONS.includes?(version)
      version
    else
      raise ArgumentError.new("Unsupported HTTP version: #{version}")
    end
  end

  # :nodoc:
  #
  # Returns `true` if *string* is a valid `reason-phrase` (RFC 9112 §4, §2.2):
  # HTAB, SP, VCHAR and obs-text only.
  # Every byte from 0x80 up is obs-text, so non-ASCII characters are allowed.
  def self.valid_reason_phrase?(string : String) : Bool
    string.to_slice.none? { |byte| (byte < 0x20_u8 && byte != 0x09_u8) || byte == 0x7F_u8 }
  end

  # :nodoc:
  #
  # Raises `ArgumentError` unless *string* is a valid `reason-phrase`.
  def self.validate_reason_phrase(string : String) : String
    unless valid_reason_phrase?(string)
      raise ArgumentError.new("Invalid HTTP reason phrase: #{string.inspect}")
    end
    string
  end

  # :nodoc:
  def self.validate_resource(string : String) : String
    if string.empty? || string.to_slice.any? { |c| c < 0x21_u8 || c >= 0x7F_u8 }
      raise ArgumentError.new("Invalid HTTP resource: #{string.inspect}")
    end
    string
  end
end

require "./status"
{% unless flag?(:wasi) %}
  require "./request"
  require "./client/response"
{% end %}
require "./headers"
require "./content"
require "./cookie"
require "./cookies"
require "./formdata"
