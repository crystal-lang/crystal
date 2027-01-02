require "../../spec_helper"

describe "Codegen: fun" do
  it "sets external linkage by default" do
    mod = codegen(<<-CRYSTAL, inject_primitives: false, single_module: false)
    fun foo; end
    fun __crystal_foo; end
    CRYSTAL
    mod.functions["foo"].linkage.should eq(LLVM::Linkage::External)
    mod.functions["__crystal_foo"].linkage.should eq(LLVM::Linkage::External)
  end

  it "sets internal linkage to __crystal_ funs when compiling to single module" do
    mod = codegen(<<-CRYSTAL, inject_primitives: false, single_module: true)
    fun foo; end
    fun __crystal_foo; end
    CRYSTAL
    mod.functions["foo"].linkage.should eq(LLVM::Linkage::External)
    mod.functions["__crystal_foo"].linkage.should eq(LLVM::Linkage::Internal)
  end

  it "defines same fun 3 or more times (#15523)" do
    run(<<-CRYSTAL, Int32).should eq(3)
      fun foo : Int32
        1
      end

      fun foo : Int32
        2
      end

      fun foo : Int32
        3
      end

      foo
      CRYSTAL
  end

  it "keeps fun defined before a lib fun declaration with the same name (#17917)" do
    run(<<-CRYSTAL, Int32).should eq(2)
      fun foo(x : Int32) : Int32
        x &+ 1
      end

      lib LibFoo
        fun foo(x : Int32) : Int32
      end

      LibFoo.foo(1)
      CRYSTAL
  end

  it "keeps fun defined after a lib fun declaration with the same name" do
    run(<<-CRYSTAL, Int32).should eq(2)
      lib LibFoo
        fun foo(x : Int32) : Int32
      end

      fun foo(x : Int32) : Int32
        x &+ 1
      end

      LibFoo.foo(1)
      CRYSTAL
  end

  it "returns void from `__crystal_main` in non-evaluated code" do
    mod = codegen(<<-CRYSTAL, inject_primitives: false)
      struct Foo
        @x = 1
        @y = ""
        @z = ""
        @w = ""
      end

      Foo.new
      CRYSTAL

    f = mod.functions["__crystal_main"]?.should_not be_nil
    f.return_type.kind.should eq(LLVM::Type::Kind::Void)
  end

  describe "inlining" do
    it "declares an extern function across modules when not optimizing" do
      main_mod = codegen(<<-CRYSTAL, single_module: false, optimization: :o0)
        module Foo
          @[AlwaysInline]
          def self.add(x)
            x &+= 1
          end
        end
        Foo.add(1)
        CRYSTAL

      name =
        {% if flag?(:msvc) %}
          ".2A.Foo.3A..3A.add.3C.Int32.3E..3A.Int32"
        {% else %}
          "*Foo::add<Int32>:Int32"
        {% end %}

      function = main_mod.functions[name]
      function.linkage.should eq(LLVM::Linkage::External)
      function.basic_blocks.empty?.should be_true
    end

    it "emits an inlineable body across modules" do
      main_mod = codegen(<<-CRYSTAL, single_module: false, optimization: :o1)
        module Foo
          @[AlwaysInline]
          def self.annotated(x)
            x &+= 1
          end

          def self.inlined(x)
            x &-= 1
          end

          @[NoInline]
          def self.outlined(x)
            x
          end
        end
        Foo.annotated(1) &+ Foo.inlined(1) &+ Foo.outlined(1)
        CRYSTAL

      annotated_name, inlined_name, outlined_name =
        {% if flag?(:msvc) %}
          {
            ".2A.Foo.3A..3A.annotated.3C.Int32.3E..3A.Int32",
            ".2A.Foo.3A..3A.inlined.3C.Int32.3E..3A.Int32",
            ".2A.Foo.3A..3A.outlined.3C.Int32.3E..3A.Int32",
          }
        {% else %}
          {
            "*Foo::annotated<Int32>:Int32",
            "*Foo::inlined<Int32>:Int32",
            "*Foo::outlined<Int32>:Int32",
          }
        {% end %}

      # doesn't emit body for no-inline functions
      annotated = main_mod.functions[outlined_name]
      annotated.linkage.should eq(LLVM::Linkage::External)
      annotated.basic_blocks.empty?.should be_true

      # emits body for always-inline functions
      annotated = main_mod.functions[annotated_name]
      annotated.attributes.should contain(LLVM::Attribute::AlwaysInline)
      annotated.linkage.should eq(LLVM::Linkage::AvailableExternally)
      annotated.basic_blocks.empty?.should be_false

      # emits body for low-complexity functions
      inlined = main_mod.functions[inlined_name]
      inlined.attributes.should_not contain(LLVM::Attribute::AlwaysInline)
      inlined.linkage.should eq(LLVM::Linkage::AvailableExternally)
      inlined.basic_blocks.empty?.should be_false
    end

    it "emits an inlineable body after taking a cross-module function pointer" do
      main_mod = codegen(<<-CRYSTAL, single_module: false, optimization: :o1)
        module Foo
          @[AlwaysInline]
          def self.add(x : Int32)
            x &+= 1
          end
        end

        proc = ->Foo.add(Int32)
        Foo.add(1)
        Foo.add(2)
        proc
        CRYSTAL

      name =
        {% if flag?(:msvc) %}
          ".2A.Foo.3A..3A.add.3C.Int32.3E..3A.Int32"
        {% else %}
          "*Foo::add<Int32>:Int32"
        {% end %}

      function = main_mod.functions[name]
      function.has_attribute_at?(LLVM::AttributeIndex::FunctionIndex, :AlwaysInline).should be_true
      function.linkage.should eq(LLVM::Linkage::AvailableExternally)
      function.basic_blocks.empty?.should be_false
    end

    {
      "no closure" => "1",
      "closured"   => "value",
    }.each_with_index do |(variant, value), index|
      it "reuses proc functions across duplicated inlineable bodies (#{variant})" do
        filename = "spec_codegen_fun_inline_proc#{index}.cr"

        result = codegen_all(<<-CRYSTAL, single_module: false, optimization: :o1, filename: filename)
          module Factory
            def self.twice
              one = yield 1
              two = yield 2
              {one, two}
            end

            @[AlwaysInline]
            def self.make(value)
              twice do |offset|
                -> { #{value} &+ offset }
              end
            end
          end

          module Consumer
            def self.run
              Factory.make(1)
            end
          end

          Consumer.run
          CRYSTAL

        proc1_name, proc2_name, factory_name =
          {% if flag?(:msvc) %}
            basename = File.basename(filename, ".cr")
            {
              ".7E.procProc.28.Int32.29..7E.#{basename}.2E.cr.3A.11",
              ".7E.p2rocProc.28.Int32.29..7E.#{basename}.2E.cr.3A.11",
              ".2A.Factory.3A..3A.make.3C.Int32.3E..3A.Tuple.28.Proc.28.Int32.29..2C..20.Proc.28.Int32.29..29.",
            }
          {% else %}
            {
              "~procProc(Int32)~#{filename}:11",
              "~proc2Proc(Int32)~#{filename}:11",
              "*Factory::make<Int32>:Tuple(Proc(Int32), Proc(Int32))",
            }
          {% end %}

        main_mod = result[""].mod
        factory_mod = result["Factory"].mod
        consumer_mod = result["Consumer"].mod

        # the Factory.make method is declared with an inlineable body in the Consumer module
        function = consumer_mod.functions[factory_name]
        function.has_attribute_at?(LLVM::AttributeIndex::FunctionIndex, :AlwaysInline).should be_true
        function.linkage.should eq(LLVM::Linkage::AvailableExternally)
        function.basic_blocks.empty?.should be_false

        # the proc functions are created in the main module (with body)
        proc1 = main_mod.functions[proc1_name]
        proc1.linkage.should eq(LLVM::Linkage::External)
        proc1.basic_blocks.empty?.should be_false

        proc2 = main_mod.functions[proc2_name]
        proc2.linkage.should eq(LLVM::Linkage::External)
        proc2.basic_blocks.empty?.should be_false

        # the same proc functions are declared as external in the Factory module (no body)
        proc1 = factory_mod.functions[proc1_name]
        proc1.linkage.should eq(LLVM::Linkage::External)
        proc1.basic_blocks.empty?.should be_true

        proc2 = factory_mod.functions[proc2_name]
        proc2.linkage.should eq(LLVM::Linkage::External)
        proc2.basic_blocks.empty?.should be_true

        # the same proc functions are declared as external in the Consumer module (no duplicated literals)
        proc1 = consumer_mod.functions[proc1_name]
        proc1.linkage.should eq(LLVM::Linkage::External)
        proc1.basic_blocks.empty?.should be_true

        proc2 = consumer_mod.functions[proc2_name]
        proc2.linkage.should eq(LLVM::Linkage::External)
        proc2.basic_blocks.empty?.should be_true
      end
    end
  end
end
