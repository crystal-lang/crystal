require "./handler"
require "log"

class HTTP::Server::RequestProcessor
  Log = ::Log.for("http.server")

  # Maximum permitted size of the request line in an HTTP request.
  property max_request_line_size = HTTP::MAX_REQUEST_LINE_SIZE

  # Maximum permitted combined size of the headers in an HTTP request.
  property max_headers_size = HTTP::MAX_HEADERS_SIZE

  def initialize(&@handler : HTTP::Handler::HandlerProc)
    @wants_close = false
  end

  def initialize(@handler : HTTP::Handler | HTTP::Handler::HandlerProc)
    @wants_close = false
  end

  def close : Nil
    @wants_close = true
  end

  def process(input : IO, output : IO) : Nil
    process(IO::Stapled.new(input, output))
  end

  def process(io : IO) : Nil
    response = Response.new(io)

    begin
      until @wants_close
        request = HTTP::Request.from_io(
          io,
          max_request_line_size: max_request_line_size,
          max_headers_size: max_headers_size,
        )

        # EOF
        break unless request

        response.reset

        if request.is_a?(HTTP::Status)
          response.respond_with_status(request)
          return
        end

        original_body = request.body

        # RFC 9112, Section 6.1: reject & close on ambiguous body content to
        # prevent request smuggling
        if request.headers.has_key?("Content-Length") && request.headers.has_key?("Transfer-Encoding")
          response.respond_with_status(HTTP::Status::BAD_REQUEST)
          return
        end

        response.version = request.version
        response.headers["Connection"] = "keep-alive" if request.keep_alive?
        if io.responds_to?(:remote_address)
          remote_address = io.remote_address
        end

        if io.responds_to?(:local_address)
          local_address = io.local_address
        end
        context = Context.new(request, response,
          remote_address: remote_address, local_address: local_address)

        Log.with_context do
          @handler.call(context)
        rescue ex : ClientError
          Log.debug(exception: ex.cause) { ex.message }
        rescue ex
          Log.error(exception: ex) { "Unhandled exception on HTTP::Handler" }
          unless response.closed?
            if response.wrote_headers?
              # Headers are out, so the status can't change. Don't write the
              # last-chunk, so the client can detect the truncation.
              response.abort
            else
              response.respond_with_status(:internal_server_error)
            end
          end
          return
        ensure
          response.output.close
        end

        # A handler (such as `ErrorHandler`) aborted the response after an
        # error. The body is incomplete, so the connection can't be reused.
        return if response.aborted?

        io.flush

        # If there is an upgrade handler, hand over
        # the connection to it and return
        if upgrade_handler = response.upgrade_handler
          # Ensure that the original request body has been entirely consumed,
          # by skipping to the end of it.
          # Otherwise the upgraded connection would contain unconsumed parts of
          # the request body.
          case original_body
          when FixedLengthContent, ChunkedContent
            original_body.skip_to_end
          when Nil
            # No request body
          else
            # Unexpected request body type
            # At this point the request handler has already initiated the
            # connection upgrade, so we cannot respond with an 400 error here.
            # Instead we drop the connection before continuing with the upgrade.
            io.close
            return
          end

          upgrade_handler.call(io)
          return
        end

        break unless request.keep_alive?

        # Don't continue if the handler set `Connection` header to `close`
        break unless HTTP.keep_alive?(response)

        # The request body is either FixedLengthContent or ChunkedContent.
        # In case it has not entirely been consumed by the handler, the connection is
        # closed even if keep alive was requested.
        case original_body
        when FixedLengthContent
          if original_body.read_remaining > 0
            # Close the connection if there are bytes remaining
            break
          end
        when ChunkedContent
          # Close the connection if the IO has still bytes to read.
          break unless original_body.closed?
        when Nil
          # No request body
          next
        else
          # Unexpected request body type
          break
        end
      end
    rescue IO::Error
      # IO-related error, nothing to do
    end
  end
end
