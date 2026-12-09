require "spec"
require "log/spec"
require "http/server/request_processor"
require "../../../support/io"

private def requestize(string)
  string.gsub('\n', "\r\n")
end

private class IOWithAddresses < IO
  property local_address : Socket::Address?
  property remote_address : Socket::Address?

  def initialize(@io : IO)
  end

  def read(slice : Bytes) : Int32
    @io.read(slice)
  end

  def write(slice : Bytes) : Nil
    @io.write(slice)
  end

  def close : Nil
    @io.close
  end

  def closed? : Bool
    @io.closed?
  end

  def flush : Nil
    @io.flush
  end
end

describe HTTP::Server::RequestProcessor do
  it "works" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.content_type = "text/plain"
      context.response.print "Hello world"
    end

    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\n")
    output = IO::Memory.new
    processor.process(input, output)
    output.rewind
    output.gets_to_end.should eq(requestize(<<-HTTP
      HTTP/1.1 200 OK
      Connection: keep-alive
      Content-Type: text/plain
      Content-Length: 11

      Hello world
      HTTP
    ))
  end

  describe "reads consecutive requests" do
    it "when body is consumed" do
      processor = HTTP::Server::RequestProcessor.new do |context|
        context.response.content_type = "text/plain"
        context.response << context.request.body.should_not(be_nil).gets(chomp: true)
        context.response << "\r\n"
      end

      input = IO::Memory.new(requestize(<<-HTTP
        POST / HTTP/1.1
        Content-Length: 7

        hello
        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      ))
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Type: text/plain
        Content-Length: 7

        hello
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Type: text/plain
        Content-Length: 7

        hello

        HTTP
      ))
    end

    it "with empty body" do
      processor = HTTP::Server::RequestProcessor.new do |context|
        context.response.content_type = "text/plain"
        context.response.puts "Hello world\r"
      end

      input = IO::Memory.new(requestize(<<-HTTP
        POST / HTTP/1.1

        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      ))
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Type: text/plain
        Content-Length: 13

        Hello world
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Type: text/plain
        Content-Length: 13

        Hello world

        HTTP
      ))
    end

    it "fail if body is not consumed" do
      processor = HTTP::Server::RequestProcessor.new do |context|
        context.response.content_type = "text/plain"
        context.response.puts "Hello world\r"
      end

      input = IO::Memory.new(requestize(<<-HTTP
        POST / HTTP/1.1

        hello
        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      ))
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Type: text/plain
        Content-Length: 13

        Hello world
        HTTP/1.1 400 Bad Request
        Content-Type: text/plain
        Content-Length: 16

        400 Bad Request\\n
        HTTP
      ).gsub("\\n", "\n"))
    end

    it "does not process another request after a close token" do
      requests = 0
      processor = HTTP::Server::RequestProcessor.new do |context|
        requests += 1
      end
      input = IO::Memory.new("GET / HTTP/1.1\r\nConnection: close, keep-alive\r\n\r\nGET / HTTP/1.1\r\n\r\n")
      processor.process(input, IO::Memory.new)
      requests.should eq 1
    end

    it "closes connection when Connection: close" do
      processor = HTTP::Server::RequestProcessor.new do |context|
        context.response.headers["Connection"] = "close"
      end

      input = IO::Memory.new(requestize(<<-HTTP
        POST / HTTP/1.1
        Content-Length: 7

        hello
        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      ))
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: close
        Content-Length: 0


        HTTP
      ))
    end

    it "closes connection when request body is not entirely consumed" do
      processor = HTTP::Server::RequestProcessor.new do |context|
      end

      input = IO::Memory.new(requestize(<<-HTTP
        POST / HTTP/1.1
        Content-Length: 4

        1
        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      ))
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Length: 0


        HTTP
      ))
    end

    it "continues when request body is entirely consumed" do
      processor = HTTP::Server::RequestProcessor.new do |context|
        io = context.request.body.should_not(be_nil)
        io.gets_to_end
      end

      input = IO::Memory.new(requestize(<<-HTTP
        POST / HTTP/1.1
        Content-Length: 16387

        #{"0" * 16_384}1
        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      ))
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Length: 0

        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Length: 0


        HTTP
      ))
    end

    it "continues when `request.body` is replaced as long as original is consumed" do
      processor = HTTP::Server::RequestProcessor.new do |context|
        context.request.body.should_not(be_nil).gets_to_end
        context.request.body = IO::Memory.new
      end

      input = IO::Memory.new(requestize(<<-HTTP
        POST / HTTP/1.1
        Content-Length: 16387

        #{"0" * 16_384}1
        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      ))
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Length: 0

        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Length: 0


        HTTP
      ))
    end

    it "closes connection when `request.body` is replaced" do
      processor = HTTP::Server::RequestProcessor.new do |context|
        context.request.body = IO::Memory.new
      end

      input = IO::Memory.new(requestize(<<-HTTP
        POST / HTTP/1.1
        Content-Length: 16387

        #{"0" * 16_384}1
        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      ))
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Length: 0


        HTTP
      ))
    end

    it "continues when request has no body" do
      processor = HTTP::Server::RequestProcessor.new do |context|
      end

      input = IO::Memory.new(<<-HTTP
        POST / HTTP/1.1

        POST / HTTP/1.1
        Content-Length: 7

        hello
        HTTP
      )
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(requestize(<<-HTTP
        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Length: 0

        HTTP/1.1 200 OK
        Connection: keep-alive
        Content-Length: 0


        HTTP
      ))
    end

    it "errors when request unexpectedly has a body" do
      processor = HTTP::Server::RequestProcessor.new { }

      input = IO::Memory.new(<<-HTTP
        POST / HTTP/1.1

        hello
        HTTP
      )
      output = IO::Memory.new
      processor.process(input, output)
      output.rewind
      output.gets_to_end.should eq(<<-HTTP
        HTTP/1.1 200 OK\r
        Connection: keep-alive\r
        Content-Length: 0\r
        \r
        HTTP/1.1 400 Bad Request\r
        Content-Type: text/plain\r
        Content-Length: 16\r
        \r
        400 Bad Request

        HTTP
      )
    end
  end

  it "handles IO::Error while reading" do
    processor = HTTP::Server::RequestProcessor.new { }
    input = RaiseIOError.new
    output = IO::Memory.new
    processor.process(input, output)
    output.rewind.gets_to_end.should be_empty
  end

  it "handles IO::Error while writing" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.content_type = "text/plain"
      context.response.print "Hello world"
      context.response.flush
    end
    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\n")
    output = RaiseIOError.new(true)
    logs = Log.capture("http.server") do
      processor.process(input, output)
    end
    logs.check(:debug, "Error while writing data to the client")
    logs.entry.exception.should be_a(IO::Error)
  end

  it "handles IO::Error while flushing" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.flush
    end
    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\n")
    output = RaiseIOError.new(false)
    logs = Log.capture("http.server") do
      processor.process(input, output)
    end
    logs.check(:debug, "Error while flushing data to the client")
    logs.entry.exception.should be_a(IO::Error)
  end

  it "catches raised error on handler and retains context from handler" do
    exception = Exception.new "OH NO"
    processor = HTTP::Server::RequestProcessor.new { Log.context.set foo: "bar"; raise exception }
    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\n")
    output = IO::Memory.new
    logs = Log.capture("http.server") do
      processor.process(input, output)
    end

    client_response = HTTP::Client::Response.from_io(output.rewind)
    client_response.status_code.should eq(500)
    client_response.status_message.should eq("Internal Server Error")
    client_response.headers["content-type"].should eq("text/plain")
    client_response.headers.has_key?("content-length").should be_true
    client_response.body.should eq("500 Internal Server Error\n")

    logs.check(:error, "Unhandled exception on HTTP::Handler")
    logs.entry.exception.should eq(exception)
    logs.entry.context[:foo].should eq "bar"
  end

  it "doesn't respond with error and omits the last chunk when headers were already sent" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.content_type = "text/plain"
      context.response.print "Hello world"
      context.response.flush
      raise "OH NO"
    end
    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\n")
    output = IO::Memory.new
    processor.process(input, output)

    output.to_s.should eq(requestize(<<-RESPONSE))
      HTTP/1.1 200 OK
      Connection: keep-alive
      Content-Type: text/plain
      Transfer-Encoding: chunked

      b
      Hello world

      RESPONSE
    expect_raises(IO::EOFError) do
      HTTP::Client::Response.from_io(output.rewind)
    end
  end

  it "flushes output buffer when an error happens and some content was already sent" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.content_type = "text/plain"
      context.response.print "Hello "
      context.response.flush
      context.response.print "world"
      raise "OH NO"
    end
    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\n")
    output = IO::Memory.new
    processor.process(input, output)

    output.to_s.should end_with("\r\n\r\n6\r\nHello \r\n5\r\nworld\r\n")
    expect_raises(IO::EOFError) do
      HTTP::Client::Response.from_io(output.rewind)
    end
  end

  it "closes the connection when an error happens after headers were sent" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.print "Hello"
      context.response.flush
      raise "OH NO"
    end
    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\nGET / HTTP/1.1\r\n\r\n")
    output = IO::Memory.new
    processor.process(input, output)

    output.to_s.scan("HTTP/1.1 200 OK").size.should eq(1)
  end

  it "omits the last chunk and closes the connection when ErrorHandler rescues an error after headers were sent" do
    handler = HTTP::ErrorHandler.new
    handler.next = ->(context : HTTP::Server::Context) do
      context.response.print "Hello"
      context.response.flush
      raise "OH NO"
    end
    processor = HTTP::Server::RequestProcessor.new(handler)
    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\nGET / HTTP/1.1\r\n\r\n")
    output = IO::Memory.new
    Log.capture("http.server") do
      processor.process(input, output)
    end

    output.to_s.should eq(requestize(<<-RESPONSE))
      HTTP/1.1 200 OK
      Connection: keep-alive
      Transfer-Encoding: chunked

      5
      Hello

      RESPONSE
  end

  it "omits the last chunk of a compressed response when an error happens after headers were sent" do
    handler = HTTP::CompressHandler.new
    handler.next = ->(context : HTTP::Server::Context) do
      context.response.print "Hello"
      context.response.flush
      raise "OH NO"
    end
    processor = HTTP::Server::RequestProcessor.new(handler)
    input = IO::Memory.new("GET / HTTP/1.1\r\nAccept-Encoding: gzip\r\n\r\n")
    output = IO::Memory.new
    processor.process(input, output)

    output.to_s.should contain("Content-Encoding: gzip")
    output.to_s.should_not end_with("0\r\n\r\n")
    expect_raises(IO::EOFError) do
      HTTP::Client::Response.from_io(output.rewind).body
    end
  end

  it "closes the connection with an incomplete Content-Length body when an error happens after headers were sent" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.content_length = 11
      context.response.print "Hello"
      context.response.flush
      raise "OH NO"
    end
    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\nGET / HTTP/1.1\r\n\r\n")
    output = IO::Memory.new
    processor.process(input, output)

    output.to_s.should eq(requestize(<<-RESPONSE))
      HTTP/1.1 200 OK
      Connection: keep-alive
      Content-Length: 11

      Hello
      RESPONSE
  end

  it "does not bleed Log::Context between requests" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      Log.info { "before" }
      Log.context.set foo: "bar"
      Log.info { "after" }

      context.response.content_type = "text/plain"
      context.response.print "Hello world"
    end

    logs = Log.capture do
      processor.process(
        IO::Memory.new("GET / HTTP/1.1\r\n\r\nGET / HTTP/1.1\r\n\r\n"),
        IO::Memory.new,
      )
    end

    logs.check :info, "before"
    logs.entry.context.should be_empty
    logs.check :info, "after"
    logs.entry.context[:foo].should eq "bar"

    logs.check :info, "before"
    logs.entry.context.should be_empty
    logs.check :info, "after"
    logs.entry.context[:foo].should eq "bar"
  end

  it "sets local_address and remote_address" do
    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.print context.local_address
      context.response.print "\r\n"
      context.response.print context.remote_address
    end

    output = IO::Memory.new
    io = IOWithAddresses.new(
      IO::Stapled.new(
        IO::Memory.new("GET / HTTP/1.1\r\n\r\n"),
        output,
      )
    )
    io.local_address = Socket::IPAddress.new("0.0.0.0", 12345)
    io.remote_address = Socket::IPAddress.new("1.2.3.4", 5678)
    processor.process(io)
    output.rewind
    output.gets_to_end.should eq(requestize(<<-HTTP
      HTTP/1.1 200 OK
      Connection: keep-alive
      Content-Length: 27

      0.0.0.0:12345
      1.2.3.4:5678
      HTTP
    ))
  end

  it "uses upgrade handler" do
    upgrade_handler = Proc(IO, Nil).new do |io|
      message = io.gets.try(&.upcase) || "(nil)"
      io.puts message
    end

    processor = HTTP::Server::RequestProcessor.new do |context|
      context.response.upgrade_handler = upgrade_handler
    end

    input = IO::Memory.new("GET / HTTP/1.1\r\n\r\nfoobar")
    output = IO::Memory.new
    processor.process(input, output)
    output.to_s.should eq <<-HTTP
      HTTP/1.1 200 OK\r
      Connection: keep-alive\r
      Content-Length: 0\r
      \r
      FOOBAR

      HTTP
  end

  describe "upgrade" do
    it "consumes request body before upgrade" do
      upgrade_handler = Proc(IO, Nil).new do |io|
        message = io.gets.try(&.upcase) || "(nil)"
        io << message
      end

      processor = HTTP::Server::RequestProcessor.new do |context|
        context.response.upgrade_handler = upgrade_handler
      end

      String.build do |io|
        stapled = IO::Stapled.new(IO::Memory.new(<<-HTTP), io)
          GET / HTTP/1.1\r
          Content-Length: 13\r
          \r
          message body
          upgraded content
          HTTP
        processor.process(stapled, stapled)
      end.should eq <<-HTTP
        HTTP/1.1 200 OK\r
        Connection: keep-alive\r
        Content-Length: 0\r
        \r
        UPGRADED CONTENT
        HTTP
    end

    it "consumes chunked request body before upgrade" do
      upgrade_handler = Proc(IO, Nil).new do |io|
        message = io.gets.try(&.upcase) || "(nil)"
        io << message
      end

      processor = HTTP::Server::RequestProcessor.new do |context|
        context.response.upgrade_handler = upgrade_handler
      end
      String.build do |io|
        stapled = IO::Stapled.new(IO::Memory.new(<<-HTTP), io)
          GET / HTTP/1.1\r
          Transfer-Encoding: chunked\r
          \r
          c\r\nmessage body\r
          0\r\n\r
          upgraded content
          HTTP
        processor.process(stapled, stapled)
      end.should eq <<-HTTP
        HTTP/1.1 200 OK\r
        Connection: keep-alive\r
        Content-Length: 0\r
        \r
        UPGRADED CONTENT
        HTTP
    end
  end
end
