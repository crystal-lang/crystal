require "../../spec_helper"

describe "Hierarchy-dependent inference" do
  {
    "restriction" => "extract(value)",
    "is_a?"       => "if value.is_a?(Gen); value; end",
  }.each do |operation, expression|
    it "retains an abstract generic instance restricted to its own generic class via #{operation}" do
      assert_type(<<-CRYSTAL) do
        abstract class Gen(T); end
        class Child < Gen(Int32); end

        def extract(value : Gen)
          value
        end

        def dispatch(value : Gen(Int32))
          #{expression}
        end

        dispatch(Child.new.as(Gen(Int32)))
        CRYSTAL
        instance = generic_class("Gen", int32).virtual_type
        operation == "is_a?" ? nilable(instance) : instance
      end
    end

    it "retains concrete descendants of an abstract generic subclass via #{operation}" do
      assert_type(<<-CRYSTAL) { nilable generic_class("Gen", int32).virtual_type }
        class Base; end
        abstract class Gen(T) < Base; end
        class Child < Gen(Int32); end

        def extract(value : Base); nil; end
        def extract(value : Gen); value; end

        def dispatch(value : Base)
          #{expression}
        end

        dispatch(Child.new.as(Base))
        CRYSTAL
    end

    it "updates #{operation} in a cached method when a generic subclass is first instantiated" do
      assert_type(<<-CRYSTAL) { nilable generic_class("Gen", int32) }
        class Base; end
        class Child < Base; end
        class Gen(T) < Base; end

        def extract(value : Base); nil; end
        def extract(value : Gen); value; end

        def dispatch(value : Base)
          #{expression}
        end

        dispatch(Base.new || Child.new)
        dispatch(Gen(Int32).new.as(Base))
        CRYSTAL
    end
  end

  it "ignores an uninstantiated generic subclass in overload resolution" do
    assert_type(<<-CRYSTAL) { int32 }
      class Base; end
      class Child < Base; end
      class Gen(T) < Base; end

      def extract(value : Base); 1; end
      def extract(value : Gen); 'a'; end

      extract(Base.new || Child.new)
      CRYSTAL
  end

  {"tuple" => "Tuple(Node)", "named tuple" => "NamedTuple(value: Node)"}.each do |name, member|
    {"cast" => "consume(1.as(Node))", "argument" => "value = uninitialized Node; consume(value)"}.each do |operation, expression|
      it "rejects a recursive #{name} alias used as a #{operation} without overflowing" do
        assert_error <<-CRYSTAL, "recursive struct Node detected"
          alias Node = Int32 | #{member}

          def consume(value : Node)
            1
          end

          #{expression}
          CRYSTAL
      end
    end
  end

  {
    "as"          => "value.as(Good).value",
    "as?"         => "if narrowed = value.as?(Good); narrowed.value; else; 0; end",
    "restriction" => "extract(value)",
  }.each do |operation, body|
    it "updates #{operation} in a cached method when the source hierarchy grows" do
      assert_type(<<-CRYSTAL) { union_of(int32, int64) }
        abstract class Base(T)
        end

        class Good(T, U) < Base(T)
          def value
            result = uninitialized U
            result
          end
        end

        def extract(value : Good)
          value.value
        end

        def foo(value : Base(Int32))
          #{body}
        end

        foo(Good(Int32, Int32).new.as(Base(Int32)))
        foo(Good(Int32, Int64).new.as(Base(Int32)))
        CRYSTAL
    end
  end

  it "observes every member of a union argument's hierarchies" do
    assert_type(<<-CRYSTAL) { union_of(int32, int64) }
      abstract class Base(T)
      end

      class Good(T, U) < Base(T)
        def value
          result = uninitialized U
          result
        end
      end

      def extract(value : Good)
        value.value
      end

      def foo(value : Base(Int32) | Base(Char))
        extract(value)
      end

      foo(Good(Int32, Int32).new.as(Base(Int32) | Base(Char)))
      foo(Good(Char, Int64).new.as(Base(Int32) | Base(Char)))
      CRYSTAL
  end
end
