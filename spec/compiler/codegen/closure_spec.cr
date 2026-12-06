require "../../spec_helper"

describe "Code gen: closure" do
  it "codegens simple closure at global scope" do
    run(<<-CRYSTAL).to_i.should eq(1)
      a = 1
      foo = ->{ a }
      foo.call
      CRYSTAL
  end

  it "codegens simple closure in function" do
    run(<<-CRYSTAL).to_i.should eq(1)
      def foo
        a = 1
        ->{ a }
      end

      foo.call
      CRYSTAL
  end

  it "codegens simple closure in function with argument" do
    run(<<-CRYSTAL).to_i.should eq(1)
      def foo(a)
        ->{ a }
      end

      foo(1).call
      CRYSTAL
  end

  it "codegens simple closure in block" do
    run(<<-CRYSTAL).to_i.should eq(1)
      def foo
        yield
      end

      f = foo do
        x = 1
        -> { x }
      end

      f.call
      CRYSTAL
  end

  it "codegens closured nested in block" do
    run(<<-CRYSTAL).to_i.should eq(3)
      def foo
        yield
      end

      a = 1
      f = foo do
        b = 2
        -> { a &+ b }
      end
      f.call
      CRYSTAL
  end

  it "codegens closured nested in block with a call with a closure with same names" do
    run(<<-CRYSTAL).to_i.should eq(4)
      def foo
        a = 3
        f = -> { a }
        yield f.call
      end

      a = 1
      f = foo do |x|
        -> { a &+ x }
      end
      f.call
      CRYSTAL
  end

  it "codegens closure with block that declares same var" do
    run(<<-CRYSTAL).to_i.should eq(3)
      def foo
        a = 1
        yield a
      end

      f = foo do |x|
        a = 2
        -> { a &+ x }
      end
      f.call
      CRYSTAL
  end

  it "codegens closure with def that has an if" do
    run(<<-CRYSTAL).to_i.should eq(2)
      def foo
        yield 1 if 1
        yield 2
      end

      f = foo do |x|
        -> { x }
      end
      f.call
      CRYSTAL
  end

  it "codegens multiple nested blocks" do
    run(<<-CRYSTAL).to_i.should eq(9)
      def foo
        yield 1
        yield 2
        yield 3
      end

      a = 1
      f = foo do |x|
        b = 1
        foo do |y|
          c = 1
          -> { a &+ b &+ c &+ x &+ y }
        end
      end
      f.call
      CRYSTAL
  end

  it "codegens closure with nested context without new closured vars" do
    run(<<-CRYSTAL).to_i.should eq(1)
      def foo
        yield
      end

      a = 1
      f = foo do
        -> { a }
      end
      f.call
      CRYSTAL
  end

  it "codegens closure with nested context without new closured vars" do
    run(<<-CRYSTAL).to_i.should eq(2)
      def foo
        yield
      end

      def bar
        yield
      end

      a = 1
      f = foo do
        b = 1
        bar do
          -> { a &+ b }
        end
      end
      f.call
      CRYSTAL
  end

  it "codegens closure with nested context without new closured vars but with block arg" do
    run(<<-CRYSTAL).to_i.should eq(2)
      def foo
        yield
      end

      def bar
        yield 3
      end

      a = 1
      f = foo do
        b = 1
        bar do |x|
          x
          -> { a &+ b }
        end
      end
      f.call
      CRYSTAL
  end

  it "unifies types of closured var" do
    run(<<-CRYSTAL).to_i.should eq(2)
      a = 1
      f = -> { a }
      a = 2.5
      f.call.to_i!
      CRYSTAL
  end

  it "codegens closure with block" do
    run(<<-CRYSTAL).to_i.should eq(1)
      def foo
        yield
      end

      a = 1
      ->{ foo { a } }.call
      CRYSTAL
  end

  it "codegens closure with self and var" do
    run(<<-CRYSTAL).to_i.should eq(3)
      class Foo
        def initialize(@x : Int32)
        end

        def foo
          a = 2
          ->{ self.x &+ a }
        end

        def x
          @x
        end
      end

      Foo.new(1).foo.call
      CRYSTAL
  end

  it "codegens closure with implicit self and var" do
    run(<<-CRYSTAL).to_i.should eq(3)
      class Foo
        def initialize(@x : Int32)
        end

        def foo
          a = 2
          ->{ x &+ a }
        end

        def x
          @x
        end
      end

      Foo.new(1).foo.call
      CRYSTAL
  end

  it "codegens closure with instance var and var" do
    run(<<-CRYSTAL).to_i.should eq(3)
      class Foo
        def initialize(@x : Int32)
        end

        def foo
          a = 2
          ->{ @x &+ a }
        end
      end

      Foo.new(1).foo.call
      CRYSTAL
  end

  it "codegens closure with instance var" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def initialize(@x : Int32)
        end

        def foo
          ->{ @x }
        end
      end

      Foo.new(1).foo.call
      CRYSTAL
  end

  it "codegens closure with instance var and block" do
    run(<<-CRYSTAL).to_i.should eq(3)
      def bar
        yield
      end

      class Foo
        def initialize(@x : Int32)
        end

        def foo
          bar do
            a = 2
            ->{ @x &+ a }
          end
        end
      end

      Foo.new(1).foo.call
      CRYSTAL
  end

  it "codegen closure in instance method without self closured" do
    run(<<-CRYSTAL).to_i.should eq(1)
      class Foo
        def foo
          ->(a : Int32) { a }
        end
      end

      Foo.new.foo.call(1)
      CRYSTAL
  end

  it "codegens closure inside initialize inside block with self" do
    run(<<-CRYSTAL)
      def foo
        yield
      end

      class Foo
        def initialize
          -> { self }
        end
      end

      foo do
        Foo.new
      end
      CRYSTAL
  end

  it "doesn't free closure memory (bug)" do
    run(<<-CRYSTAL).to_i.should eq(1249975000_i64)
      require "compiler_spec_prelude"

      def foo
        i = 0
        while i < 50_000
          yield i
          i += 1
        end
      end

      funcs = [] of -> Int32

      foo do |x|
        funcs.push(->{ x })
      end

      a = 0_i64
      funcs.each do |func|
        a += func.call
      end
      a
      CRYSTAL
  end

  it "codegens nested closure" do
    run(<<-CRYSTAL).to_i.should eq(1)
      a = 1
      ->{ ->{ a } }.call.call
      CRYSTAL
  end

  it "codegens super nested closure" do
    run(<<-CRYSTAL).to_i.should eq(1)
      a = 1
      ->{ ->{ -> { -> { a } } } }.call.call.call.call
      CRYSTAL
  end

  it "codegens nested closure with block (1)" do
    run(<<-CRYSTAL).to_i.should eq(1)
      def foo
        yield
      end

      a = 1
      ->{ foo { ->{ a } } }.call.call
      CRYSTAL
  end

  it "codegens nested closure with block (2)" do
    run(<<-CRYSTAL).to_i.should eq(1)
      def foo
        yield
      end

      a = 1
      ->{ ->{ foo { a } } }.call.call
      CRYSTAL
  end

  it "codegens nested closure with nested closured variable" do
    run(<<-CRYSTAL).to_i.should eq(3)
      a = 1
      ->{
        b = 2
        ->{ a &+ b }
      }.call.call
      CRYSTAL
  end

  it "codegens super nested closure with nested closured variable" do
    run(<<-CRYSTAL).to_i.should eq(10)
      def foo
        yield 4
      end

      a = 1
      ->{
        b = 2
        ->{
          -> {
            -> {
              c = 3
              foo do |d|
                -> {
                  a &+ b &+ c &+ d
                }
              end
            }
          }
        }
      }.call.call.call.call.call
      CRYSTAL
  end

  it "codegens proc literal with struct" do
    run(<<-CRYSTAL).to_i.should eq(2)
      struct Foo
        def initialize(@x : Int32)
        end

        def x
          @x
        end
      end

      f = ->(foo : Foo) { foo.x }

      obj = Foo.new(2)
      f.call(obj)
      CRYSTAL
  end

  it "codegens closure with struct" do
    run(<<-CRYSTAL).to_i.should eq(3)
      struct Foo
        def initialize(@x : Int32)
        end

        def x
          @x
        end
      end

      a = 1
      f = ->(foo : Foo) {
        foo.x &+ a
      }

      obj = Foo.new(2)
      f.call(obj)
      CRYSTAL
  end

  it "codegens closure with self and arguments" do
    run(<<-CRYSTAL).to_i.should eq(3)
      class Foo
        def initialize(@x : Int32)
        end

        def foo(x)
          @x &+ x
        end

        def bar
          ->foo(Int32)
        end
      end

      f = Foo.new(1).bar
      f.call(2)
      CRYSTAL
  end

  it "codegens nested closure that mentions var in both contexts" do
    run(<<-CRYSTAL).to_i.should eq(1)
      a = 1
      f = ->{
        a
        -> { a }
      }
      f.call.call
      CRYSTAL
  end

  it "transforms block to proc literal" do
    run(<<-CRYSTAL).to_i.should eq(2)
      def foo(&block : Int32 -> Int32)
        block.call(1)
      end

      a = 1
      foo do |x|
        x &+ a
      end
      CRYSTAL
  end

  it "transforms block to proc literal with free var" do
    run(<<-CRYSTAL).to_i.should eq(10)
      def foo(&block : Int32 -> U) forall U
        block
      end

      a = 1
      g = foo { |x| x &+ a }
      h = foo { |x| x.to_f + a }
      (g.call(3) + h.call(5)).to_i!
      CRYSTAL
  end

  it "allows passing block as proc literal to new and to initialize" do
    run(<<-CRYSTAL).to_i.should eq(2)
      class Foo
        def initialize(&block : Int32 -> Float64)
          @block = block
        end

        def block
          @block
        end
      end

      a = 1
      foo = Foo.new { |x| x.to_f! + a }
      foo.block.call(1).to_i!
      CRYSTAL
  end

  it "allows giving less block args when transforming block to proc literal" do
    run(<<-CRYSTAL).to_i.should eq(2)
      def foo(&block : Int32 -> U) forall U
        block.call(1)
      end

      a = 1
      v = foo do
        1.5 + a
      end
      v.to_i!
      CRYSTAL
  end

  it "allows passing proc literal to def that captures block with &" do
    run(<<-CRYSTAL).to_i.should eq(2)
      def foo(&block : Int32 -> Int32)
        block.call(1)
      end

      a = 1
      f = ->(x : Int32) { x &+ a }
      foo &f
      CRYSTAL
  end

  it "allows mixing yield and block.call" do
    run(<<-CRYSTAL).to_i.should eq(3)
      def foo(&block : Int32 ->)
        yield 1
        block.call 2
      end

      a = 0
      foo { |x| a &+= x }
      a
      CRYSTAL
  end

  it "closures struct self" do
    run(<<-CRYSTAL).to_i.should eq(1)
      struct Foo
        def initialize(@x : Int32)
        end

        def foo
          ->{ @x }
        end
      end

      Foo.new(1).foo.call
      CRYSTAL
  end

  it "closures virtual self if class var is accessed via instance method (#11975)" do
    run(<<-CRYSTAL, Int32).should eq(102)
      class Foo
        @@x = 1

        def x
          ->{ @@x }
        end
      end

      class Bar < Foo
        @@x = 2
      end

      foo = Foo.new.as(Foo)
      bar = Bar.new.as(Foo)
      foo.x.call &* 100 &+ bar.x.call
      CRYSTAL
  end

  it "closures virtual self if class var is accessed via class method (#11975)" do
    run(<<-CRYSTAL, Int32).should eq(102)
      class Foo
        @@x = 1

        def self.x
          ->{ @@x }
        end
      end

      class Bar < Foo
        @@x = 2
      end

      foo = Foo.as(Foo.class)
      bar = Bar.as(Foo.class)
      foo.x.call &* 100 &+ bar.x.call
      CRYSTAL
  end

  it "doesn't form a closure if invoking class method" do
    run(<<-CRYSTAL).to_b.should be_false
      require "compiler_spec_prelude/proc"

      class Foo
        def self.foo
          ->{ bar }.closure?
        end

        def self.bar
        end
      end

      Foo.foo
      CRYSTAL
  end

  it "doesn't form a closure if invoking class method with self" do
    run(<<-CRYSTAL).to_b.should be_false
      require "compiler_spec_prelude/proc"

      class Foo
        def self.foo
          ->{ self.bar }.closure?
        end

        def self.bar
        end
      end

      Foo.foo
      CRYSTAL
  end

  it "captures block and accesses local variable (#2050)" do
    run(<<-CRYSTAL).to_i.should eq(1)
      def capture(&block)
        block
      end

      coco = 1
      capture do
        coco
      end
      coco
      CRYSTAL
  end

  it "codegens closured self in block (#3388)" do
    run(<<-CRYSTAL).to_i.should eq(42)
      class Foo
        def initialize(@x : Int32)
        end

        def x
          @x
        end

        def foo
          yield
          ->{ self }
        end
      end

      foo = Foo.new(42)
      foo2 = foo.foo { }
      foo2.call.x
      CRYSTAL
  end

  it "doesn't incorrectly consider local as closured (#4948)" do
    codegen(<<-CRYSTAL)
      arg = 1

      f1 = ->{
        # Here 'local' isn't to be confused with
        # the outer closured 'local'
        local = 1
        local &+ arg
      }

      arg = 2

      local = 4_i64
      f2 = ->{ local.to_i! }

      f1.call &+ f2.call
      CRYSTAL
  end

  it "ensures it can raise from the closure check" do
    expect_raises(Exception, "::raise must be of NoReturn return type!") do
      codegen(<<-CRYSTAL)
        def raise(m : String)
        end

        fun a(a : -> Int32)
        end

        value = 1
        p = ->{ value }
        a(p)
        CRYSTAL
    end
  end

  it "allows passing an external function along" do
    codegen(<<-CRYSTAL)
      require "compiler_spec_prelude"

      lib LibA
        fun a(a : Void* -> Void*)
      end

      fun b(a : Void* -> Void*)
        LibA.a(a)
      end
      CRYSTAL
  end

  it "allows passing an external function along (2)" do
    codegen(<<-CRYSTAL)
      lib LibFoo
        struct S
          callback : ->
        end
      end

      s = LibFoo::S.new
      s.callback = nil
      CRYSTAL
  end

  it "uses atomic allocation for closure data if closured variables have no inner pointers" do
    run(<<-CRYSTAL, Nil)
      fun __crystal_malloc64(size : UInt64) : Void*
        Pointer(Void).new(0_u64)
      end

      struct Foo
        @a = 1.2
        @b = true
      end

      x = 0
      y = Foo.new
      -> { {x, y} }
      nil
      CRYSTAL
  end

  it "uses non-atomic allocation for closure data if closured variables contain inner pointers" do
    run(<<-CRYSTAL, Nil)
      fun __crystal_malloc_atomic64(size : UInt64) : Void*
        Pointer(Void).new(0_u64)
      end

      class Foo
        @x : Foo?

        def foo
          -> { @x }
        end
      end

      x = Foo.new
      -> { x }

      y = Pointer(Void).new(0_u64)
      -> { y }

      x.foo
      nil
      CRYSTAL
  end

  it "uses non-atomic allocation for nested closure data" do
    # nested closures always contain a pointer to their parent closures
    run(<<-CRYSTAL, Bool).should be_false
      module Closure
        @@atomic = uninitialized Int32

        def self.atomic
          pointerof(@@atomic).as(Void*)
        end
      end

      fun __crystal_malloc_atomic64(size : UInt64) : Void*
        Closure.atomic
      end

      struct Proc
        def closure_data
          func = self
          ptr = pointerof(func).as({Void*, Void*}*)
          ptr.value[1]
        end
      end

      x = 0
      fn = -> do
        y = 0
        -> { x &+ y }
      end

      fn.call.closure_data.address == Closure.atomic.address
      CRYSTAL
  end

  it "reads a block-local closured var shadowed by a later closured var of the same name (#17779)" do
    run(<<-CRYSTAL).to_i.should eq(42)
      def bar
        yield
      end

      def foo
        x = 0
        bar do
          a = 42
          f = ->{ a }
          x = f.call
        end
        a = 7
        g = ->{ a }
        g.call
        x
      end

      foo
      CRYSTAL
  end

  it "reads a block-local var in a captured block shadowed by a later captured var of the same name (#17779)" do
    run(<<-CRYSTAL).to_i.should eq(42)
      def bar
        yield
      end

      def capture(&block : -> Int32)
        block.call
      end

      def foo
        x = 0
        bar do
          a = 42
          x = capture { a }
        end
        a = 7
        capture { a }
        x
      end

      foo
      CRYSTAL
  end

  it "reads a block-local closured var shadowed by a later closured top-level var of the same name (#17779)" do
    run(<<-CRYSTAL).to_i.should eq(42)
      def bar
        yield
      end

      x = 0
      bar do
        a = 42
        f = ->{ a }
        x = f.call
      end
      a = 7
      g = ->{ a }
      g.call
      x
      CRYSTAL
  end

  it "reads a block-local closured var of a different type than a later closured var of the same name (#17779)" do
    run(<<-CRYSTAL).to_string.should eq("forty-two")
      def bar
        yield
      end

      def foo
        s = ""
        bar do
          a = "forty-two"
          f = ->{ a }
          s = f.call
        end
        a = 7
        g = ->{ a }
        g.call
        s
      end

      foo
      CRYSTAL
  end

  it "reads a closured block arg that shadows an earlier closured local of the same name (#17779)" do
    run(<<-CRYSTAL).to_i.should eq(42)
      def bar
        yield 42
      end

      def foo
        a = 7
        g = ->{ a }
        x = 0
        bar do |a|
          f = ->{ a }
          x = f.call
        end
        g.call
        x
      end

      foo
      CRYSTAL
  end
end
