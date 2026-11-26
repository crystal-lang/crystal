require "../../spec_helper"

describe "Semantic: exception" do
  it "prints an unknown location for a macro without a source location" do
    error = Crystal::TypeException.new("error")
    filename = Crystal::VirtualFile.new(Crystal::Macro.new("foo"), "", nil)
    io = IO::Memory.new

    error.append_macro_definition_location(io, filename)

    io.to_s.should eq("unknown location")
  end

  it "type is union of main and rescue blocks" do
    assert_type(<<-CRYSTAL) { union_of(int32, char) }
      begin
        1
      rescue
        'a'
      end
      CRYSTAL
  end

  it "type union with empty main block" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      begin
      rescue
        1
      end
      CRYSTAL
  end

  it "type union with empty rescue block" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      begin
        1
      rescue
      end
      CRYSTAL
  end

  it "type for exception handler for explicit types" do
    assert_type(<<-CRYSTAL) { int32 }
      require "compiler_spec_prelude"

      class MyEx < Exception
      end

      begin
        raise MyEx.new
      rescue MyEx
        1
      end
      CRYSTAL
  end

  it "marks method calling method that raises as raises" do
    result = assert_type(<<-CRYSTAL) { int32 }
      lib LibFoo
        @[Raises]
        fun some_fun : Int32
      end

      def foo
        LibFoo.some_fun
      end

      foo
      CRYSTAL
    mod = result.program
    a_def = mod.lookup_first_def("foo", false)
    def_instance = mod.lookup_def_instance(DefInstanceKey.new(a_def.object_id, [] of Type, nil, nil)).should_not be_nil
    def_instance.raises?.should be_true
  end

  it "marks method calling lib fun that raises as raises" do
    result = assert_type(<<-CRYSTAL) { int32 }
      @[Raises]
      fun some_fun : Int32; 1; end

      def foo
        some_fun
      end

      foo
      CRYSTAL
    mod = result.program
    a_def = mod.lookup_first_def("foo", false)
    def_instance = mod.lookup_def_instance(DefInstanceKey.new(a_def.object_id, [] of Type, nil, nil)).should_not be_nil
    def_instance.raises?.should be_true
  end

  it "types exception var with no types" do
    assert_type(<<-CRYSTAL) { union_of(nil_type, exception.virtual_type) }
      a = nil
      begin
      rescue ex
        a = ex
      end
      a
      CRYSTAL
  end

  it "types exception with type" do
    assert_type(<<-CRYSTAL) { union_of(nil_type, types["Ex"].virtual_type) }
      class Ex < Exception
      end

      a = nil
      begin
      rescue ex : Ex
        a = ex
      end
      a
      CRYSTAL
  end

  it "types var as not nil if defined inside begin and defined inside rescue" do
    assert_type(<<-CRYSTAL) { int32 }
      begin
        a = 1
      rescue
        a = 2
      end
      a
      CRYSTAL
  end

  it "types var as nilable if previously nilable (1)" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { nilable int32 }
      if 1 == 2
        a = 1
      end

      begin
        a = 2
      rescue
      end
      a
      CRYSTAL
  end

  it "types var as nilable if previously nilable (2)" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { nilable int32 }
      if 1 == 2
        a = 1
      end

      begin
      rescue
        a = 2
      end
      a
      CRYSTAL
  end

  it "errors if caught exception is not a subclass of Exception" do
    assert_error "begin; rescue ex : Int32; end", "Int32 cannot be used for `rescue`. Only subclasses of `Exception` and modules, or unions thereof, are allowed."
  end

  it "errors if caught exception is a union but not all types are valid" do
    assert_error "begin; rescue ex : Union(Exception, String); end", "(Exception | String) cannot be used for `rescue`. Only subclasses of `Exception` and modules, or unions thereof, are allowed."
  end

  it "errors if caught exception is a nested union but not all types are valid" do
    assert_error "begin; rescue ex : Union(Exception, Union(Exception, String)); end", "(Exception | String) cannot be used for `rescue`. Only subclasses of `Exception` and modules, or unions thereof, are allowed."
  end

  it "errors if caught exception is not a subclass of Exception without var" do
    assert_error "begin; rescue Int32; end", "Int32 cannot be used for `rescue`. Only subclasses of `Exception` and modules, or unions thereof, are allowed."
  end

  assert_syntax_error "begin; rescue ex; rescue ex : Foo; end; ex",
    "specific rescue must come before catch-all rescue"

  assert_syntax_error "begin; rescue ex; rescue; end; ex",
    "catch-all rescue can only be specified once"

  assert_syntax_error "begin; else; 1; end",
    "'else' is useless without 'rescue'"

  it "types code with abstract exception that delegates method" do
    assert_type(<<-CRYSTAL) { int32 }
      class Object
        def foo
          bar(1)
        end

        def bar(x)
          1
        end
      end

      class SomeException < ::Exception
      end

      abstract class FooException < ::Exception
        def bar(io)
          bar2(nil, io)
        end
      end

      begin
      rescue ex
        ex.foo
      end

      1
      CRYSTAL
  end

  it "transform nodes in else block" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      begin
      rescue
      else
        1 || nil
      end
      CRYSTAL
  end

  it "types var as nilable inside ensure (1)" do
    result = assert_type(<<-CRYSTAL) { int32 }
      require "compiler_spec_prelude"

      def p(value)
      end

      n = nil
      begin
        raise "hey"
        n = 3
      ensure
        p n
      end
      n
      CRYSTAL
    mod = result.program
    eh = result.node.as(Expressions).expressions[-2]
    call_p_n = eh.as(ExceptionHandler).ensure.should be_a(Call)
    call_p_n.args.first.type.should eq(mod.nilable(mod.int32))
  end

  it "types var as nilable inside ensure (2)" do
    result = assert_type(<<-CRYSTAL) { int32 }
      require "compiler_spec_prelude"

      def p(value)
      end

      begin
        raise "hey"
        n = 3
      ensure
        p n
      end
      n
      CRYSTAL
    mod = result.program
    eh = result.node.as(Expressions).expressions[-2]
    call_p_n = eh.as(ExceptionHandler).ensure.should be_a(Call)
    call_p_n.args.first.type.should eq(mod.nilable(mod.int32))
  end

  it "marks fun as raises" do
    result = assert_type(<<-CRYSTAL) { int32 }
      @[Raises]
      fun foo : Int32; 1; end
      foo
      CRYSTAL
    mod = result.program
    a_def = mod.lookup_first_def("foo", false).should_not be_nil
    a_def.raises?.should be_true
  end

  it "marks def as raises" do
    result = assert_type(<<-CRYSTAL) { int32 }
      @[Raises]
      def foo
        1
      end

      foo
      CRYSTAL
    mod = result.program
    a_def = mod.lookup_first_def("foo", false).should_not be_nil
    a_def.raises?.should be_true
  end

  it "marks method that calls another method that raises as raises, recursively" do
    result = assert_type(<<-CRYSTAL) { int32 }
      @[Raises]
      def foo
        1
      end

      def bar
        foo
      end

      def baz
        bar
      end

      foo
      bar
      baz
      CRYSTAL
    call = result.node.as(Expressions).expressions.last.as(Call)
    call.target_defs.should_not(be_nil).first.raises?.should be_true
  end

  it "marks method as raises through recursive cycle (#17644)" do
    result = assert_type(<<-CRYSTAL) { int32 }
      @[Raises]
      def foo
        -1
      end

      def foo1(first)
        foo2 if first
        foo4 if first
        foo
      end

      def foo2
        foo3
      end

      def foo3
        foo1(false)
      end

      def foo4
        foo2
      end

      foo1(true)
      foo2
      foo3
      foo4
      CRYSTAL
    [-1, -2, -3, -4].each do |index|
      call = result.node.as(Expressions).expressions[index].as(Call)
      call.target_defs.should_not(be_nil).first.raises?.should be_true
    end
  end

  it "marks proc calls as raises" do
    result = assert_type("->{ 1 }.call", inject_primitives: true) { int32 }
    call = result.node.as(Expressions).last.as(Call)
    call.target_def.raises?.should be_true
  end

  it "marks a proc definition calling a raising method as raises" do
    result = assert_type(<<-CRYSTAL) { proc_of(int32) }
      @[Raises]
      def raising
        1
      end

      -> { raising }
      CRYSTAL
    proc = result.node.as(Expressions).last.as(ProcLiteral)
    proc.def.raises?.should be_true
  end

  it "does not mark a method returning a raising proc as raises" do
    result = assert_type(<<-CRYSTAL) { proc_of(int32) }
      @[Raises]
      def raising
        1
      end

      def foo
        -> { raising }
      end

      foo
      CRYSTAL
    a_def = result.node.as(Expressions).last.as(Call).target_def
    a_def.raises?.should be_false
    a_def.body.as(ProcLiteral).def.raises?.should be_true
  end

  it "does not mark an outer proc as raises when returning a raising proc" do
    result = assert_type(<<-CRYSTAL) { proc_of(proc_of(int32)) }
      @[Raises]
      def raising
        1
      end

      -> { -> { raising } }
      CRYSTAL
    proc = result.node.as(Expressions).last.as(ProcLiteral)
    proc.def.raises?.should be_false
    proc.def.body.as(ProcLiteral).def.raises?.should be_true
  end

  it "marks `#as` as raises" do
    result = assert_type(<<-CRYSTAL) { string }
      def foo(x)
        x.as(String)
      end

      foo(1 || "")
      CRYSTAL
    a_def = result.node.as(Expressions).last.as(Call).target_def
    a_def.raises?.should be_true
  end

  it "does not mark `#as?` as raises" do
    result = assert_type(<<-CRYSTAL) { nilable string }
      def foo(x)
        x.as?(String)
      end

      foo(1 || "")
      CRYSTAL
    a_def = result.node.as(Expressions).last.as(Call).target_def
    a_def.raises?.should be_false
  end

  it "shadows local variable (1)" do
    assert_type(<<-CRYSTAL) { union_of(int32, types["Exception"].virtual_type) }
      require "compiler_spec_prelude"

      a = 1
      begin
        raise "OH NO"
      rescue a
        a
      end
      a
      CRYSTAL
  end

  it "remains nilable after rescue" do
    assert_type(<<-CRYSTAL) { nilable types["Exception"].virtual_type }
      require "compiler_spec_prelude"

      begin
        raise "OH NO"
      rescue a
        a
      end
      a
      CRYSTAL
  end

  it "doesn't consider vars as nilable inside else (#610)" do
    assert_type(<<-CRYSTAL) { int32 }
      x = 1
      begin
        a = 1
      rescue
      else
        x = a
      end
      x
      CRYSTAL
  end

  it "types instance variable as nilable if assigned inside an exception handler (#1845)" do
    assert_error <<-CRYSTAL, "instance variable '@bar' of Foo must be Int32, not Nil"
      class Foo
        def initialize
          begin
            @bar = 1
          rescue
          end
        end

        def bar
          @bar
        end
      end

      foo = Foo.new
      foo.bar
      CRYSTAL
  end

  it "doesn't type instance variable as nilable if assigned inside an exception handler after being assigned" do
    assert_type(<<-CRYSTAL) { int32 }
      class Foo
        def initialize
          @bar = 1
          begin
            @bar = 1
          rescue
          end
        end

        def bar
          @bar
        end
      end

      foo = Foo.new
      foo.bar
      CRYSTAL
  end

  it "correctly types #1988" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      begin
        x = 1
      rescue
      end

      if x.is_a?(Int32)
        x
      else
        x
      end
      CRYSTAL
  end

  it "doesn't crash on break inside rescue, in while (#2441)" do
    assert_type(<<-CRYSTAL) { nilable types["Exception"].virtual_type }
      while true
        begin
        rescue ex
          break
        end
      end

      ex
      CRYSTAL
  end

  it "types var assignment inside block inside exception handler (#3324)" do
    assert_type(<<-CRYSTAL) { union_of(int32, string) }
      def foo
        yield
      end

      var = 1
      begin
        foo do
          var = "foo"
        end
      rescue
      end
      var
      CRYSTAL
  end

  it "marks instance variable as nilable if assigned inside rescue inside initialize" do
    assert_error <<-CRYSTAL, "instance variable '@x' of Foo must be Int32, not Nil"
      class Coco < Exception
        def initialize(@x : Foo)
        end
      end

      class Foo
        def initialize
          @x = 1
        rescue
          raise Coco.new(self)
        end
      end

      Foo.new
      CRYSTAL
  end

  it "assigns var inside ensure (1) (#3919)" do
    assert_type(<<-CRYSTAL) { int32 }
      begin
      ensure
        a = 1
      end
      a
      CRYSTAL
  end

  it "assigns var inside ensure (2) (#3919)" do
    assert_type(<<-CRYSTAL) { int32 }
      a = true
      begin
      ensure
        a = 1
      end
      a
      CRYSTAL
  end

  it "types a var introduced in an if inside ensure as nilable" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      begin
      ensure
        if false
          a = 1
        end
      end
      a
      CRYSTAL
  end

  it "types a var introduced in a while inside ensure as nilable" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      begin
      ensure
        while false
          a = 1
        end
      end
      a
      CRYSTAL
  end

  it "doesn't infect type to variable before handler (#4002)" do
    assert_type(<<-CRYSTAL) { int32 }
      a = 1
      b = a
      begin
        a = 'a'
      rescue
      end
      b
      CRYSTAL
  end

  it "detects reading nil-if-read variable after exception handler (#4723)" do
    result = assert_type(<<-CRYSTAL) { nilable int32 }
      if true
        foo = 42
      end

      # Now, `@vars["foo"].type` is `Int32` and `@vars["foo"].nil_if_read?` is `true`.

      begin
      rescue
      end

      # If `@vars["foo"].nil_if_read?` is `true`, `foo` on `program.vars`
      # binds to `nil` node, so `program.vars["foo"].type` becomes `Int32 | Nil`.
      # However if not (it is BUG), `program.vars["foo"].type` is `Int32`
      # even though the type of the node `foo` is `Int32 | Nil`.
      foo
      CRYSTAL
    program = result.program
    program.vars["foo"].type.should be(program.nilable program.int32)
  end

  it "preserves nil-if-read from the body when rescue assigns the variable (#15760)" do
    result = assert_type(<<-CRYSTAL) { nilable bool }
      if true
        x = false
      end

      begin
      rescue
        x = false
      end

      x
      CRYSTAL
    result.program.vars["x"].type.should eq(result.program.nilable(result.program.bool))
  end

  it "drops previous nilability when both body and rescue assign the variable" do
    result = assert_type(<<-CRYSTAL) { bool }
      if true
        x = false
      end

      begin
        x = true
      rescue
        x = false
      end

      x
      CRYSTAL
    result.program.vars["x"].type.should eq(result.program.bool)
  end

  it "can't return from ensure (#4470)" do
    assert_error(<<-CRYSTAL, "can't return from ensure")
      def foo
        return 1
      ensure
        return 2
      end

      foo
      CRYSTAL
  end

  it "can't return from block inside ensure (#4470)" do
    assert_error(<<-CRYSTAL, "can't return from ensure")
      def once
        yield
      end

      def foo
        return 1
      ensure
        once do
          return 2
        end
      end

      foo
      CRYSTAL
  end

  it "can't return from while inside ensure (#4470)" do
    assert_error(<<-CRYSTAL, "can't return from ensure")
      def foo
        return 1
      ensure
        while true
          return 2
        end
      end

      foo
      CRYSTAL
  end

  it "can't use break inside while inside ensure (#4470)" do
    assert_error(<<-CRYSTAL, "can't use break inside ensure")
      while true
        begin
          break
        ensure
          break
        end
      end
      CRYSTAL
  end

  it "can use break inside while inside ensure (#4470)" do
    assert_type(<<-CRYSTAL) { nil_type }
      while true
        begin
          break
        ensure
          while true
            break
          end
        end
      end
      CRYSTAL
  end

  it "can't use break inside block inside ensure (#4470)" do
    assert_error(<<-CRYSTAL, "can't use break inside ensure")
      def loop
        while true
          yield
        end
      end

      loop do
        begin
          break
        ensure
          break
        end
      end
      CRYSTAL
  end

  it "can use break inside block inside ensure (#4470)" do
    assert_type(<<-CRYSTAL) { nil_type }
      def loop
        while true
          yield
        end
      end

      loop do
        begin
          break
        ensure
          loop do
            break
          end
        end
      end
      CRYSTAL
  end

  it "can't use next inside while inside ensure (#4470)" do
    assert_error(<<-CRYSTAL, "can't use next inside ensure")
      while true
        begin
          break
        ensure
          next
        end
      end
      CRYSTAL
  end

  it "can't use next inside block inside ensure (#4470)" do
    assert_error(<<-CRYSTAL, "can't use next inside ensure")
      def loop
        while true
          yield
        end
      end

      loop do
        begin
          break
        ensure
          next
        end
      end
      CRYSTAL
  end

  it "can use next inside while inside ensure (#4470)" do
    assert_type(<<-CRYSTAL, inject_primitives: true) { nil_type }
      while true
        begin
          break
        ensure
          a = 0
          while a < 1
            a = 1
            next
          end
        end
      end
      CRYSTAL
  end

  it "can use next inside block inside ensure (#4470)" do
    assert_type(<<-CRYSTAL) { nil_type }
      def loop
        while true
          yield
        end
      end

      def once
        yield
      end

      loop do
        begin
          break
        ensure
          once do
            next
          end
        end
      end
      CRYSTAL
  end

  it "correctly types variables inside conditional inside exception handler with no-return rescue (#8012)" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      def foo
        begin
          x = 99 if false
        rescue
          return 10
        end

        x
      end

      foo
      CRYSTAL
  end

  it "gets a non-nilable type if all rescue are unreachable (#8751)" do
    assert_no_errors <<-CRYSTAL, inject_primitives: true
      while true
        begin
          foo = 1
          break
        rescue
          foo
          break
        end

        foo &+ 2
      end
      CRYSTAL
  end

  it "correctly types variable assigned inside nested exception handler (#9769)" do
    assert_type(<<-CRYSTAL) { union_of(int32, string) }
      int = 1
      begin
        begin
          int = "a"
        rescue
        end
      rescue
      end
      int
      CRYSTAL
  end

  it "types a var after begin rescue as having all possible types and nil in begin if read (2)" do
    assert_type(<<-CRYSTAL) { union_of [int32, char, nil_type] of Type }
      begin
        a = 2
        a = 'a'
      rescue
      end
      a
      CRYSTAL
  end

  it "merges the final body and rescue assignments after begin rescue" do
    assert_type(<<-CRYSTAL) { union_of(string, bool) }
      a = 1.5
      begin
        a = 2
        a = 'a'
        a = "hello"
      rescue ex
        a = false
      end
      a
      CRYSTAL
  end

  it "types a var after begin rescue as having all possible types in begin and rescue" do
    assert_type(<<-CRYSTAL) { union_of [int32, char, string, nil_type] of Type }
      b = 2
      begin
        a = 2
        a = 'a'
        a = "hello"
      rescue ex
        b = a
      end
      b
      CRYSTAL
  end

  it "types a var after begin rescue with no-return in rescue" do
    assert_type(<<-CRYSTAL) { string }
      lib LibC
        fun exit : NoReturn
      end

      begin
        a = 2
        a = 'a'
        a = "hello"
      rescue ex
        LibC.exit
      end
      a
      CRYSTAL
  end

  it "types a var after rescue as being nilable" do
    assert_type(<<-CRYSTAL) { nilable int32 }
      begin
      rescue
        a = 1
      end
      a
      CRYSTAL
  end
end
