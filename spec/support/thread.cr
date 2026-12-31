{% begin %}
  def new_thread(name = nil, &block)
    {% if Fiber.has_constant?(:ExecutionContext) %}
      Fiber::ExecutionContext::Isolated.new(name: name || "SPEC") { block.call }
    {% else %}
      Crystal::System::Thread.new(name) { block.call }
    {% end %}
  end
{% end %}
