require "../../spec_helper"

describe "Code gen: virtual type" do
  it "call base method" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def coco
          1
        end
      end

      class Bar < Foo
      end

      a = Foo.new
      a = Bar.new
      a.coco
      CRYSTAL
  end

  it "call overwritten method" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def coco
          1
        end
      end

      class Bar < Foo
        def coco
          2
        end
      end

      a = Foo.new
      a = Bar.new
      a.coco
      CRYSTAL
  end

  it "call base overwritten method" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def coco
          1
        end
      end

      class Bar < Foo
        def coco
          2
        end
      end

      a = Bar.new
      a = Foo.new
      a.coco
      CRYSTAL
  end

  it "dispatch call with virtual type argument" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
      end

      class Bar < Foo
      end

      def coco(x : Bar)
        1
      end

      def coco(x)
        2
      end

      a = Bar.new
      a = Foo.new
      coco(a)
      CRYSTAL
  end

  it "can belong to union" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def foo; 1; end
      end
      class Bar < Foo; end
      class Baz
        def foo; 2; end
      end

      x = Foo.new
      x = Bar.new
      x = Baz.new
      x.foo
      CRYSTAL
  end

  it "lookup instance variables in parent types" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def initialize
          @x = 1
        end
        def foo
          @x
        end
      end

      class Bar < Foo
        def foo
          @x &+ 1
        end
      end

      a = Bar.new || Foo.new
      a.foo
      CRYSTAL
  end

  it "assign instance variable in virtual type" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo
          @x = 1
        end
      end

      class Bar < Foo
      end

      f = Foo.new || Bar.new
      f.foo
      CRYSTAL
  end

  it "codegens non-virtual call that calls virtual call to another virtual call" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo
          foo2
        end

        def foo2
          1
        end
      end

      class Bar < Foo
        def bar
          foo
        end
      end

      bar = Bar.new
      bar.bar
      CRYSTAL
  end

  it "casts virtual type to base virtual type" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Object
        def bar
          1
        end
      end

      class Foo
        def foo
          bar
        end
      end

      class Bar < Foo
      end

      f = Foo.new || Bar.new
      f.foo
      CRYSTAL
  end

  it "codegens call to Object#to_s from virtual type" do
    run(<<-CRYSTAL)
      require "prelude"

      class Foo
      end

      class Bar < Foo
      end

      a = Foo.new || Bar.new
      a.to_s
      CRYSTAL
  end

  it "codegens call to Object#to_s from nilable type" do
    run(<<-CRYSTAL)
      require "prelude"

      class Foo
      end

      a = nil || Foo.new
      a.to_s
      CRYSTAL
  end

  it "codegens virtual call with explicit self" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo
          self.bar
        end

        def bar
          1
        end
      end

      class Bar < Foo
      end

      f = Foo.new || Bar.new
      f.foo
      CRYSTAL
  end

  it "codegens virtual call with explicit self and nilable type" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo
          self.bar
        end

        def bar
          1
        end
      end

      class Bar < Foo
      end

      struct Nil
        def foo
          2
        end
      end

      f = Bar.new || nil
      f.foo.to_i!
      CRYSTAL
  end

  it "initializes ivars to nil even if object never instantiated" do
    run(<<-CRYSTAL)
      require "prelude"

      class Ref
      end

      class Foo
        def foo
          bar self
        end
      end

      class Bar < Foo
      end

      class Baz < Foo
        def initialize
          @x = Ref.new
        end

        def x
          @x
        end
      end

      def bar(x)
      end

      def bar(x : Baz)
        x.x.to_s
      end

      f = Foo.new || Bar.new
      f.foo
      CRYSTAL
  end

  it "doesn't lookup in Value+ when virtual type is Object+" do
    run(<<-CRYSTAL).to_b.should be_true
      class Object
        def foo
          !nil?
        end
      end

      class Foo
      end

      a = Foo.new
      a.foo
      CRYSTAL
  end

  it "correctly dispatch call with block when the obj is a virtual type" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def each
          yield self
        end

        def foo
          1
        end
      end

      class Bar < Foo
        def foo
          2
        end
      end

      a = Foo.new
      a = Bar.new

      y = 0
      a.each {|x| y = x.foo}
      y
      CRYSTAL
  end

  it "dispatch call with nilable virtual arg" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
      end

      class Bar < Foo
      end

      def foo(x)
        1
      end

      def foo(x : Bar)
        2
      end

      def lala
        1 == 2 ? nil : Foo.new || Bar.new
      end

      x = lala
      foo(x)
      CRYSTAL
  end

  it "calls class method 1" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def self.foo
          1
        end
      end

      class Bar < Foo
        def self.foo
          2
        end
      end

      (Foo.new || Bar.new).class.foo
      CRYSTAL
  end

  it "calls class method 2" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def self.foo
          1
        end
      end

      class Bar < Foo
        def self.foo
          2
        end
      end

      (Bar.new || Foo.new).class.foo
      CRYSTAL
  end

  it "calls class method 3" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Base
        def self.foo
          1
        end
      end

      class Foo < Base
      end

      class Bar < Foo
        def self.foo
          2
        end
      end

      (Foo.new || Base.new).class.foo
      CRYSTAL
  end

  it "dispatches on virtual metaclass (1)" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def self.coco
          1
        end
      end

      class Bar < Foo
        def self.coco
          2
        end
      end

      some_long_var = Foo || Bar
      some_long_var.coco
      CRYSTAL
  end

  it "dispatches on virtual metaclass (2)" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def self.coco
          1
        end
      end

      class Bar < Foo
        def self.coco
          2
        end
      end

      some_long_var = Bar || Foo
      some_long_var.coco
      CRYSTAL
  end

  it "dispatches on virtual metaclass (3)" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def self.coco
          1
        end
      end

      class Bar < Foo
        def self.coco
          2
        end
      end

      class Baz < Bar
      end

      some_long_var = Baz || Foo
      some_long_var.coco
      CRYSTAL
  end

  it "codegens new for simple type, then for virtual" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def initialize(@x : Int32)
        end

        def x
          @x
        end
      end

      class Bar < Foo
      end

      x = Foo.new(1)
      y = (Foo || Bar).new(1)
      y.x
      CRYSTAL
  end

  it "codegens new twice for virtual" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def initialize(@x : Int32)
        end

        def x
          @x
        end
      end

      class Bar < Foo
      end

      y = (Foo || Bar).new(1)
      y = (Foo || Bar).new(1)
      y.x
      CRYSTAL
  end

  it "codegens allocate for virtual type with custom new" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def self.new
          allocate
        end

        def foo
          1
        end
      end

      class Bar < Foo
        def foo
          2
        end
      end

      foo = (Bar || Foo).new
      foo.foo
      CRYSTAL
  end

  it "returns type with virtual type def type" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo
          1
        end
      end

      class Bar < Foo
        def foo
          2
        end
      end

      def foo
        return Foo.new if 1 == 1
        Bar.new
      end

      foo.foo
      CRYSTAL
  end

  it "casts virtual type to union" do
    run(<<-CRYSTAL).to_i.should eq(3)
      class Foo
      end

      class Bar < Foo
        def foo
          2
        end
      end

      class Baz < Foo
        def foo
          3
        end
      end

      def x(f : Bar | Baz)
        f.foo
      end

      def x(f)
        0
      end

      f = Baz.new || Bar.new
      x(f)
      CRYSTAL
  end

  it "casts union to virtual" do
    run(<<-CRYSTAL).to_b.should be_true
      module Moo
      end

      abstract class Foo
      end

      class Bar < Foo
        include Moo
      end

      class Baz < Foo
        include Moo
      end

      def foo(x : Moo)
        p = Pointer(Foo).malloc(1_u64)
        p.value = x
        p.value.object_id
      end

      def foo(x)
        0_u64
      end

      reference = Bar.new || Baz.new
      reference.object_id == foo(reference)
      CRYSTAL
  end

  it "codegens virtual method of abstract metaclass" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def self.foo
          1
        end
      end

      abstract class Bar < Foo
        def self.foo
          2
        end
      end

      class Baz < Foo
        def self.foo
          3
        end
      end

      (Bar || Foo || Baz).foo
      CRYSTAL
  end

  it "codegens new for virtual class with one type" do
    run(<<-CRYSTAL).to_i.should eq(123)
      require "prelude"

      abstract class Foo
      end

      class Bar < Foo
        def foo
          123
        end
      end

      p = Pointer(Foo.class).malloc(1_u64)
      p.value = Bar
      p.value.new.foo
      CRYSTAL
  end

  it "codegens new for virtual class with two types" do
    run(<<-CRYSTAL).to_i.should eq(456)
      require "prelude"

      abstract class Foo
      end

      class Bar < Foo
        def foo
          123
        end
      end

      class Baz < Foo
        def foo
          456
        end
      end

      p = Pointer(Foo.class).malloc(1_u64)
      p.value = Bar
      p.value = Baz
      p.value.new.foo
      CRYSTAL
  end

  it "codegens new for new on virtual abstract class (#3835)" do
    run(<<-CRYSTAL).to_string.should eq("Can't instantiate abstract class Foo")
      require "prelude"

      abstract class Foo
      end

      class Bar < Foo
        def foo
          123
        end
      end

      begin
        (Foo || Bar).new
        ""
      rescue ex
        ex.message.not_nil!
      end
      CRYSTAL
  end

  it "casts metaclass union type to virtual metaclass type (#6298)" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def self.x
          1
        end
      end

      class Bar < Foo
        def self.x
          2
        end
      end

      class Baz < Foo
        def self.x
          3
        end
      end

      class Moo
        def initialize(@foo : Foo.class)
        end

        def foo
          @foo
        end
      end

      klass = Bar || Baz
      Moo.new(klass).foo.x
      CRYSTAL
  end

  describe "override that doesn't return what the overridden method declares" do
    it "raises if the value isn't of the declared type" do
      run(<<-CRYSTAL).to_i.should eq(203)
        require "prelude"

        class Foo
          def foo(x) : Int32
            x
          end
        end

        class Bar < Foo
          def foo(x)
            x > 0 ? x + 1 : nil
          end
        end

        class Baz < Foo
          def foo(x)
            "a"
          end
        end

        def call(foo : Foo, x)
          foo.foo(x)
        rescue TypeCastError
          100
        end

        call(Foo.new.as(Foo), 1) + call(Bar.new.as(Foo), 1) + call(Bar.new.as(Foo), 0) + call(Baz.new.as(Foo), 1)
        CRYSTAL
    end

    it "discards the value if the declared type is Nil" do
      run(<<-CRYSTAL).to_i.should eq(1)
        require "prelude"

        class Foo
          def foo : Nil
          end
        end

        class Bar < Foo
          def foo
            1
          end
        end

        Bar.new.as(Foo).foo.nil? ? 1 : 2
        CRYSTAL
    end

    it "can break from the block" do
      run(<<-CRYSTAL).to_i.should eq(6)
        require "prelude"

        class Foo
          def foo(&) : Int32
            yield
          end
        end

        class Bar < Foo
          def foo(&)
            yield
            "a"
          end
        end

        x = Bar.new.as(Foo).foo { break "broken" }
        x.is_a?(String) ? x.bytesize : 0
        CRYSTAL
    end
  end
end
