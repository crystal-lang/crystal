require "../../spec_helper"

describe "Code gen: macro" do
  it "expands inline macro" do
    run(<<-CRYSTAL).to_i.should eq(1)
      a = {{ 1 }}
      a
      CRYSTAL
  end

  it "expands inline macro for" do
    run(<<-CRYSTAL).to_i.should eq(6)
      a = 0
      {% for i in [1, 2, 3] %}
        a &+= {{i}}
      {% end %}
      a
      CRYSTAL
  end

  it "expands inline macro if (true)" do
    run(<<-CRYSTAL).to_i.should eq(1)
      a = 0
      {% if 1 == 1 %}
        a &+= 1
      {% end %}
      a
      CRYSTAL
  end

  it "expands inline macro if (false)" do
    run(<<-CRYSTAL).to_i.should eq(0)
      a = 0
      {% if 1 == 2 %}
        a &+= 1
      {% end %}
      a
      CRYSTAL
  end

  it "expands def macro with var" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo : Int32
          {{ @type }}
          a = {{ 1 }}
        end
      end

      Foo.new.foo
      CRYSTAL
  end

  it "expands def macro with @type.instance_vars with virtual" do
    run(<<-CRYSTAL).to_string.should eq("y")
      class Reference
        def to_s : String
          {{ @type.instance_vars.last.stringify }}
        end
      end

      class Foo
        def initialize(@x : Int32)
        end
      end

      class Bar < Foo
        def initialize(@x : Int32, @y : Int32)
        end
      end

      (Bar.new(1, 2) || Foo.new(1)).to_s
      CRYSTAL
  end

  it "expands macro and resolves type correctly" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo : Int32
          {{ @type }}
          1
        end
      end

      class Bar < Foo
        Int32 = 2
      end

      Bar.new.foo
      CRYSTAL
  end

  it "expands def macro with @type.name with virtual" do
    run(<<-CRYSTAL).to_string.should eq("Bar")
      class Reference
        def to_s : String
          {{ @type.name.stringify }}
        end
      end

      class Foo
      end

      class Bar < Foo
      end

      (Bar.new || Foo.new).to_s
      CRYSTAL
  end

  it "expands def macro with @type.name with virtual (2)" do
    run(<<-CRYSTAL).to_string.should eq("Foo")
      class Reference
        def to_s : String
          {{ @type.name.stringify }}
        end
      end

      class Foo
      end

      class Bar < Foo
      end

      (Foo.new || Bar.new).to_s
      CRYSTAL
  end

  it "expands def macro with instance var and method call (bug)" do
    run(<<-CRYSTAL).to_i.should eq(1)
      struct Nil
        def to_i!
          0
        end
      end

      class Foo
        @name : Int32?

        def foo : Int32
          {{ @type }}
          name = 1
          @name = name
        end
      end

      Foo.new.foo.to_i!
      CRYSTAL
  end

  it "expands @type.name in virtual metaclass (1)" do
    run(<<-CRYSTAL).to_string.should eq("Foo")
      class Class
        def to_s : String
          {{ @type.name.stringify }}
        end
      end

      class Foo
      end

      class Bar < Foo
      end

      p = Pointer(Foo.class).malloc(1_u64)
      p.value = Bar
      p.value = Foo
      p.value.to_s
      CRYSTAL
  end

  it "expands @type.name in virtual metaclass (2)" do
    run(<<-CRYSTAL).to_string.should eq("Bar")
      class Class
        def to_s : String
          {{ @type.name.stringify }}
        end
      end

      class Foo
      end

      class Bar < Foo
      end

      p = Pointer(Foo.class).malloc(1_u64)
      p.value = Foo
      p.value = Bar
      p.value.to_s
      CRYSTAL
  end

  it "expands @type.name in virtual metaclass with generic subclasses (1)" do
    run(<<-CRYSTAL).to_string.should eq("Bar(Int32)")
      class Class
        def to_s : String
          {{ @type.name.stringify }}
        end
      end

      class Foo
      end

      class Bar(T) < Foo
      end

      def name_of(klass : Foo.class)
        klass.to_s
      end

      p = Pointer(Foo.class).malloc(1_u64)
      p.value = Bar(Int32)
      name_of(p.value)
      p.value = Bar(Char)
      p.value = Bar(Int32)
      name_of(p.value)
      CRYSTAL
  end

  it "expands @type.name in virtual metaclass with generic subclasses (2)" do
    run(<<-CRYSTAL).to_string.should eq("Bar(Char)")
      class Class
        def to_s : String
          {{ @type.name.stringify }}
        end
      end

      class Foo
      end

      class Bar(T) < Foo
      end

      def name_of(klass : Foo.class)
        klass.to_s
      end

      p = Pointer(Foo.class).malloc(1_u64)
      p.value = Bar(Int32)
      name_of(p.value)
      p.value = Bar(Char)
      name_of(p.value)
      CRYSTAL
  end

  it "doesn't skip abstract classes when defining macro methods" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Object
        def foo : Int32
          {{ @type }}
          1
        end
      end

      class Type
      end

      class ModuleType < Type
        def foo
          2
        end
      end

      class Type1 < ModuleType
      end

      class Type2 < Type
      end

      t = Type1.new || Type2.new
      t.foo
      CRYSTAL
  end

  it "doesn't reuse macro nodes (bug)" do
    run(<<-CRYSTAL).to_i.should eq(2)
      struct Float
        def &+(other)
          self + other
        end
      end

      def foo(x)
        {% for y in [1, 2] %}
          x &+ 1
        {% end %}
      end

      foo 1
      foo(1.5).to_i!
      CRYSTAL
  end

  it "expands macro that yields" do
    run(<<-CRYSTAL).to_i.should eq(3)
      def foo
        {% for i in 0 .. 2 %}
          yield {{i}}
        {% end %}
      end

      a = 0
      foo do |x|
        a &+= x
      end
      a
      CRYSTAL
  end

  it "gets correct class name when there are classes in the middle" do
    run(<<-CRYSTAL).to_string.should eq("Qux")
      class Foo
        def class_desc : String
          {{@type.name.stringify}}
        end
      end

      class Bar < Foo
      end

      class Baz < Bar
      end

      class Qux < Bar
      end

      a = Pointer(Foo).malloc(1_u64)
      a.value = Qux.new
      a.value.class_desc
      CRYSTAL
  end

  it "transforms hooks (bug)" do
    codegen(<<-CRYSTAL)
      module GC
        def self.add_finalizer(object : T)
          object.responds_to?(:finalize)
        end
      end

      abstract class Foo
        ALL = Pointer(Foo).malloc(1_u64)

        macro inherited
          ALL.value = new
        end
      end

      class Bar < Foo
      end
      CRYSTAL
  end

  it "gets enum members with @type.constants" do
    run(<<-CRYSTAL).to_i.should eq(0 + 1 + 2)
      enum Color
        Red
        Green
        Blue

        def self.red
          {{@type.constants[0]}}
        end

        def self.green
          {{@type.constants[1]}}
        end

        def self.blue
          {{@type.constants[2]}}
        end
      end

      Color.red.value &+ Color.green.value &+ Color.blue.value
      CRYSTAL
  end

  it "copies base macro def to sub-subtype even after it was copied to a subtype (#448)" do
    run(<<-CRYSTAL).to_string.should eq("Baz")
      class Object
        def class_name : String
          {{@type.name.stringify}}
        end
      end

      class Foo
        @@children : Pointer(Foo)
        @@children = Pointer(Foo).malloc(1_u64)

        def self.children
          @@children
        end
      end

      Foo.children.value = Foo.new
      Foo.children.value.class_name

      class Bar < Foo; end

      Foo.children.value = Bar.new
      Foo.children.value.class_name

      class Baz < Bar; end
      Foo.children.value = Baz.new
      Foo.children.value.class_name
      CRYSTAL
  end

  it "recalculates method when virtual metaclass type is added" do
    run(<<-CRYSTAL).to_string.should eq("Test, RunnableTest")
      require "prelude"

      class Global
        @@x = [] of String
        @@runnables = [] of Runnable.class

        def self.x=(@@x)
        end

        def self.x
          @@x
        end

        def self.runnables
          @@runnables
        end
      end

      def run
        Global.runnables.each &.run
      end

      class Runnable
      end

      class Runnable
        macro inherited
          Global.runnables << self
        end

        def self.run : Nil
          Global.x << {{@type.name.stringify}}
          nil
        end
      end

      class Test < Runnable
      end

      run
      Global.x.clear

      class RunnableTest < Test
      end

      run
      Global.x.join(", ")
      CRYSTAL
  end

  it "correctly recomputes call (bug)" do
    run(<<-CRYSTAL).to_string.should eq("Baz")
      class Object
        def in_object
          in_class(1)
        end
      end

      class Class
        def in_class(x)
          bar
        end

        def bar : String
          {{@type.name.stringify}}
        end
      end

      class Foo
      end

      class Bar < Foo
      end

      f = Bar.new || Foo.new
      f.class.in_object

      class Baz < Foo
      end

      f2 = Baz.new || Foo.new
      f2.class.in_object
      CRYSTAL
  end

  it "doesn't override local variable when using macro variable" do
    run(<<-CRYSTAL).to_i.should eq(1)
      macro foo(x)
        %a = {{x}}
        %a
      end

      a = 1
      foo(2)
      foo(3)
      a
      CRYSTAL
  end

  it "doesn't override local variable when using macro variable (2)" do
    run(<<-CRYSTAL).to_i.should eq(26)
      macro foo(x)
        %a = {{x}} &+ 10
        %a
      end

      a = 1
      z = foo(2)
      w = foo(3)
      a &+ z &+ w
      CRYSTAL
  end

  it "uses indexed macro variable" do
    run(<<-CRYSTAL).to_i.should eq(4 + 5 + 6 + 40 + 50 + 60)
      macro foo(*elems)
        {% for elem, i in elems %}
          %var{i} = {{elem}}
        {% end %}

        %total = 0
        {% for elem, i in elems %}
          %total &+= %var{i}
        {% end %}
        %total
      end

      z = 0
      z &+= foo 4, 5, 6
      z &+= foo 40, 50, 60
      z
      CRYSTAL
  end

  it "uses indexed macro variable with many keys" do
    run(<<-CRYSTAL).to_i.should eq(4 + 5 + 6)
      macro foo(*elems)
        {% for elem, i in elems %}
          %var{elem, i} = {{elem}}
        {% end %}

        %total = 0
        {% for elem, i in elems %}
          %total &+= %var{elem, i}
        {% end %}
        %total
      end

      z = foo 4, 5, 6
      z
      CRYSTAL
  end

  it "codegens macro def with splat (#496)" do
    run(<<-CRYSTAL).to_i.should eq(6)
      class Foo
        def bar(*args) : Int32
          {{ @type }}
          args[0] &+ args[1] &+ args[2]
        end
      end

      Foo.new.bar(1, 2, 3)
      CRYSTAL
  end

  it "codegens macro def with default arg (similar to #496)" do
    run(<<-CRYSTAL).to_i.should eq(3)
      class Foo
        def bar(foo = 1) : Int32
          {{ @type }}
          foo &+ 2
        end
      end

      Foo.new.bar
      CRYSTAL
  end

  it "checks if macro expansion returns (#821)" do
    run(<<-CRYSTAL, inject_primitives: false).to_i.should eq(123)
      macro pass
        return 123
      end

      def me
        pass
        nil
      end

      me || 0
      CRYSTAL
  end

  it "declares constant in macro (#838)" do
    run(<<-CRYSTAL).to_i.should eq(123)
      macro foo
        {{yield}}
      end

      foo do
        CONST = 123
      end

      CONST
      CRYSTAL
  end

  it "expands macro with identifiers starting with en (#17926)" do
    run(<<-'CRYSTAL').to_i.should eq(6)
      macro foo
        endo = 1
        encase = 2
        enend = 3
        endo &+ encase &+ enend
      end

      foo
      CRYSTAL
  end

  it "expands macro def with return (#1040)" do
    run(<<-CRYSTAL).to_i.should eq(123)
      class Foo
        def a : Int32
          {{ @type }}
          return 123
        end
      end

      Foo.new.a
      CRYSTAL
  end

  it "fixes empty types of macro expansions (#1379)" do
    run(<<-CRYSTAL).to_i.should eq(123)
      macro lala(exp)
        {{exp}}
      end

      def foo
        bar do
          return 123
        end
      end

      def bar
        return yield
      end

      lala foo
      CRYSTAL
  end

  it "correctly resolves constant inside block in macro def" do
    run(<<-CRYSTAL).to_i.should eq(123)
      def foo
        yield
      end

      class Foo
        Const = 123

        def self.bar : Int32
          {{ @type }}
          foo { Const }
        end
      end

      Foo.bar
      CRYSTAL
  end

  it "types macro expansion bug (#1734)" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo : Int32
          {{ @type }}
          1 || 2
        end
      end

      class Bar < Foo
      end

      x = true ? Foo.new : Bar.new
      x.foo
      CRYSTAL
  end

  it "can use macro inside array literal" do
    run(<<-CRYSTAL).to_i.should eq(42)
      require "prelude"

      macro foo
        42
      end

      ary = [foo]
      ary[0]
      CRYSTAL
  end

  it "can use macro inside hash literal" do
    run(<<-CRYSTAL).to_i.should eq(42)
      require "prelude"

      macro foo
        42
      end

      hash = {foo => foo}
      hash[foo]
      CRYSTAL
  end

  it "stringifies type without virtual marker" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def foo_m : Int32
          {{ @type }}.foo
        end

        def self.foo
          1
        end
      end

      class Bar < Foo
        def self.foo
          2
        end
      end

      (Bar.new || Foo.new).foo_m
      CRYSTAL
  end

  it "implicitly marks method as macro def when using @type" do
    run(<<-CRYSTAL).to_string.should eq("Bar")
      class Foo
        def method
          {{@type.stringify}}
        end
      end

      class Bar < Foo
      end

      Bar.new.as(Foo).method
      CRYSTAL
  end

  it "replaces %s inside string inside interpolation (#2178)" do
    run(<<-CRYSTAL).to_string.should eq("hello world")
      require "prelude"

      {% begin %}
        %a = "world"
        "hello \#{ %a }"
      {% end %}
      CRYSTAL
  end

  it "replaces %s inside string inside interpolation, with braces (#2178)" do
    run(<<-CRYSTAL).to_string.should eq(%(hello [{"world", "world"}, "world"]))
      require "prelude"

      {% begin %}
        %a = "world"
        "hello \#{ [{ %a, %a }, %a] }"
      {% end %}
      CRYSTAL
  end

  it "surrounds {{yield}} with begin/end" do
    run(<<-CRYSTAL).to_i.should eq(2)
      macro foo
        a = {{yield}}
      end

      a = 0
      foo do
        1
        2
      end
      a
      CRYSTAL
  end

  it "initializes instance var in macro" do
    run(<<-CRYSTAL, inject_primitives: false).to_i.should eq(1)
      class Foo
        {% begin %}
          @x = 1
        {% end %}
      end

      Foo.new.@x
      CRYSTAL
  end

  it "initializes class var in macro" do
    run(<<-CRYSTAL, inject_primitives: false).to_i.should eq(1)
      class Foo
        {% begin %}
          @@x = 1
        {% end %}

        def self.x
          @@x
        end
      end

      Foo.x
      CRYSTAL
  end

  it "gets default value of instance variable of generic type" do
    run(<<-CRYSTAL).to_i.should eq(10)
      require "prelude"

      struct Int32
        def self.foo
          10
        end
      end

      class Foo(T)
        @x : T = T.foo

        def default
          {{@type.instance_vars.first.default_value}}
        end
      end

      Foo(Int32).new.default
      CRYSTAL
  end

  it "determines if variable has default value" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        @x = 1
        @y : Int32

        def initialize(@y)
        end

        def defaults
          {
            {{ @type.instance_vars.find { |i| i.name == "x" }.has_default_value? }},
            {{ @type.instance_vars.find { |i| i.name == "y" }.has_default_value? }},
          }
        end
      end

      x, y = Foo.new(2).defaults
      a = 0
      a &+= 1 if x
      a &+= 2 if y
      a
      CRYSTAL
  end

  it "expands macro with op assign inside assign (#5568)" do
    run(<<-CRYSTAL).to_string.chomp.should eq("2")
      require "prelude"

      macro expand
        {{ yield }}
      end

      def foo
        {:foo => 1}
      end

      expand do
        x = foo[:foo] += 1
        puts x
      end
      CRYSTAL
  end

  it "devirtualizes @type" do
    run(<<-CRYSTAL).to_string.should eq("Foo")
      class Foo
        def foo
          {{@type.id.stringify}}
        end
      end

      class Bar < Foo
      end

      (Foo.new || Bar.new).foo
      CRYSTAL
  end

  it "keeps heredoc contents with interpolation inside macro" do
    run(<<-CRYSTAL).to_string.should eq("  42")
      require "prelude"

      macro foo
        %foo = 42
        <<-FOO
          \#{ %foo }
        FOO
      end

      foo
      CRYSTAL
  end

  it "accepts compile-time flags" do
    run("{{ flag?(:foo) ? 1 : 0 }}", flags: %w(foo)).to_i.should eq(1)
    run("{{ flag?(:foo) ? 1 : 0 }}", Int32, flags: %w(foo)).should eq(1)
  end
end
