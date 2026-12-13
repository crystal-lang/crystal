require "../../spec_helper"

# Reference model for copy and mutation semantics: the first two slots
# are independent in each copy, but an existing overflow array is shared.
private struct ReferenceSmallNodeList
  include Enumerable(Crystal::ASTNode)

  @first : Crystal::ASTNode?
  @second : Crystal::ASTNode?
  @tail : Array(Crystal::ASTNode)?

  def each(& : Crystal::ASTNode ->)
    yield @first || return
    yield @second || return
    @tail.try(&.each { |node| yield node })
  end

  def push(node : Crystal::ASTNode) : self
    if @first.nil?
      @first = node
    elsif @second.nil?
      @second = node
    elsif (tail = @tail).nil?
      @tail = [node] of Crystal::ASTNode
    else
      tail.push(node)
    end
    self
  end

  def reject!(& : Crystal::ASTNode ->) : self
    if first = @first
      if second = @second
        if tail = @tail
          tail.reject! { |node| yield node }
        end
        if yield second
          @second = tail.try &.shift?
        end
      end
      if yield first
        @first = @second
        @second = tail.try &.shift?
      end
    end
    self
  end
end

describe Crystal::SmallNodeList do
  it "occupies two pointer-sized slots" do
    sizeof(Crystal::SmallNodeList).should eq(2 * sizeof(Pointer(Void)))
  end

  it "keeps the inline slots independent but shares an existing tail" do
    nodes = Array(Crystal::ASTNode).new(5) { |i| Crystal::Var.new(i.to_s) }
    list = Crystal::SmallNodeList.new
    list.push(nodes[0])
    list.push(nodes[1])
    pair = list
    list.push(nodes[2])
    pair.to_a.should eq(nodes[0, 2])
    copy = list
    list.push(nodes[3])
    copy.to_a.should eq(nodes[0, 4])
    list.reject! &.same?(nodes[1])
    list.to_a.should eq([nodes[0], nodes[2], nodes[3]])
    copy.to_a.should eq([nodes[0], nodes[1], nodes[3]])
    pair.to_a.should eq(nodes[0, 2])
  end

  it "preserves copy semantics across random mutations" do
    nodes = Array(Crystal::ASTNode).new(8) { |i| Crystal::Var.new(i.to_s) }
    random = Random.new(20260922_u64)
    lists = [Crystal::SmallNodeList.new]
    references = [ReferenceSmallNodeList.new]
    5000.times do
      index = random.rand(lists.size)
      list = lists[index]
      reference = references[index]
      case random.rand(4)
      when 0, 1
        node = nodes.sample(random)
        list.push(node)
        reference.push(node)
      when 2
        mask = random.rand(256)
        visits = [] of Crystal::ASTNode
        reference_visits = [] of Crystal::ASTNode
        list.reject! do |node|
          visits << node
          mask.bit(nodes.index(node).not_nil!) == 1
        end
        reference.reject! do |node|
          reference_visits << node
          mask.bit(nodes.index(node).not_nil!) == 1
        end
        visits.should eq(reference_visits)
      when 3
        if lists.size < 32
          lists << list
          references << reference
        end
      end
      lists[index] = list
      references[index] = reference
      lists.zip(references) do |actual, expected|
        expected_nodes = expected.to_a
        actual.to_a.should eq(expected_nodes)
        actual.size.should eq(expected_nodes.size)
      end
    end
  end

  it "preserves shared empty tails after removing all nodes" do
    nodes = Array(Crystal::ASTNode).new(5) { |i| Crystal::Var.new(i.to_s) }
    list = Crystal::SmallNodeList.new.concat(nodes.first(3))
    copy = list
    list.reject! { true }
    list.push(nodes[3])
    list.push(nodes[4])
    # Refilling the inline slots must not detach the shared tail.
    list.push(nodes[2])
    copy.to_a.should eq([nodes[0], nodes[1], nodes[2]])
    list.to_a.should eq([nodes[3], nodes[4], nodes[2]])
  end

  it "matches rejection with nested callbacks mutating a struct copy" do
    check_reentrant_lists do |list, operation, nodes|
      visits = [] of Crystal::ASTNode
      iterator = list
      iterator.reject! do |node|
        visits << node
        list = mutate_list(list, operation, nodes) if visits.size == 1
        node.same?(nodes[1])
      end
      {visits, list.to_a, iterator.to_a}
    end
  end

  it "matches reentrant iteration when the owner list changes during a callback" do
    check_reentrant_lists do |list, operation, nodes|
      visits = [] of Crystal::ASTNode
      iterator = list
      iterator.each do |node|
        visits << node
        list = mutate_list(list, operation, nodes) if visits.size == 1
      end
      {visits, list.to_a, iterator.to_a}
    end
  end
end

# As in notify_observers, callbacks mutate the owner while a copy is iterating.
private def check_reentrant_lists(&)
  nodes = Array(Crystal::ASTNode).new(6) { |i| Crystal::Var.new(i.to_s) }
  (1..5).each do |count|
    [:push, :remove_first, :remove_second, :remove_tail].each do |operation|
      list = Crystal::SmallNodeList.new.concat(nodes.first(count))
      reference = ReferenceSmallNodeList.new
      nodes.first(count).each { |node| reference.push(node) }
      actual = yield list, operation, nodes
      expected = yield reference, operation, nodes
      actual.should eq(expected)
    end
  end
end

private def mutate_list(list, operation, nodes)
  case operation
  when :push          then list.push(nodes[5])
  when :remove_first  then list.reject! &.same?(nodes[0])
  when :remove_second then list.reject! &.same?(nodes[1])
  when :remove_tail   then list.reject! { |node| nodes[2, 3].includes?(node) }
  end
  list
end
