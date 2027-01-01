require "../../support/syntax"

private def regex(string, options = Regex::CompileOptions::None)
  string = StringLiteral.new(string) if string.is_a?(String)
  RegexLiteral.new(string, options)
end

private def command(string)
  string = StringLiteral.new(string) if string.is_a?(String)
  Call.new("`", string)
end

private def string_array(*args)
  ary = [] of ASTNode
  ary.concat(args)
  ary.array_of(Crystal::Path.global("String"))
end

private def symbol_array(*args)
  ary = [] of ASTNode
  ary.concat(args)
  ary.array_of(Crystal::Path.global("Symbol"))
end

private def it_parses(string, expected_node, file = __FILE__, line = __LINE__, *, focus : Bool = false)
  it "parses #{string.dump}", file, line, focus: focus do
    parser = Parser.new(string)
    parser.filename = "/foo/bar/baz.cr"
    node = parser.parse

    # If it's an Array, map it all to ASTNode (the array might be of a
    # union that's not exactly ASTNode). Not having to write `[...] of ASTNode`
    # simplifies testing a bit.
    local_expected_node = expected_node
    if local_expected_node.is_a?(Array)
      local_expected_node = local_expected_node.map(&.as(ASTNode))
    end

    node.should eq(Expressions.from(local_expected_node))
  end
end

private def it_parses_literal(literal, expectations, *, file = __FILE__, line = __LINE__)
  # For percent literals, add additional variants. But allow them to be overridden with different expectations.
  expectations.dup.each do |delimiter, expected_node|
    if delimiter.starts_with?("%")
      expectations.put_if_absent("#{delimiter[..-2]}{", expected_node)
      expectations.put_if_absent("#{delimiter[..-2]}|", expected_node)
    end
  end
  expectations.each do |delimiter, expected_node|
    end_delimiter = case delimiter[-1]
                    when '[' then ']'
                    when '{' then '}'
                    when '(' then ')'
                    else
                      delimiter[-1]
                    end
    source = "#{delimiter}#{literal}#{end_delimiter}"
    if expected_node.is_a?(String)
      assert_syntax_error source, expected_node, metafile: file, metaline: line
    else
      it_parses source, expected_node, file: file, line: line
    end
  end
end

private def location_to_index(string, location)
  index = 0
  (location.line_number - 1).times do
    index = string.index!('\n', index) + 1
  end
  index + location.column_number - 1
end

private def source_between(string, loc, end_loc)
  beginning = location_to_index(string, loc.not_nil!)
  ending = location_to_index(string, end_loc.not_nil!)
  string[beginning..ending]
end

private def node_source(string, node)
  source_between(string, node.location, node.end_location)
end

private def assert_end_location(source, line_number = 1, column_number = source.size, file = __FILE__, line = __LINE__, *, focus : Bool = false)
  it "gets corrects end location for #{source.inspect}", file, line, focus: focus do
    string = "#{source}; 1"
    parser = Parser.new(string)
    node = parser.parse.as(Expressions).expressions[0]
    node_source(string, node).should eq(source)
    end_loc = node.end_location.should_not be_nil
    end_loc.line_number.should eq(line_number)
    end_loc.column_number.should eq(column_number)
  end
end

private def assert_location(node : ASTNode, start_line_number : Int32, end_line_number : Int32) : Nil
  location = node.location.should_not be_nil
  location.line_number.should eq start_line_number
  location = node.end_location.should_not be_nil
  location.line_number.should eq end_line_number
end

module Crystal
  describe "Parser" do
    it_parses "nil", NilLiteral.new

    it_parses "true", true.bool
    it_parses "false", false.bool

    it_parses "1", 1.int32
    it_parses "+1", 1.int32
    it_parses "-1", -1.int32

    it_parses "1_i64", 1.int64
    it_parses "+1_i64", 1.int64
    it_parses "-1_i64", -1.int64

    it_parses "1_u128", 1.uint128
    it_parses "1_i128", 1.int128

    it_parses "1.0", 1.0.float64
    it_parses "+1.0", 1.0.float64
    it_parses "-1.0", -1.0.float64

    it_parses "1.0_f32", "1.0".float32
    it_parses "+1.0_f32", "+1.0".float32
    it_parses "-1.0_f32", "-1.0".float32

    it_parses "2.3_f32", 2.3.float32

    it_parses "'a'", CharLiteral.new('a')

    it_parses %("foo"), "foo".string
    it_parses %(""), "".string
    it_parses %("hello \\\n     world"), "hello world".string
    it_parses %("hello \\\r\n     world"), "hello world".string
    it_parses %("hello \\\n\n     world"), "hello \n     world".string
    it_parses %("hello \\\n  \n     world"), "hello \n     world".string
    it_parses %("hello \\\r\n\r\n     world"), "hello \r\n     world".string
    it_parses %("hello \\\n\\\n     world"), "hello world".string

    # Octal escapes take at most three digits (#13520)
    it_parses %("\\0002"), "\u{0}2".string
    it_parses %("\\1111"), "I1".string
    it_parses %(:"\\1111"), "I1".symbol

    it_parses %(%Q{hello \\n world}), "hello \n world".string
    it_parses %(%q{hello \\n world}), "hello \\n world".string
    it_parses %(%q{hello \#{foo} world}), "hello \#{foo} world".string

    it_parses %(macro foo\n%q(%t{})\nend), Macro.new("foo", body: Expressions.from(["%q(%t".macro_literal, "{})\n".macro_literal] of ASTNode))
    it_parses %(macro foo\n%(%t{})\nend), Macro.new("foo", body: Expressions.from(["%(%t".macro_literal, "{})\n".macro_literal] of ASTNode))
    it_parses %(macro foo\n%q(%t{)\nend), Macro.new("foo", body: Expressions.from(["%q(%t".macro_literal, "{)\n".macro_literal] of ASTNode))
    it_parses %(macro foo\n%(%t{)\nend), Macro.new("foo", body: Expressions.from(["%(%t".macro_literal, "{)\n".macro_literal] of ASTNode))

    it_parses %({% begin %}\n%q(%t{})\n{% end %}), MacroIf.new(true.bool, Expressions.from(["\n%q(%t".macro_literal, "{})\n".macro_literal] of ASTNode))
    it_parses %({% begin %}\n%(%t{})\n{% end %}), MacroIf.new(true.bool, Expressions.from(["\n%(%t".macro_literal, "{})\n".macro_literal] of ASTNode))
    it_parses %({% begin %}\n%q(%t{)\n{% end %}), MacroIf.new(true.bool, Expressions.from(["\n%q(%t".macro_literal, "{)\n".macro_literal] of ASTNode))
    it_parses %({% begin %}\n%(%t{)\n{% end %}), MacroIf.new(true.bool, Expressions.from(["\n%(%t".macro_literal, "{)\n".macro_literal] of ASTNode))
    it_parses %({% begin %}\n%(\#{%foo})\n{% end %}), MacroIf.new(true.bool, Expressions.from(["\n%(\#{".macro_literal, MacroVar.new("foo"), "})\n".macro_literal] of ASTNode))

    # #17933
    it_parses %(macro foo\n%q(\\)\nend), Macro.new("foo", body: MacroLiteral.new(%(%q(\\)\n)))
    it_parses "macro foo\n%w(\\))\nend", Macro.new("foo", body: MacroLiteral.new("%w(\\))\n"))
    it_parses "macro foo\n%i(\\))\nend", Macro.new("foo", body: MacroLiteral.new("%i(\\))\n"))
    it_parses "macro foo\n%Q(\\))\nend", Macro.new("foo", body: MacroLiteral.new("%Q(\\))\n"))
    it_parses %({% begin %}\n%q(\\)\n{% end %}), MacroIf.new(true.bool, MacroLiteral.new(%(\n%q(\\)\n)))

    it_parses ":foo", "foo".symbol
    it_parses ":foo!", "foo!".symbol
    it_parses ":foo?", "foo?".symbol
    it_parses ":\"foo\"", "foo".symbol
    it_parses ":かたな", "かたな".symbol
    it_parses ":+", "+".symbol
    it_parses ":-", "-".symbol
    it_parses ":*", "*".symbol
    it_parses ":/", "/".symbol
    it_parses ":==", "==".symbol
    it_parses ":<", "<".symbol
    it_parses ":<=", "<=".symbol
    it_parses ":>", ">".symbol
    it_parses ":>=", ">=".symbol
    it_parses ":!", "!".symbol
    it_parses ":!=", "!=".symbol
    it_parses ":=~", "=~".symbol
    it_parses ":!~", "!~".symbol
    it_parses ":&", "&".symbol
    it_parses ":|", "|".symbol
    it_parses ":^", "^".symbol
    it_parses ":~", "~".symbol
    it_parses ":**", "**".symbol
    it_parses ":&**", "&**".symbol
    it_parses ":>>", ">>".symbol
    it_parses ":<<", "<<".symbol
    it_parses ":%", "%".symbol
    it_parses ":[]", "[]".symbol
    it_parses ":[]?", "[]?".symbol
    it_parses ":[]=", "[]=".symbol
    it_parses ":<=>", "<=>".symbol
    it_parses ":===", "===".symbol
    it_parses ":[]=", "[]=".symbol
    it_parses ":[]?", "[]?".symbol
    it_parses %(:"\\\\foo"), "\\foo".symbol
    it_parses %(:"\\"foo"), "\"foo".symbol
    it_parses %(:"\\"foo\\""), "\"foo\"".symbol
    it_parses %(:"\\a\\b\\n\\r\\t\\v\\f\\e"), "\a\b\n\r\t\v\f\e".symbol
    it_parses %(:"\\u{61}"), "a".symbol
    it_parses %(:""), "".symbol

    it_parses "[1, 2]", ([1.int32, 2.int32] of ASTNode).array
    it_parses "[\n1, 2]", ([1.int32, 2.int32] of ASTNode).array
    it_parses "[1,\n 2,]", ([1.int32, 2.int32] of ASTNode).array

    it_parses "1 + 2", Call.new(1.int32, "+", 2.int32)
    it_parses "1 +\n2", Call.new(1.int32, "+", 2.int32)
    it_parses "1 +2", Call.new(1.int32, "+", 2.int32)
    it_parses "1 -2", Call.new(1.int32, "-", 2.int32)
    it_parses "1 +2.0", Call.new(1.int32, "+", 2.float64)
    it_parses "1 -2.0", Call.new(1.int32, "-", 2.float64)
    it_parses "1 +2_i64", Call.new(1.int32, "+", 2.int64)
    it_parses "1 -2_i64", Call.new(1.int32, "-", 2.int64)
    it_parses "1\n+2", [1.int32, 2.int32] of ASTNode
    it_parses "1;+2", [1.int32, 2.int32] of ASTNode
    it_parses "1 - 2", Call.new(1.int32, "-", 2.int32)
    it_parses "1 -\n2", Call.new(1.int32, "-", 2.int32)
    it_parses "1\n-2", [1.int32, -2.int32] of ASTNode
    it_parses "1;-2", [1.int32, -2.int32] of ASTNode
    it_parses "1 * 2", Call.new(1.int32, "*", 2.int32)
    it_parses "1 * -2", Call.new(1.int32, "*", -2.int32)
    it_parses "2 * 3 + 4 * 5", Call.new(Call.new(2.int32, "*", 3.int32), "+", Call.new(4.int32, "*", 5.int32))
    it_parses "1 / 2", Call.new(1.int32, "/", 2.int32)
    it_parses "1 / -2", Call.new(1.int32, "/", -2.int32)
    it_parses "2 / 3 + 4 / 5", Call.new(Call.new(2.int32, "/", 3.int32), "+", Call.new(4.int32, "/", 5.int32))
    it_parses "2 * (3 + 4)", Call.new(2.int32, "*", Expressions.new([Call.new(3.int32, "+", 4.int32)] of ASTNode))
    it_parses "a = 1; b = 2; c = 3; a-b-c", Expressions.new([
      Assign.new("a".var, 1.int32),
      Assign.new("b".var, 2.int32),
      Assign.new("c".var, 3.int32),
      Call.new(Call.new("a".var, "-", "b".var), "-", "c".var),
    ])
    it_parses "a = 1; b = 2; c = 3; a-b -c", Expressions.new([
      Assign.new("a".var, 1.int32),
      Assign.new("b".var, 2.int32),
      Assign.new("c".var, 3.int32),
      Call.new(Call.new("a".var, "-", "b".var), "-", "c".var),
    ])
    it_parses "1/2", Call.new(1.int32, "/", [2.int32] of ASTNode)
    it_parses "1 + /foo/", Call.new(1.int32, "+", regex("foo"))
    it_parses "1+0", Call.new(1.int32, "+", 0.int32)
    it_parses "a = 1; a /b", [Assign.new("a".var, 1.int32), Call.new("a".var, "/", "b".call)]
    it_parses "a = 1; a/b", [Assign.new("a".var, 1.int32), Call.new("a".var, "/", "b".call)]
    it_parses "a = 1; (a)/b", [Assign.new("a".var, 1.int32), Call.new(Expressions.new(["a".var] of ASTNode), "/", "b".call)]
    it_parses "_ = 1", Assign.new(Underscore.new, 1.int32)
    it_parses "@foo/2", Call.new("@foo".instance_var, "/", 2.int32)
    it_parses "@@foo/2", Call.new("@@foo".class_var, "/", 2.int32)
    it_parses "self/2", Call.new("self".var, "/", 2.int32)
    it_parses "self//2", Call.new("self".var, "//", 2.int32)
    it_parses "nil/2", Call.new(NilLiteral.new, "/", 2.int32)
    it_parses "true/2", Call.new(true.bool, "/", 2.int32)
    it_parses "false/2", Call.new(false.bool, "/", 2.int32)
    it_parses "super/2", Call.new("super".call, "/", 2.int32)
    it_parses "previous_def/2", Call.new("previous_def".call, "/", 2.int32)
    it_parses "1+2*3", Call.new(1.int32, "+", Call.new(2.int32, "*", 3.int32))
    it_parses "foo[] /2", Call.new(Call.new("foo".call, "[]"), "/", 2.int32)
    it_parses "foo[]?", Call.new("foo".call, "[]?")
    it_parses "foo[]?.bar", Call.new(Call.new("foo".call, "[]?"), "bar")
    it_parses "foo[]?[]?", Call.new(Call.new("foo".call, "[]?"), "[]?")

    assert_syntax_error "foo[]? = 1"
    assert_syntax_error "foo[]? += 1"

    it_parses "foo[1] /2", Call.new(Call.new("foo".call, "[]", 1.int32), "/", 2.int32)
    it_parses "[1] /2", Call.new(([1.int32] of ASTNode).array, "/", 2.int32)
    it_parses "2**3**4", Call.new(2.int32, "**", Call.new(3.int32, "**", 4.int32))

    it_parses %(foo%i), Call.new("foo".call, "%", "i".call)
    it_parses %(foo%q), Call.new("foo".call, "%", "q".call)
    it_parses %(foo%Q), Call.new("foo".call, "%", "Q".path)
    it_parses %(foo%r), Call.new("foo".call, "%", "r".call)
    it_parses %(foo%x), Call.new("foo".call, "%", "x".call)
    it_parses %(foo%w), Call.new("foo".call, "%", "w".call)
    it_parses %(foo%W), Call.new("foo".call, "%", "W".path)

    it_parses %(foo %i), Call.new("foo".call, "%", "i".call)
    it_parses %(foo %q), Call.new("foo".call, "%", "q".call)
    it_parses %(foo %Q), Call.new("foo".call, "%", "Q".path)
    it_parses %(foo %r), Call.new("foo".call, "%", "r".call)
    it_parses %(foo %x), Call.new("foo".call, "%", "x".call)
    it_parses %(foo %w), Call.new("foo".call, "%", "w".call)
    it_parses %(foo %W), Call.new("foo".call, "%", "W".path)

    it_parses %(foo %i()), "foo".call(([] of ASTNode).array_of(Path.global("Symbol")))
    it_parses %(foo %q()), "foo".call("".string)
    it_parses %(foo %Q()), "foo".call("".string)
    it_parses %(foo %r()), "foo".call(regex(""))
    it_parses %(foo %x()), "foo".call(Call.new("`", "".string))
    it_parses %(foo %w()), "foo".call(([] of ASTNode).array_of(Path.global("String")))

    it_parses %(foo % i()), Call.new("foo".call, "%", "i".call)
    it_parses %(foo % q()), Call.new("foo".call, "%", "q".call)
    it_parses %(foo % Q()), Call.new("foo".call, "%", Generic.new("Q".path, [] of ASTNode))
    it_parses %(foo % r()), Call.new("foo".call, "%", "r".call)
    it_parses %(foo % x()), Call.new("foo".call, "%", "x".call)
    it_parses %(foo % w()), Call.new("foo".call, "%", "w".call)
    it_parses %(foo % W()), Call.new("foo".call, "%", Generic.new("W".path, [] of ASTNode))

    it_parses "!1", Not.new(1.int32)
    it_parses "- 1", Call.new(1.int32, "-")
    it_parses "+ 1", Call.new(1.int32, "+")
    it_parses "~ 1", Call.new(1.int32, "~")
    it_parses "1.~", Call.new(1.int32, "~")
    it_parses "1.!", Not.new(1.int32)
    it_parses "1 && 2", And.new(1.int32, 2.int32)
    it_parses "1 || 2", Or.new(1.int32, 2.int32)
    it_parses "&- 1", Call.new(1.int32, "&-")
    it_parses "&+ 1", Call.new(1.int32, "&+")

    it_parses "1 <=> 2", Call.new(1.int32, "<=>", 2.int32)
    it_parses "1 !~ 2", Call.new(1.int32, "!~", 2.int32)

    it_parses "a = 1", Assign.new("a".var, 1.int32)
    it_parses "a = b = 2", Assign.new("a".var, Assign.new("b".var, 2.int32))
    it_parses "a[] = 1", Call.new("a".call, "[]=", 1.int32)
    it_parses "a.[] = 1", Call.new("a".call, "[]=", 1.int32)

    it_parses "a, b = 1, 2", MultiAssign.new(["a".var, "b".var] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "a, b = 1", MultiAssign.new(["a".var, "b".var] of ASTNode, [1.int32] of ASTNode)
    it_parses "_, _ = 1, 2", MultiAssign.new([Underscore.new, Underscore.new] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "a[0], a[1] = 1, 2", MultiAssign.new([Call.new("a".call, "[]", 0.int32), Call.new("a".call, "[]", 1.int32)] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "a[], a[] = 1, 2", MultiAssign.new([Call.new("a".call, "[]"), Call.new("a".call, "[]")] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "a.foo, a.bar = 1, 2", MultiAssign.new([Call.new("a".call, "foo"), Call.new("a".call, "bar")] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "x = 0; a, b = x += 1", [Assign.new("x".var, 0.int32), MultiAssign.new(["a".var, "b".var] of ASTNode, [OpAssign.new("x".var, "+", 1.int32)] of ASTNode)] of ASTNode
    it_parses "a, b = 1, 2 if 3", If.new(3.int32, MultiAssign.new(["a".var, "b".var] of ASTNode, [1.int32, 2.int32] of ASTNode))

    it_parses "*a = 1", MultiAssign.new(["a".var.splat] of ASTNode, [1.int32] of ASTNode)
    it_parses "*a = 1, 2", MultiAssign.new(["a".var.splat] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "*_ = 1, 2", MultiAssign.new([Underscore.new.splat] of ASTNode, [1.int32, 2.int32] of ASTNode)

    it_parses "*a, b = 1", MultiAssign.new(["a".var.splat, "b".var] of ASTNode, [1.int32] of ASTNode)
    it_parses "a, *b = 1", MultiAssign.new(["a".var, "b".var.splat] of ASTNode, [1.int32] of ASTNode)
    it_parses "a, *b = 1, 2", MultiAssign.new(["a".var, "b".var.splat] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "*a, b = 1, 2, 3, 4", MultiAssign.new(["a".var.splat, "b".var] of ASTNode, [1.int32, 2.int32, 3.int32, 4.int32] of ASTNode)
    it_parses "a, b, *c = 1", MultiAssign.new(["a".var, "b".var, "c".var.splat] of ASTNode, [1.int32] of ASTNode)
    it_parses "a, b, *c = 1, 2", MultiAssign.new(["a".var, "b".var, "c".var.splat] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "_, *_, _, _ = 1, 2, 3", MultiAssign.new([Underscore.new, Underscore.new.splat, Underscore.new, Underscore.new] of ASTNode, [1.int32, 2.int32, 3.int32] of ASTNode)

    it_parses "*a.foo, a.bar = 1", MultiAssign.new([Call.new("a".call, "foo").splat, Call.new("a".call, "bar")] of ASTNode, [1.int32] of ASTNode)
    it_parses "a.foo, *a.bar = 1", MultiAssign.new([Call.new("a".call, "foo"), Call.new("a".call, "bar").splat] of ASTNode, [1.int32] of ASTNode)

    it_parses "@a, b = 1, 2", MultiAssign.new(["@a".instance_var, "b".var] of ASTNode, [1.int32, 2.int32] of ASTNode)
    it_parses "@@a, b = 1, 2", MultiAssign.new(["@@a".class_var, "b".var] of ASTNode, [1.int32, 2.int32] of ASTNode)

    it_parses "あ.い, う.え.お = 1, 2", MultiAssign.new([Call.new("あ".call, "い"), Call.new(Call.new("う".call, "え"), "お")] of ASTNode, [1.int32, 2.int32] of ASTNode)

    assert_syntax_error "b? = 1", %(unexpected token: "=")
    assert_syntax_error "b! = 1", %(unexpected token: "=")

    # #16713
    assert_syntax_error "x &(a) = 1", %(unexpected token: "=")
    assert_syntax_error "y &[b] = 2", %(unexpected token: "=")
    assert_syntax_error "z &{c} = 3", %(unexpected token: "=")
    assert_syntax_error "a, B = 1, 2", "can't assign to constant in multiple assignment"

    assert_syntax_error "1 == 2, a = 4"
    assert_syntax_error "x : String, a = 4"
    assert_syntax_error "b, 1 == 2, a = 4"
    assert_syntax_error "a = 1, 2, 3", "Multiple assignment count mismatch"
    assert_syntax_error "a = 1, b = 2", "Multiple assignment count mismatch"

    assert_syntax_error "*a"
    assert_syntax_error "*a if true"
    assert_syntax_error "*a if true = 2"
    assert_syntax_error "*a, 1 = 2"
    assert_syntax_error "*1, a = 2"
    assert_syntax_error "*a, *b = 1", "splat assignment already specified"

    assert_syntax_error "*a, b, c, d = 1, 2", "Multiple assignment count mismatch"
    assert_syntax_error "a, b, *c, d = 1, 2", "Multiple assignment count mismatch"
    assert_syntax_error "*a, b, c, d, e = 1, 2", "Multiple assignment count mismatch"
    assert_syntax_error "a, b, c, d, *e = 1, 2, 3", "Multiple assignment count mismatch"

    assert_syntax_error "a = *1", %(unexpected token: "*")
    assert_syntax_error "a = *1, 2", %(unexpected token: "*")
    assert_syntax_error "a = 1, *2", %(unexpected token: "*")
    assert_syntax_error "a, b = *1", %(unexpected token: "*")
    assert_syntax_error "a, b = *1, 2", %(unexpected token: "*")
    assert_syntax_error "a, b = 1, *2", %(unexpected token: "*")
    assert_syntax_error "a, *b = *1", %(unexpected token: "*")
    assert_syntax_error "a, *b = *1, 2", %(unexpected token: "*")
    assert_syntax_error "a, *b = 1, *2", %(unexpected token: "*")

    # #11442, #12911
    assert_syntax_error "a, b.<="
    assert_syntax_error "*a == 1"
    assert_syntax_error "*a === 1"

    assert_syntax_error "a {}, b = 1"
    assert_syntax_error "a.b {}, c = 1"

    assert_syntax_error "a.b(), c.d = 1"
    assert_syntax_error "a.b, c.d() = 1"

    assert_syntax_error "a() = 1"
    assert_syntax_error "a {} = 1"
    assert_syntax_error "a.b() = 1"
    assert_syntax_error "a.[]() = 1"
    assert_syntax_error "a() += 1"
    assert_syntax_error "a {} += 1"
    assert_syntax_error "a.b() += 1"
    assert_syntax_error "a.[]() += 1"

    assert_syntax_error "a.[] 0 = 1"
    assert_syntax_error "a.[] 0 += 1"
    assert_syntax_error "a b: 0 = 1"

    it_parses "def foo\n1\nend", Def.new("foo", body: 1.int32)
    it_parses "def downto(n)\n1\nend", Def.new("downto", ["n".arg], 1.int32)
    it_parses "def foo ; 1 ; end", Def.new("foo", body: 1.int32)
    it_parses "def foo; end", Def.new("foo")
    it_parses "def foo(var); end", Def.new("foo", ["var".arg])
    it_parses "def foo(\nvar); end", Def.new("foo", ["var".arg])
    it_parses "def foo(\nvar\n); end", Def.new("foo", ["var".arg])
    it_parses "def foo(var1, var2); end", Def.new("foo", ["var1".arg, "var2".arg])
    it_parses "def foo; 1; 2; end", Def.new("foo", body: [1.int32, 2.int32] of ASTNode)
    it_parses "def foo=(value); end", Def.new("foo=", ["value".arg])
    it_parses "def foo(n); foo(n -1); end", Def.new("foo", ["n".arg], "foo".call(Call.new("n".var, "-", 1.int32)))
    it_parses "def type(type); end", Def.new("type", ["type".arg])

    # #4815
    assert_syntax_error "def foo!=; end", %(unexpected token: "!=")
    assert_syntax_error "def foo?=(x); end", %(unexpected token: "?")

    # #5856
    assert_syntax_error "def foo=(a, b); end", "setter method 'foo=' must have exactly one required positional parameter and no block"
    assert_syntax_error "def foo=(a = 1, b = 2); end", "setter method 'foo=' must have exactly one required positional parameter and no block"
    assert_syntax_error "def foo=(*args); end", "setter method 'foo=' must have exactly one required positional parameter and no block"
    assert_syntax_error "def foo=(**kwargs); end", "setter method 'foo=' must have exactly one required positional parameter and no block"
    assert_syntax_error "def foo=(*, a); end", "setter method 'foo=' must have exactly one required positional parameter and no block"
    assert_syntax_error "def foo=(&block); end", "setter method 'foo=' must have exactly one required positional parameter and no block"

    # #10023
    assert_syntax_error "def foo=(x, &); end", "setter method 'foo=' must have exactly one required positional parameter and no block", 1, 5
    assert_syntax_error "def foo=(); end", "setter method 'foo=' must have exactly one required positional parameter and no block", 1, 5
    assert_syntax_error "def foo=(x = 1); end", "setter method 'foo=' must have exactly one required positional parameter and no block", 1, 5
    assert_syntax_error "def []=(); end", "setter method '[]=' must have at least one positional parameter", 1, 5
    assert_syntax_error "def []=(&); end", "setter method '[]=' must have at least one positional parameter", 1, 5
    assert_syntax_error "def []=(*, x); end", "setter method '[]=' must have at least one positional parameter", 1, 5
    assert_syntax_error "def []=(**opts); end", "setter method '[]=' must have at least one positional parameter", 1, 5
    assert_syntax_error "def []=(a, b = 0); end", "setter method '[]=' cannot have default values for positional parameters", 1, 12
    assert_syntax_error "def []=(a = 0, b = 1); end", "setter method '[]=' cannot have default values for positional parameters", 1, 9
    it_parses "def foo=(x); end", Def.new("foo=", ["x".arg])
    it_parses "def []=(b); end", Def.new("[]=", ["b".arg])
    it_parses "def []=(a, b); end", Def.new("[]=", ["a".arg, "b".arg])
    it_parses "def []=(*args); end", Def.new("[]=", ["args".arg], splat_index: 0)
    it_parses "def []=(*args, value); end", Def.new("[]=", ["args".arg, "value".arg], splat_index: 0)
    it_parses "def []=(*args, foo = 1); end", Def.new("[]=", ["args".arg, Arg.new("foo", 1.int32)], splat_index: 0)
    it_parses "def []=(a, *, foo = 1); end", Def.new("[]=", ["a".arg, Arg.new(""), Arg.new("foo", 1.int32)], splat_index: 1)

    # #10397
    describe "multiple parameters and blocks for operators ending in `=`" do
      it_parses "def <=(other, file = 1); end", Def.new("<=", ["other".arg, Arg.new("file", 1.int32)])
      it_parses "def >=(other, file = 1); end", Def.new(">=", ["other".arg, Arg.new("file", 1.int32)])
      it_parses "def ==(other, file = 1); end", Def.new("==", ["other".arg, Arg.new("file", 1.int32)])
      it_parses "def !=(other, file = 1); end", Def.new("!=", ["other".arg, Arg.new("file", 1.int32)])
      it_parses "def []=(other, file); end", Def.new("[]=", ["other".arg, "file".arg])
      it_parses "def ===(other, file = 1); end", Def.new("===", ["other".arg, Arg.new("file", 1.int32)])

      it_parses "def <=(*args, **opts); end", Def.new("<=", ["args".arg], splat_index: 0, double_splat: "opts".arg)
      it_parses "def >=(*args, **opts); end", Def.new(">=", ["args".arg], splat_index: 0, double_splat: "opts".arg)
      it_parses "def ==(*args, **opts); end", Def.new("==", ["args".arg], splat_index: 0, double_splat: "opts".arg)
      it_parses "def !=(*args, **opts); end", Def.new("!=", ["args".arg], splat_index: 0, double_splat: "opts".arg)
      it_parses "def []=(*args, **opts); end", Def.new("[]=", ["args".arg], splat_index: 0, double_splat: "opts".arg)
      it_parses "def ===(*args, **opts); end", Def.new("===", ["args".arg], splat_index: 0, double_splat: "opts".arg)

      it_parses "def <=(*args, **opts, &); end", Def.new("<=", ["args".arg], splat_index: 0, double_splat: "opts".arg, block_arg: Arg.new(""), block_arity: 0)
      it_parses "def >=(*args, **opts, &); end", Def.new(">=", ["args".arg], splat_index: 0, double_splat: "opts".arg, block_arg: Arg.new(""), block_arity: 0)
      it_parses "def ==(*args, **opts, &); end", Def.new("==", ["args".arg], splat_index: 0, double_splat: "opts".arg, block_arg: Arg.new(""), block_arity: 0)
      it_parses "def !=(*args, **opts, &); end", Def.new("!=", ["args".arg], splat_index: 0, double_splat: "opts".arg, block_arg: Arg.new(""), block_arity: 0)
      it_parses "def []=(*args, **opts, &); end", Def.new("[]=", ["args".arg], splat_index: 0, double_splat: "opts".arg, block_arg: Arg.new(""), block_arity: 0)
      it_parses "def ===(*args, **opts, &); end", Def.new("===", ["args".arg], splat_index: 0, double_splat: "opts".arg, block_arg: Arg.new(""), block_arity: 0)
    end

    # #5895, #6042, #5997
    %w(
      begin nil true false yield with abstract
      def macro require case select if unless include
      extend class struct module enum while until return
      next break lib fun alias pointerof sizeof
      instance_sizeof offsetof typeof private protected asm out
      end self in
    ).each do |kw|
      assert_syntax_error "def foo(#{kw}); end", "cannot use '#{kw}' as a parameter name", 1, 9
      assert_syntax_error "def foo(foo #{kw}); end", "cannot use '#{kw}' as a parameter name", 1, 13
      it_parses "def foo(#{kw} foo); end", Def.new("foo", [Arg.new("foo", external_name: kw.to_s)])
      it_parses "def foo(@#{kw}); end", Def.new("foo", [Arg.new("__arg0", external_name: kw.to_s)], Expressions.new([Assign.new("@#{kw}".instance_var, "__arg0".var)] of ASTNode))
      it_parses "def foo(@@#{kw}); end", Def.new("foo", [Arg.new("__arg0", external_name: kw.to_s)], Expressions.new([Assign.new("@@#{kw}".class_var, "__arg0".var)] of ASTNode))
      it_parses "def foo(x @#{kw}); end", Def.new("foo", [Arg.new("__arg0", external_name: "x")], Expressions.new([Assign.new("@#{kw}".instance_var, "__arg0".var)] of ASTNode))
      it_parses "def foo(x @@#{kw}); end", Def.new("foo", [Arg.new("__arg0", external_name: "x")], Expressions.new([Assign.new("@@#{kw}".class_var, "__arg0".var)] of ASTNode))

      assert_syntax_error "foo { |#{kw}| }", "cannot use '#{kw}' as a block parameter name", 1, 8
      assert_syntax_error "foo { |(#{kw})| }", "cannot use '#{kw}' as a block parameter name", 1, 9
    end

    # #10917
    %w(
      bar? bar!
    ).each do |name|
      assert_syntax_warning "def foo(#{name}); end", "invalid parameter name: #{name}"
      assert_syntax_warning "def foo(foo #{name}); end", "invalid parameter name: #{name}"
      it_parses "def foo(#{name} foo); end", Def.new("foo", [Arg.new("foo", external_name: name.to_s)])

      assert_syntax_warning "macro foo(#{name}); end", "invalid parameter name: #{name}"
      assert_syntax_warning "macro foo(foo #{name}); end", "invalid parameter name: #{name}"
      it_parses "macro foo(#{name} foo); end", Macro.new("foo", [Arg.new("foo", external_name: name.to_s)], body: MacroLiteral.new(" "))

      it_parses "foo(#{name})", Call.new(nil, "foo", [name.call] of ASTNode)
      it_parses "foo #{name}", Call.new(nil, "foo", [name.call] of ASTNode)

      assert_syntax_warning "foo { |#{name}| }", "invalid parameter name: #{name}"
      assert_syntax_warning "foo { |foo, (#{name})| }", "invalid parameter name: #{name}"

      assert_syntax_warning "foo do |foo, #{name}|\nend", "invalid parameter name: #{name}"
      assert_syntax_warning "foo do |(#{name})|\nend", "invalid parameter name: #{name}"
    end

    it_parses "def self.foo\n1\nend", Def.new("foo", body: 1.int32, receiver: "self".var)
    it_parses "def self.foo()\n1\nend", Def.new("foo", body: 1.int32, receiver: "self".var)
    it_parses "def self.foo=(x)\n1\nend", Def.new("foo=", ["x".arg], body: 1.int32, receiver: "self".var)
    it_parses "def self.foo= (x)\n1\nend", Def.new("foo=", ["x".arg], body: 1.int32, receiver: "self".var)
    it_parses "def self. foo\n1\nend", Def.new("foo", body: 1.int32, receiver: "self".var)

    assert_syntax_error "def self.\nfoo\nend", "expecting any of these tokens"
    assert_syntax_error "def Foo.\nbar\nend", "expecting any of these tokens"
    assert_syntax_error "def foo.\nbar\nend", "expecting any of these tokens"
    assert_syntax_error "def self. # comment\nfoo\nend", "expecting any of these tokens"
    assert_syntax_error "abstract def self.\nfoo", "expecting any of these tokens"

    it_parses "def Foo.foo\n1\nend", Def.new("foo", body: 1.int32, receiver: "Foo".path)
    it_parses "def Foo::Bar.foo\n1\nend", Def.new("foo", body: 1.int32, receiver: ["Foo", "Bar"].path)

    it_parses "def foo; a; end", Def.new("foo", body: "a".call)
    it_parses "def foo(a); a; end", Def.new("foo", ["a".arg], "a".var)
    it_parses "def foo; a = 1; a; end", Def.new("foo", body: [Assign.new("a".var, 1.int32), "a".var] of ASTNode)
    it_parses "def foo; a = 1; a {}; end", Def.new("foo", body: [Assign.new("a".var, 1.int32), Call.new("a", block: Block.new)] of ASTNode)
    it_parses "def foo; a = 1; x { a }; end", Def.new("foo", body: [Assign.new("a".var, 1.int32), Call.new("x", block: Block.new(body: ["a".var] of ASTNode))] of ASTNode)
    it_parses "def foo; x { |a| a }; end", Def.new("foo", body: [Call.new("x", block: Block.new(["a".var], ["a".var] of ASTNode))] of ASTNode)
    it_parses "def foo; x { |_| 1 }; end", Def.new("foo", body: [Call.new("x", block: Block.new(["_".var], [1.int32] of ASTNode))] of ASTNode)
    it_parses "def foo; x { |a, *b| b }; end", Def.new("foo", body: [Call.new("x", block: Block.new(["a".var, "b".var], ["b".var] of ASTNode, splat_index: 1))] of ASTNode)
    assert_syntax_error "x { |*a, *b| }", "splat block parameter already specified"

    it_parses "def foo(var = 1); end", Def.new("foo", [Arg.new("var", 1.int32)])
    it_parses "def foo(var : Int); end", Def.new("foo", [Arg.new("var", restriction: "Int".path)])
    it_parses "def foo(var : self); end", Def.new("foo", [Arg.new("var", restriction: Self.new)])
    it_parses "def foo(var : self?); end", Def.new("foo", [Arg.new("var", restriction: Crystal::Union.new([Self.new, Path.global("Nil")] of ASTNode))])
    it_parses "def foo(var : self.class); end", Def.new("foo", [Arg.new("var", restriction: Metaclass.new(Self.new))])
    it_parses "def foo(var : self*); end", Def.new("foo", [Arg.new("var", restriction: Self.new.pointer_of)])
    it_parses "def foo(var : Int | Double); end", Def.new("foo", [Arg.new("var", restriction: Crystal::Union.new(["Int".path, "Double".path] of ASTNode))])
    it_parses "def foo(var : (Int | Double)); end", Def.new("foo", [Arg.new("var", restriction: Crystal::Union.parens(Crystal::Union.new(["Int".path, "Double".path] of ASTNode)))])
    it_parses "def foo(var : Int?); end", Def.new("foo", [Arg.new("var", restriction: Crystal::Union.new(["Int".path, "Nil".path(true)] of ASTNode))])
    it_parses "def foo(var : Int*); end", Def.new("foo", [Arg.new("var", restriction: "Int".path.pointer_of)])
    it_parses "def foo(var : Int**); end", Def.new("foo", [Arg.new("var", restriction: "Int".path.pointer_of.pointer_of)])
    it_parses "def foo(var : Int -> Double); end", Def.new("foo", [Arg.new("var", restriction: ProcNotation.new(["Int".path] of ASTNode, "Double".path))])
    it_parses "def foo(var : Int, Float -> Double); end", Def.new("foo", [Arg.new("var", restriction: ProcNotation.new(["Int".path, "Float".path] of ASTNode, "Double".path))])
    it_parses "def foo(var : (Int, Float -> Double)); end", Def.new("foo", [Arg.new("var", restriction: Crystal::Union.parens(ProcNotation.new(["Int".path, "Float".path] of ASTNode, "Double".path)))])
    it_parses "def foo(var : (Int, Float) -> Double); end", Def.new("foo", [Arg.new("var", restriction: ProcNotation.new(["Int".path, "Float".path] of ASTNode, "Double".path))])
    it_parses "def foo(var : () -> Double); end", Def.new("foo", [Arg.new("var", restriction: ProcNotation.new([] of ASTNode, "Double".path))])
    it_parses "x : (A -> B)", TypeDeclaration.new("x".var, declared_type: Crystal::Union.parens(ProcNotation.new(["A".path] of ASTNode, "B".path)))
    it_parses "x : (A -> B).class", TypeDeclaration.new("x".var, declared_type: Metaclass.new(Crystal::Union.parens(ProcNotation.new(["A".path] of ASTNode, "B".path))))
    it_parses "alias T = (A*) -> R", Alias.new("T".path, ProcNotation.new([Generic.new(Path.global("Pointer"), ["A".path] of ASTNode, suffix: :asterisk)] of ASTNode, "R".path))
    it_parses "alias T = (A -> ) ->", Alias.new("T".path, ProcNotation.new([ProcNotation.new(["A".path] of ASTNode)] of ASTNode))
    it_parses "def foo(var : Char[256]); end", Def.new("foo", [Arg.new("var", restriction: "Char".static_array_of(256))])
    it_parses "def foo(var : Char[N]); end", Def.new("foo", [Arg.new("var", restriction: "Char".static_array_of("N".path))])
    it_parses "def foo(var : Int32 = 1); end", Def.new("foo", [Arg.new("var", 1.int32, "Int32".path)])
    it_parses "def foo(var : Int32 -> = 1); end", Def.new("foo", [Arg.new("var", 1.int32, ProcNotation.new(["Int32".path] of ASTNode))])
    it_parses "def foo; yield; end", Def.new("foo", body: Yield.new, block_arity: 0)
    it_parses "def foo; yield 1; end", Def.new("foo", body: Yield.new([1.int32] of ASTNode), block_arity: 1)
    it_parses "def foo; yield 1; yield; end", Def.new("foo", body: [Yield.new([1.int32] of ASTNode), Yield.new] of ASTNode, block_arity: 1)
    it_parses "def foo; yield(1); end", Def.new("foo", body: [Yield.new([1.int32] of ASTNode, has_parentheses: true)] of ASTNode, block_arity: 1)
    it_parses "def foo(a, b = a); end", Def.new("foo", [Arg.new("a"), Arg.new("b", "a".var)])
    it_parses "def foo(&block); end", Def.new("foo", block_arg: Arg.new("block"), block_arity: 0)
    it_parses "def foo(&); end", Def.new("foo", block_arg: Arg.new(""), block_arity: 0)
    it_parses "def foo(&\n); end", Def.new("foo", block_arg: Arg.new(""), block_arity: 0)
    it_parses "def foo(a, &block); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block"), block_arity: 0)
    it_parses "def foo(a, &block : Int -> Double); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: ProcNotation.new(["Int".path] of ASTNode, "Double".path)), block_arity: 1)
    it_parses "def foo(a, &block : ((Int -> Double))); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: Union.parens(Union.parens(ProcNotation.new(["Int".path] of ASTNode, "Double".path)))), block_arity: 1)
    it_parses "def foo(a, & : Int -> Double); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("", restriction: ProcNotation.new(["Int".path] of ASTNode, "Double".path)), block_arity: 1)
    it_parses "def foo(a, &block : Int, Float -> Double); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: ProcNotation.new(["Int".path, "Float".path] of ASTNode, "Double".path)), block_arity: 2)
    it_parses "def foo(a, &block : Int, self -> Double); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: ProcNotation.new(["Int".path, Self.new] of ASTNode, "Double".path)), block_arity: 2)
    it_parses "def foo(a, &block : -> Double); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: ProcNotation.new(nil, "Double".path)), block_arity: 0)
    it_parses "def foo(a, &block : Int -> ); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: ProcNotation.new(["Int".path] of ASTNode)), block_arity: 1)
    it_parses "def foo(a, &block : self -> self); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: ProcNotation.new([Self.new] of ASTNode, Self.new)), block_arity: 1)
    it_parses "def foo(a, &block : Foo); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: Path.new("Foo")), block_arity: 0)
    it_parses "def foo; with a yield; end", Def.new("foo", body: Yield.new(scope: "a".call), block_arity: 1)
    it_parses "def foo; with a yield 1; end", Def.new("foo", body: Yield.new([1.int32] of ASTNode, "a".call), block_arity: 1)
    it_parses "def foo; a = 1; with a yield a; end", Def.new("foo", body: [Assign.new("a".var, 1.int32), Yield.new(["a".var] of ASTNode, "a".var)] of ASTNode, block_arity: 1)
    it_parses "def foo(@var); end", Def.new("foo", [Arg.new("var")], Expressions.new([Assign.new("@var".instance_var, "var".var)] of ASTNode))
    it_parses "def foo(@var); 1; end", Def.new("foo", [Arg.new("var")], [Assign.new("@var".instance_var, "var".var), 1.int32] of ASTNode)
    it_parses "def foo(@var = 1); 1; end", Def.new("foo", [Arg.new("var", 1.int32)], [Assign.new("@var".instance_var, "var".var), 1.int32] of ASTNode)
    it_parses "def foo(@@var); end", Def.new("foo", [Arg.new("var")], Expressions.new([Assign.new("@@var".class_var, "var".var)] of ASTNode))
    it_parses "def foo(@@var); 1; end", Def.new("foo", [Arg.new("var")], [Assign.new("@@var".class_var, "var".var), 1.int32] of ASTNode)
    it_parses "def foo(@@var = 1); 1; end", Def.new("foo", [Arg.new("var", 1.int32)], [Assign.new("@@var".class_var, "var".var), 1.int32] of ASTNode)
    it_parses "def foo(&@block); end", Def.new("foo", body: Expressions.new([Assign.new("@block".instance_var, "block".var)] of ASTNode), block_arg: Arg.new("block"), block_arity: 0)

    # Defs with annotated parameters
    it_parses "def foo(@[Foo] var); end", Def.new("foo", ["var".arg(annotations: ["Foo".ann])])
    it_parses "def foo(@[Foo] outer inner); end", Def.new("foo", ["inner".arg(annotations: ["Foo".ann], external_name: "outer")])
    it_parses "def foo(@[Foo]  var); end", Def.new("foo", ["var".arg(annotations: ["Foo".ann])])
    it_parses "def foo(a, @[Foo] var); end", Def.new("foo", ["a".arg, "var".arg(annotations: ["Foo".ann])])
    it_parses "def foo(a, @[Foo] &block); end", Def.new("foo", ["a".arg], block_arg: "block".arg(annotations: ["Foo".ann]), block_arity: 0)
    it_parses "def foo(@[Foo] @var); end", Def.new("foo", ["var".arg(annotations: ["Foo".ann])], Expressions.new([Assign.new("@var".instance_var, "var".var)] of ASTNode))
    it_parses "def foo(@[Foo] var : Int32); end", Def.new("foo", ["var".arg(restriction: "Int32".path, annotations: ["Foo".ann])])
    it_parses "def foo(@[Foo] @[Bar] var : Int32); end", Def.new("foo", ["var".arg(restriction: "Int32".path, annotations: ["Foo".ann, "Bar".ann])])
    it_parses "def foo(@[Foo] &@block); end", Def.new("foo", body: Expressions.new([Assign.new("@block".instance_var, "block".var)] of ASTNode), block_arg: "block".arg(annotations: ["Foo".ann]), block_arity: 0)
    it_parses "def foo(@[Foo] *args); end", Def.new("foo", args: ["args".arg(annotations: ["Foo".ann])], splat_index: 0)
    it_parses "def foo(@[Foo] **args); end", Def.new("foo", double_splat: "args".arg(annotations: ["Foo".ann]))
    it_parses <<-CRYSTAL, Def.new("foo", ["id".arg(restriction: "Int32".path, annotations: ["Foo".ann]), "name".arg(restriction: "String".path, annotations: ["Bar".ann])])
      def foo(
        @[Foo]
        id : Int32,
        @[Bar] name : String
      ); end
    CRYSTAL

    it_parses "def foo(\n&block\n); end", Def.new("foo", block_arg: Arg.new("block"), block_arity: 0)
    it_parses "def foo(&block :\n Int ->); end", Def.new("foo", block_arg: Arg.new("block", restriction: ProcNotation.new(["Int".path] of ASTNode)), block_arity: 1)
    it_parses "def foo(&block : Int ->\n); end", Def.new("foo", block_arg: Arg.new("block", restriction: ProcNotation.new(["Int".path] of ASTNode)), block_arity: 1)

    it_parses "def foo(a, &block : *Int -> ); end", Def.new("foo", [Arg.new("a")], block_arg: Arg.new("block", restriction: ProcNotation.new(["Int".path.splat] of ASTNode)), block_arity: 1)

    it_parses "def foo(x, *args, y = 2); 1; end", Def.new("foo", args: ["x".arg, "args".arg, Arg.new("y", default_value: 2.int32)], body: 1.int32, splat_index: 1)
    it_parses "def foo(x, *args, y = 2, w, z = 3); 1; end", Def.new("foo", args: ["x".arg, "args".arg, Arg.new("y", default_value: 2.int32), "w".arg, Arg.new("z", default_value: 3.int32)], body: 1.int32, splat_index: 1)
    it_parses "def foo(x, *, y); 1; end", Def.new("foo", args: ["x".arg, "".arg, "y".arg], body: 1.int32, splat_index: 1)
    assert_syntax_error "def foo(x, *); 1; end", "named parameters must follow bare *"
    it_parses "def foo(x, *, y, &); 1; end", Def.new("foo", args: ["x".arg, "".arg, "y".arg], body: 1.int32, splat_index: 1, block_arg: Arg.new(""), block_arity: 0)

    assert_syntax_error "def foo(var = 1 : Int32); end", "the syntax for a parameter with a default value V and type T is `param : T = V`"
    assert_syntax_error "def foo(var = x : Int); end", "the syntax for a parameter with a default value V and type T is `param : T = V`"

    it_parses "def foo(**args)\n1\nend", Def.new("foo", body: 1.int32, double_splat: "args".arg)
    it_parses "def foo(x, **args)\n1\nend", Def.new("foo", body: 1.int32, args: ["x".arg], double_splat: "args".arg)
    it_parses "def foo(x, **args, &block)\n1\nend", Def.new("foo", body: 1.int32, args: ["x".arg], double_splat: "args".arg, block_arg: "block".arg, block_arity: 0)
    it_parses "def foo(**args)\nargs\nend", Def.new("foo", body: "args".var, double_splat: "args".arg)
    it_parses "def foo(x = 1, **args)\n1\nend", Def.new("foo", body: 1.int32, args: [Arg.new("x", default_value: 1.int32)], double_splat: "args".arg)
    it_parses "def foo(**args : Foo)\n1\nend", Def.new("foo", body: 1.int32, double_splat: Arg.new("args", restriction: "Foo".path))
    it_parses "def foo(**args : **Foo)\n1\nend", Def.new("foo", body: 1.int32, double_splat: Arg.new("args", restriction: DoubleSplat.new("Foo".path)))

    assert_syntax_error "def foo(**args, **args2); end", "only block parameter is allowed after double splat"
    assert_syntax_error "def foo(**args, x); end", "only block parameter is allowed after double splat"
    assert_syntax_error "def foo(**args, *x); end", "only block parameter is allowed after double splat"

    it_parses "def foo(x y); y; end", Def.new("foo", args: [Arg.new("y", external_name: "x")], body: "y".var)
    it_parses "def foo(x @var); end", Def.new("foo", [Arg.new("var", external_name: "x")], Expressions.new([Assign.new("@var".instance_var, "var".var)] of ASTNode))
    it_parses "def foo(x @@var); end", Def.new("foo", [Arg.new("var", external_name: "x")], Expressions.new([Assign.new("@@var".class_var, "var".var)] of ASTNode))
    assert_syntax_error "def foo(_ y); y; end"
    assert_syntax_error "def foo(\"\" y); y; end", "external parameter name cannot be empty"

    it_parses %(def foo("bar qux" y); y; end), Def.new("foo", args: [Arg.new("y", external_name: "bar qux")], body: "y".var)

    assert_syntax_error "def foo(x x); 1; end", "when specified, external name must be different than internal name"
    assert_syntax_error "def foo(x @x); 1; end", "when specified, external name must be different than internal name"
    assert_syntax_error "def foo(x @@x); 1; end", "when specified, external name must be different than internal name"

    assert_syntax_error "def foo(*a foo); end"
    assert_syntax_error "def foo(**a foo); end"
    assert_syntax_error "def foo(&a foo); end"

    it_parses "macro foo(**args)\n1\nend", Macro.new("foo", body: MacroLiteral.new("1\n"), double_splat: "args".arg)

    assert_syntax_error "macro foo(\"\" y); end", "external parameter name cannot be empty"

    assert_syntax_error "macro foo(x, *); 1; end", "named parameters must follow bare *"
    assert_syntax_error "macro foo(**x, **y)", "only block parameter is allowed after double splat"
    assert_syntax_error "macro foo(**x, y)", "only block parameter is allowed after double splat"

    it_parses "abstract def foo", Def.new("foo", abstract: true)
    it_parses "abstract def foo; 1", [Def.new("foo", abstract: true), 1.int32]
    it_parses "abstract def foo\n1", [Def.new("foo", abstract: true), 1.int32]
    it_parses "abstract def foo(x)", Def.new("foo", ["x".arg], abstract: true)

    assert_syntax_error "def foo var; end", "parentheses are mandatory for def parameters"
    assert_syntax_error "def foo var\n end", "parentheses are mandatory for def parameters"
    assert_syntax_error "def foo &block ; end", "parentheses are mandatory for def parameters"
    assert_syntax_error "def foo &block : Int -> Double ; end", "parentheses are mandatory for def parameters"
    assert_syntax_error "def foo @var, &block; end", "parentheses are mandatory for def parameters"
    assert_syntax_error "def foo @@var, &block; end", "parentheses are mandatory for def parameters"
    assert_syntax_error "def foo *y; 1; end", "parentheses are mandatory for def parameters"

    it_parses "def foo(x : U) forall U; end", Def.new("foo", args: [Arg.new("x", restriction: "U".path)], free_vars: %w(U))
    it_parses "def foo(x : U) forall T, U; end", Def.new("foo", args: [Arg.new("x", restriction: "U".path)], free_vars: %w(T U))
    it_parses "def foo(x : U) : Int32 forall T, U; end", Def.new("foo", args: [Arg.new("x", restriction: "U".path)], return_type: "Int32".path, free_vars: %w(T U))
    assert_syntax_error "def foo(x : U) forall; end"
    assert_syntax_error "def foo(x : U) forall U,; end"
    assert_syntax_error "def foo(x : U) forall U, U; end", "duplicated free variable name: U"

    it_parses "foo", "foo".call
    it_parses "foo()", "foo".call
    it_parses "foo(1)", "foo".call(1.int32)
    it_parses "foo 1", "foo".call(1.int32)
    it_parses "foo 1\n", "foo".call(1.int32)
    it_parses "foo 1;", "foo".call(1.int32)
    it_parses "foo 1, 2", "foo".call(1.int32, 2.int32)
    it_parses "foo (1 + 2), 3", "foo".call(Expressions.new([Call.new(1.int32, "+", 2.int32)] of ASTNode), 3.int32)
    it_parses "foo(1 + 2)", "foo".call(Call.new(1.int32, "+", 2.int32))
    it_parses "foo -1.0, -2.0", "foo".call(-1.float64, -2.float64)
    it_parses "foo(\n1)", "foo".call(1.int32)
    it_parses "::foo", Call.new("foo", [] of ASTNode, nil, nil, nil, true)

    ["", "()"].each do |suffix|
      it_parses "foo = 1; ::foo#{suffix}", [
        Assign.new("foo".var, 1.int32),
        Call.new("foo", global: true),
      ]
    end

    it_parses "foo = 1; ::foo /bar/", [
      Assign.new("foo".var, 1.int32),
      Call.new("foo", regex("bar"), global: true),
    ]
    it_parses "foo = 1; ::foo /bar/i", [
      Assign.new("foo".var, 1.int32),
      Call.new("foo", regex("bar", Regex::CompileOptions::IGNORE_CASE), global: true),
    ]

    [" / ", "/", "/ "].each do |separator|
      it_parses "foo = 1; ::foo#{separator}bar", [
        Assign.new("foo".var, 1.int32),
        Call.new(Call.new("foo", global: true), "/", "bar".call),
      ]
    end

    ["+", "-"].each do |operator|
      [" #{operator} ", operator, "#{operator} "].each do |separator|
        it_parses "foo = 1; ::foo#{separator}bar", [
          Assign.new("foo".var, 1.int32),
          Call.new(Call.new("foo", global: true), operator, "bar".call),
        ]
      end

      it_parses "foo = 1; ::foo #{operator}bar", [
        Assign.new("foo".var, 1.int32),
        Call.new("foo", [Call.new("bar".call, operator)] of ASTNode, global: true),
      ]
    end

    it_parses "foo + 1", Call.new("foo".call, "+", 1.int32)
    it_parses "foo +1", Call.new("foo", 1.int32)
    it_parses "foo +1.0", Call.new("foo", 1.float64)
    it_parses "foo +1_i64", Call.new("foo", 1.int64)
    it_parses "foo = 1; foo +1", [Assign.new("foo".var, 1.int32), Call.new("foo".var, "+", 1.int32)]
    it_parses "foo = 1; foo(+1)", [Assign.new("foo".var, 1.int32), Call.new("foo", 1.int32)]
    it_parses "foo = 1; foo -1", [Assign.new("foo".var, 1.int32), Call.new("foo".var, "-", 1.int32)]
    it_parses "foo = 1; foo(-1)", [Assign.new("foo".var, 1.int32), Call.new("foo", -1.int32)]
    it_parses "foo = 1; b = 2; foo -b", [Assign.new("foo".var, 1.int32), Assign.new("b".var, 2.int32), Call.new("foo".var, "-", "b".var)]
    it_parses "foo = 1; b = 2; foo +b", [Assign.new("foo".var, 1.int32), Assign.new("b".var, 2.int32), Call.new("foo".var, "+", "b".var)]
    it_parses "foo = 1; foo a: 1", Expressions.new([Assign.new("foo".var, 1.int32), Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)])] of ASTNode)
    it_parses "foo = 1; foo {}", Expressions.new([Assign.new("foo".var, 1.int32), Call.new("foo", block: Block.new)] of ASTNode)
    it_parses "foo = 1; foo &x", Expressions.new([Assign.new("foo".var, 1.int32), Call.new("foo", block_arg: "x".call)] of ASTNode)
    it_parses "def foo(x)\n x\nend; foo = 1; b = 2; foo -b", [Def.new("foo", ["x".arg], "x".var), Assign.new("foo".var, 1.int32), Assign.new("b".var, 2.int32), Call.new("foo".var, "-", "b".var)]
    it_parses "def foo(x)\n x\nend; foo = 1; b = 2; foo +b", [Def.new("foo", ["x".arg], "x".var), Assign.new("foo".var, 1.int32), Assign.new("b".var, 2.int32), Call.new("foo".var, "+", "b".var)]

    it_parses "foo(&block)", Call.new("foo", block_arg: "block".call)
    it_parses "foo &block", Call.new("foo", block_arg: "block".call)
    it_parses "a.foo &block", Call.new("a".call, "foo", block_arg: "block".call)
    it_parses "a.foo(&block)", Call.new("a".call, "foo", block_arg: "block".call)

    it_parses "foo(&.block)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "block")))
    it_parses "foo &.block", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "block")))
    it_parses "foo &./(1)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "/", 1.int32)))
    it_parses "foo &.%(1)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "%", 1.int32)))
    it_parses "foo &.block(1)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "block", 1.int32)))
    it_parses "foo &.+(2)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "+", 2.int32)))
    it_parses "foo &.bar.baz", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Call.new(Var.new("__arg0"), "bar"), "baz")))
    it_parses "foo(&.bar.baz)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Call.new(Var.new("__arg0"), "bar"), "baz")))
    it_parses "foo &.block[]", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Call.new(Var.new("__arg0"), "block"), "[]")))
    it_parses "foo &.block[0]", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Call.new(Var.new("__arg0"), "block"), "[]", 0.int32)))
    it_parses "foo &.block=(0)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "block=", 0.int32)))
    it_parses "foo &.block = (0)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "block=", Expressions.new([0.int32] of ASTNode).tap(&.keyword = :paren)))) # 16875
    it_parses "foo &.block = 0", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "block=", 0.int32)))
    it_parses "foo &.block[] = 1", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Call.new(Var.new("__arg0"), "block"), "[]=", 1.int32)))
    it_parses "foo &.block[0] = 1", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Call.new(Var.new("__arg0"), "block"), "[]=", 0.int32, 1.int32)))
    it_parses "foo &.[]", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "[]")))
    it_parses "foo &.[0]", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "[]", 0.int32)))
    it_parses "foo &.[] = 1", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "[]=", 1.int32)))
    it_parses "foo &.[0] = 1", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "[]=", 0.int32, 1.int32)))
    it_parses "foo(&.is_a?(T))", Call.new("foo", block: Block.new([Var.new("__arg0")], IsA.new(Var.new("__arg0"), "T".path)))
    it_parses "foo(&.!)", Call.new("foo", block: Block.new([Var.new("__arg0")], Not.new(Var.new("__arg0"))))
    it_parses "foo(&.responds_to?(:foo))", Call.new("foo", block: Block.new([Var.new("__arg0")], RespondsTo.new(Var.new("__arg0"), "foo")))
    it_parses "foo &.each {\n}", Call.new("foo", block: Block.new(["__arg0".var], Call.new("__arg0".var, "each", block: Block.new)))
    it_parses "foo &.each do\nend", Call.new("foo", block: Block.new(["__arg0".var], Call.new("__arg0".var, "each", block: Block.new)))
    it_parses "foo &.@bar", Call.new("foo", block: Block.new(["__arg0".var], ReadInstanceVar.new("__arg0".var, "@bar")))
    it_parses "foo &.@bar.baz", Call.new("foo", block: Block.new(["__arg0".var], Call.new(ReadInstanceVar.new("__arg0".var, "@bar"), "baz")))
    it_parses "foo(&.@bar.baz)", Call.new("foo", block: Block.new(["__arg0".var], Call.new(ReadInstanceVar.new("__arg0".var, "@bar"), "baz")))
    it_parses "foo &.@bar[baz]", Call.new("foo", block: Block.new(["__arg0".var], Call.new(ReadInstanceVar.new("__arg0".var, "@bar"), "[]", Call.new("baz"))))
    it_parses "foo &.@bar.@baz", Call.new("foo", block: Block.new(["__arg0".var], ReadInstanceVar.new(ReadInstanceVar.new("__arg0".var, "@bar"), "@baz")))

    it_parses "foo(&.as(T))", Call.new("foo", block: Block.new([Var.new("__arg0")], Cast.new(Var.new("__arg0"), "T".path)))
    it_parses "foo(&.as(T).bar)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Cast.new(Var.new("__arg0"), "T".path), "bar")))
    it_parses "foo &.as(T)", Call.new("foo", block: Block.new([Var.new("__arg0")], Cast.new(Var.new("__arg0"), "T".path)))
    it_parses "foo &.as(T).bar", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Cast.new(Var.new("__arg0"), "T".path), "bar")))

    it_parses "foo(&.as?(T))", Call.new("foo", block: Block.new([Var.new("__arg0")], NilableCast.new(Var.new("__arg0"), "T".path)))
    it_parses "foo(&.as?(T).bar)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(NilableCast.new(Var.new("__arg0"), "T".path), "bar")))
    it_parses "foo &.as?(T)", Call.new("foo", block: Block.new([Var.new("__arg0")], NilableCast.new(Var.new("__arg0"), "T".path)))
    it_parses "foo &.as?(T).bar", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(NilableCast.new(Var.new("__arg0"), "T".path), "bar")))
    it_parses "foo(\n  &.block\n)", Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "block")))

    it_parses "foo(&.bar)/2", Call.new(Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "bar"))), "/", 2.int32)
    it_parses "foo do end/2", Call.new(Call.new("foo", block: Block.new(body: Nop.new)), "/", 2.int32)
    it_parses "foo { }/2", Call.new(Call.new("foo", block: Block.new(body: Nop.new)), "/", 2.int32)
    it_parses "foo(&.bar)/ 2", Call.new(Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "bar"))), "/", 2.int32)
    it_parses "foo do end/ 2", Call.new(Call.new("foo", block: Block.new(body: Nop.new)), "/", 2.int32)
    it_parses "foo { }/ 2", Call.new(Call.new("foo", block: Block.new(body: Nop.new)), "/", 2.int32)

    it_parses "foo.[0]", Call.new("foo".call, "[]", 0.int32)
    it_parses "foo.[0] = 1", Call.new("foo".call, "[]=", [0.int32, 1.int32] of ASTNode)

    it_parses "foo(a: 1, b: 2)", Call.new("foo", named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)])
    it_parses "foo(1, a: 1, b: 2)", Call.new("foo", [1.int32] of ASTNode, named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)])
    it_parses "foo a: 1, b: 2", Call.new("foo", named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)])
    it_parses "foo 1, a: 1, b: 2", Call.new("foo", [1.int32] of ASTNode, named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)])
    it_parses "foo 1, a: 1, b: 2\n1", [Call.new("foo", [1.int32] of ASTNode, named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)]), 1.int32]
    it_parses "foo(a: 1\n)", Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)])
    it_parses "foo(\na: 1,\n)", Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)])

    assert_syntax_error "foo(\"\": 1)", "named argument cannot have an empty name"

    it_parses %(foo("foo bar": 1, "baz": 2)), Call.new("foo", named_args: [NamedArgument.new("foo bar", 1.int32), NamedArgument.new("baz", 2.int32)])
    it_parses %(foo "foo bar": 1, "baz": 2), Call.new("foo", named_args: [NamedArgument.new("foo bar", 1.int32), NamedArgument.new("baz", 2.int32)])

    it_parses %(foo(Foo: 1, Bar: 2)), Call.new("foo", named_args: [NamedArgument.new("Foo", 1.int32), NamedArgument.new("Bar", 2.int32)])

    it_parses "x.foo(a: 1, b: 2)", Call.new("x".call, "foo", named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)])
    it_parses "x.foo a: 1, b: 2 ", Call.new("x".call, "foo", named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)])

    it_parses "x[a: 1, b: 2]", Call.new("x".call, "[]", named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)])
    it_parses "x[a: 1, b: 2,]", Call.new("x".call, "[]", named_args: [NamedArgument.new("a", 1.int32), NamedArgument.new("b", 2.int32)])
    it_parses "x[{1}]", Call.new("x".call, "[]", TupleLiteral.new([1.int32] of ASTNode))
    it_parses "x[+ 1]", Call.new("x".call, "[]", Call.new(1.int32, "+"))

    it_parses "foo(a: 1, &block)", Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)], block_arg: "block".call)
    it_parses "foo a: 1, &block", Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)], block_arg: "block".call)
    it_parses "foo a: b(1) do\nend", Call.new("foo", named_args: [NamedArgument.new("a", Call.new("b", 1.int32))], block: Block.new)

    it_parses "Foo.bar x.y do\nend", Call.new("Foo".path, "bar", args: [Call.new("x".call, "y")] of ASTNode, block: Block.new)

    it_parses "x = 1; foo x do\nend", [Assign.new("x".var, 1.int32), Call.new("foo", ["x".var] of ASTNode, Block.new)]
    it_parses "x = 1; foo x { }", [Assign.new("x".var, 1.int32), Call.new("foo", [Call.new("x", block: Block.new)] of ASTNode)]
    it_parses "x = 1; foo x {\n}", [Assign.new("x".var, 1.int32), Call.new("foo", [Call.new("x", block: Block.new)] of ASTNode)]
    it_parses "foo x do\nend", Call.new("foo", ["x".call] of ASTNode, Block.new)
    it_parses "foo x, y do\nend", Call.new("foo", ["x".call, "y".call] of ASTNode, Block.new)
    it_parses "foo(bar do\nend)", Call.new("foo", [Call.new("bar", [] of ASTNode, Block.new)] of ASTNode)
    it_parses "foo(bar { })", Call.new("foo", [Call.new("bar", [] of ASTNode, Block.new)] of ASTNode)
    it_parses "(bar do\nend)", Expressions.new([Call.new("bar", [] of ASTNode, Block.new)] of ASTNode)
    it_parses "(bar do\nend)", Expressions.new([Call.new("bar", [] of ASTNode, Block.new)] of ASTNode)
    it_parses "(foo bar do\nend)", Expressions.new([Call.new("foo", ["bar".call] of ASTNode, Block.new)] of ASTNode)
    it_parses "(baz; bar do\nend)", Expressions.new(["baz".call, Call.new("bar", [] of ASTNode, Block.new)] of ASTNode)
    it_parses "(bar {})", Expressions.new([Call.new("bar", [] of ASTNode, Block.new)] of ASTNode)
    it_parses "(a;\nb)", Expressions.new([Call.new("a"), Call.new("b")] of ASTNode)
    it_parses "1.x; foo do\nend", [Call.new(1.int32, "x"), Call.new("foo", block: Block.new)] of ASTNode
    it_parses "x = 1; foo.bar x do\nend", [Assign.new("x".var, 1.int32), Call.new("foo".call, "bar", ["x".var] of ASTNode, Block.new)]

    describe "block associativity" do
      describe "surprise one: binds to second-to-the-right (#15303)" do
        it_parses "a b c d e do; end", Call.new("a", Call.new("b", Call.new("c", Call.new("d", Call.new("e"), block: Block.new))))
        it_parses "a b c d e {}", Call.new("a", Call.new("b", Call.new("c", Call.new("d", Call.new("e", block: Block.new)))))
      end

      describe "surprise two: block chains bind right-to-left starting from second-to-the-right (#15303)" do
        it_parses "a b c d e do 1 end do 2 end { 3 } do 4 end", Call.new("a",
          Call.new("b",
            Call.new("c",
              Call.new("d",
                Call.new("e"),
                block: Block.new(body: 1.int32)
              ),
              block: Block.new(body: 2.int32)
            ),
            block: Block.new(body: 3.int32)
          ),
          block: Block.new(body: 4.int32))
        it_parses "a b c d e { 1 } { 2 } do 3 end { 4 }", Call.new("a",
          Call.new("b",
            Call.new("c",
              Call.new("d",
                Call.new("e",
                  block: Block.new(body: 1.int32)
                ),
                block: Block.new(body: 2.int32)
              ),
              block: Block.new(body: 3.int32)
            ),
            block: Block.new(body: 4.int32))
        )
      end

      describe "surprise three: arguments affect block binding (#15303)" do
        it_parses "a b c d e 1, 2 do; end", Call.new("a", Call.new("b", Call.new("c", Call.new("d", Call.new("e", 1.int32, 2.int32, block: Block.new)))))
        it_parses "a b c d e 1, 2 {}", Call.new("a", Call.new("b", Call.new("c", Call.new("d", Call.new("e", 1.int32, 2.int32, block: Block.new)))))
      end

      describe "surprise four: parentheses affect block binding (#15303)" do
        it_parses "a 1, (2), b do end", Call.new("a", 1.int32, Expressions.new([2.int32] of ASTNode), Call.new("b", block: Block.new))
        it_parses "a 1, (2), b {}", Call.new("a", 1.int32, Expressions.new([2.int32] of ASTNode), Call.new("b", block: Block.new))
      end
    end

    it_parses "foo do\n//\nend", Call.new("foo", [] of ASTNode, Block.new(body: regex("")))
    it_parses "foo x do\n//\nend", Call.new("foo", ["x".call] of ASTNode, Block.new(body: regex("")))
    it_parses "foo(x) do\n//\nend", Call.new("foo", ["x".call] of ASTNode, Block.new(body: regex("")))

    it_parses "foo !false", Call.new("foo", [Not.new(false.bool)] of ASTNode)
    it_parses "!a && b", And.new(Not.new("a".call), "b".call)

    it_parses "foo.bar.baz", Call.new(Call.new("foo".call, "bar"), "baz")
    it_parses "f.x Foo.new", Call.new("f".call, "x", [Call.new("Foo".path, "new")] of ASTNode)
    it_parses "f.x = Foo.new", Call.new("f".call, "x=", [Call.new("Foo".path, "new")] of ASTNode)
    it_parses "f.x = - 1", Call.new("f".call, "x=", [Call.new(1.int32, "-")] of ASTNode)

    describe "abbreviated assignment" do
      it_parses "f.x += 2", OpAssign.new(Call.new("f".call, "x"), "+", 2.int32)
      it_parses "f.x -= 2", OpAssign.new(Call.new("f".call, "x"), "-", 2.int32)
      it_parses "f.x *= 2", OpAssign.new(Call.new("f".call, "x"), "*", 2.int32)
      it_parses "f.x /= 2", OpAssign.new(Call.new("f".call, "x"), "/", 2.int32)
      it_parses "f.x //= 2", OpAssign.new(Call.new("f".call, "x"), "//", 2.int32)
      it_parses "f.x %= 2", OpAssign.new(Call.new("f".call, "x"), "%", 2.int32)
      it_parses "f.x |= 2", OpAssign.new(Call.new("f".call, "x"), "|", 2.int32)
      it_parses "f.x &= 2", OpAssign.new(Call.new("f".call, "x"), "&", 2.int32)
      it_parses "f.x ^= 2", OpAssign.new(Call.new("f".call, "x"), "^", 2.int32)
      it_parses "f.x **= 2", OpAssign.new(Call.new("f".call, "x"), "**", 2.int32)
      it_parses "f.x <<= 2", OpAssign.new(Call.new("f".call, "x"), "<<", 2.int32)
      it_parses "f.x >>= 2", OpAssign.new(Call.new("f".call, "x"), ">>", 2.int32)
      it_parses "f.x &+= 2", OpAssign.new(Call.new("f".call, "x"), "&+", 2.int32)
      it_parses "f.x &-= 2", OpAssign.new(Call.new("f".call, "x"), "&-", 2.int32)
      it_parses "f.x &*= 2", OpAssign.new(Call.new("f".call, "x"), "&*", 2.int32)
    end

    ["/", "<", "<=", "==", "!=", "=~", "!~", ">", ">=", "+", "-", "*", "/", "~", "%", "&", "|", "^", "**", "==="].each do |op|
      it_parses "def #{op}; end;", Def.new(op)
      it_parses "def #{op}(); end;", Def.new(op)
      it_parses "def self.#{op}; end;", Def.new(op, receiver: "self".var)
      it_parses "def self.#{op}(); end;", Def.new(op, receiver: "self".var)
    end

    ["<<", "<", "<=", "==", ">>", ">", ">=", "+", "-", "*", "/", "//", "%", "|", "&", "^", "**", "===", "=~", "!~", "&+", "&-", "&*", "&**"].each do |op|
      it_parses "1 #{op} 2", Call.new(1.int32, op, 2.int32)
      it_parses "n #{op} 2", Call.new("n".call, op, 2.int32)
      it_parses "foo(n #{op} 2)", Call.new("foo", Call.new("n".call, op, 2.int32))
      it_parses "foo(0, n #{op} 2)", Call.new("foo", 0.int32, Call.new("n".call, op, 2.int32))
      it_parses "foo(a: n #{op} 2)", Call.new("foo", [] of ASTNode, named_args: [NamedArgument.new("a", Call.new("n".call, op, 2.int32))])
      it_parses "foo(z: 0, a: n #{op} 2)", Call.new("foo", [] of ASTNode, named_args: [NamedArgument.new("z", 0.int32), NamedArgument.new("a", Call.new("n".call, op, 2.int32))])
      it_parses "def #{op}(); end", Def.new(op)

      it_parses "foo = 1; ->foo.#{op}(Int32)", [Assign.new("foo".var, 1.int32), ProcPointer.new("foo".var, op, ["Int32".path] of ASTNode)]
      it_parses "->Foo.#{op}(Int32)", ProcPointer.new("Foo".path, op, ["Int32".path] of ASTNode)
    end

    ["[]", "[]="].each do |op|
      it_parses "foo = 1; ->foo.#{op}(Int32)", [Assign.new("foo".var, 1.int32), ProcPointer.new("foo".var, op, ["Int32".path] of ASTNode)]
      it_parses "->Foo.#{op}(Int32)", ProcPointer.new("Foo".path, op, ["Int32".path] of ASTNode)
    end

    ["bar", "+", "-", "*", "/", "<", "<=", "==", ">", ">=", "%", "|", "&", "^", "**", "===", "=~", "!=", "[]=", "!~"].each do |name|
      it_parses "foo.#{name}", Call.new("foo".call, name)
      it_parses "foo.#{name} 1, 2", Call.new("foo".call, name, 1.int32, 2.int32)
      it_parses "foo.#{name}(1, 2)", Call.new("foo".call, name, 1.int32, 2.int32)
      it_parses "foo.#{name}(1, 2) { 3 }", Call.new("foo".call, name, args: [1.int32, 2.int32] of ASTNode, block: Block.new(body: 3.int32))
      it_parses "foo.#{name} do end", Call.new("foo".call, name, block: Block.new)
    end

    ["+", "-", "*", "/", "//", "%", "|", "&", "^", "**", "<<", ">>", "&+", "&-", "&*"].each do |op|
      it_parses "a = 1; a #{op}= 1", [Assign.new("a".var, 1.int32), OpAssign.new("a".var, op, 1.int32)]
      it_parses "a = 1; a #{op}=\n1", [Assign.new("a".var, 1.int32), OpAssign.new("a".var, op, 1.int32)]
      it_parses "a.b #{op}=\n1", OpAssign.new(Call.new("a".call, "b"), op, 1.int32)
    end

    it_parses "a = 1; a &&= 1", [Assign.new("a".var, 1.int32), OpAssign.new("a".var, "&&", 1.int32)]
    it_parses "a = 1; a ||= 1", [Assign.new("a".var, 1.int32), OpAssign.new("a".var, "||", 1.int32)]

    it_parses "a = 1; a[2] &&= 3", [Assign.new("a".var, 1.int32), OpAssign.new(Call.new("a".var, "[]", 2.int32), "&&", 3.int32)]
    it_parses "a = 1; a[2] ||= 3", [Assign.new("a".var, 1.int32), OpAssign.new(Call.new("a".var, "[]", 2.int32), "||", 3.int32)]

    it_parses "if foo; 1; end", If.new("foo".call, 1.int32)
    it_parses "if foo\n1\nend", If.new("foo".call, 1.int32)
    it_parses "if foo; 1; else; 2; end", If.new("foo".call, 1.int32, 2.int32)
    it_parses "if foo\n1\nelse\n2\nend", If.new("foo".call, 1.int32, 2.int32)
    it_parses "if foo; 1; elsif bar; 2; else 3; end", If.new("foo".call, 1.int32, If.new("bar".call, 2.int32, 3.int32))

    it_parses "include Foo", Include.new("Foo".path)
    it_parses "include Foo\nif true; end", [Include.new("Foo".path), If.new(true.bool)]
    it_parses "extend Foo", Extend.new("Foo".path)
    it_parses "extend Foo\nif true; end", [Extend.new("Foo".path), If.new(true.bool)]
    it_parses "extend self", Extend.new(Self.new)

    it_parses "unless foo; 1; end", Unless.new("foo".call, 1.int32)
    it_parses "unless foo; 1; else; 2; end", Unless.new("foo".call, 1.int32, 2.int32)

    it_parses "class Foo; end", ClassDef.new("Foo".path)
    it_parses "class Foo\nend", ClassDef.new("Foo".path)
    it_parses "class Foo\ndef foo; end; end", ClassDef.new("Foo".path, [Def.new("foo")] of ASTNode)
    it_parses "class Foo < Bar; end", ClassDef.new("Foo".path, superclass: "Bar".path)
    it_parses "class Foo(T); end", ClassDef.new("Foo".path, type_vars: ["T"])
    it_parses "class Foo(T1); end", ClassDef.new("Foo".path, type_vars: ["T1"])
    it_parses "class Foo(Type); end", ClassDef.new("Foo".path, type_vars: ["Type"])
    it_parses "abstract class Foo; end", ClassDef.new("Foo".path, abstract: true)
    it_parses "abstract struct Foo; end", ClassDef.new("Foo".path, abstract: true, struct: true)
    assert_syntax_error "class Foo(); end", "must specify at least one type var"

    it_parses "class Foo < self; end", ClassDef.new("Foo".path, superclass: Self.new)

    it_parses "module Foo(*T); end", ModuleDef.new("Foo".path, type_vars: ["T"], splat_index: 0)
    it_parses "class Foo(*T); end", ClassDef.new("Foo".path, type_vars: ["T"], splat_index: 0)
    it_parses "class Foo(T, *U); end", ClassDef.new("Foo".path, type_vars: ["T", "U"], splat_index: 1)
    assert_syntax_error "class Foo(*T, *U); end", "splat type parameter already specified"

    it_parses "x : Foo(A, *B, C)", TypeDeclaration.new("x".var, Generic.new("Foo".path, ["A".path, "B".path.splat, "C".path] of ASTNode))
    it_parses "x : *T -> R", TypeDeclaration.new("x".var, ProcNotation.new(["T".path.splat] of ASTNode, "R".path))
    it_parses "def foo(x : *T -> R); end", Def.new("foo", args: [Arg.new("x", restriction: ProcNotation.new(["T".path.splat] of ASTNode, "R".path))])

    it_parses "foo result : Int32; result", Expressions.new([
      Call.new("foo", TypeDeclaration.new("result".var, "Int32".path)),
      Call.new("result"),
    ] of ASTNode)

    it_parses "foo(x: result : Int32); result", Expressions.new([
      Call.new("foo", named_args: [NamedArgument.new("x", TypeDeclaration.new("result".var, "Int32".path))]),
      Call.new("result"),
    ] of ASTNode)

    it_parses "foo(
        begin
          result : Int32 = 1
          result
        end
      )", Call.new("foo", Expressions.new([
      TypeDeclaration.new("result".var, "Int32".path, 1.int32),
      "result".var,
    ] of ASTNode))

    it_parses "foo(x:
        begin
          result : Int32 = 1
          result
        end
      )", Call.new("foo", named_args: [NamedArgument.new("x", Expressions.new([
      TypeDeclaration.new("result".var, "Int32".path, 1.int32),
      "result".var,
    ] of ASTNode))])

    it_parses "struct Foo; end", ClassDef.new("Foo".path, struct: true)

    it_parses "Foo()", Generic.new("Foo".path, [] of ASTNode)
    it_parses "Foo(T)", Generic.new("Foo".path, ["T".path] of ASTNode)
    it_parses "Foo(T | U)", Generic.new("Foo".path, [Crystal::Union.new(["T".path, "U".path] of ASTNode)] of ASTNode)
    it_parses "Foo(Bar(T | U))", Generic.new("Foo".path, [Generic.new("Bar".path, [Crystal::Union.new(["T".path, "U".path] of ASTNode)] of ASTNode)] of ASTNode)
    it_parses "Foo(Bar())", Generic.new("Foo".path, [Generic.new("Bar".path, [] of ASTNode)] of ASTNode)
    it_parses "Foo(T?)", Generic.new("Foo".path, [Crystal::Union.new(["T".path, Path.global("Nil")] of ASTNode)] of ASTNode)
    it_parses "Foo(1)", Generic.new("Foo".path, [1.int32] of ASTNode)
    it_parses "Foo(T, 1)", Generic.new("Foo".path, ["T".path, 1.int32] of ASTNode)
    it_parses "Foo(T, U, 1)", Generic.new("Foo".path, ["T".path, "U".path, 1.int32] of ASTNode)
    it_parses "Foo(T, 1, U)", Generic.new("Foo".path, ["T".path, 1.int32, "U".path] of ASTNode)
    it_parses "Foo(typeof(1))", Generic.new("Foo".path, [TypeOf.new([1.int32] of ASTNode)] of ASTNode)
    it_parses "Foo(typeof(1), typeof(2))", Generic.new("Foo".path, [TypeOf.new([1.int32] of ASTNode), TypeOf.new([2.int32] of ASTNode)] of ASTNode)
    it_parses "Foo({X, Y})", Generic.new("Foo".path, [Generic.new(Path.global("Tuple"), ["X".path, "Y".path] of ASTNode)] of ASTNode)
    it_parses "Foo({X, Y,})", Generic.new("Foo".path, [Generic.new(Path.global("Tuple"), ["X".path, "Y".path] of ASTNode)] of ASTNode)
    it_parses "Foo({*X, *{Y}})", Generic.new("Foo".path, [Generic.new(Path.global("Tuple"), ["X".path.splat, Generic.new(Path.global("Tuple"), ["Y".path] of ASTNode).splat] of ASTNode)] of ASTNode)
    it_parses "Foo({->})", Generic.new("Foo".path, [Generic.new(Path.global("Tuple"), [ProcNotation.new] of ASTNode)] of ASTNode)
    it_parses "Foo({String, ->})", Generic.new("Foo".path, [Generic.new(Path.global("Tuple"), ["String".path, ProcNotation.new] of ASTNode)] of ASTNode)
    it_parses "Foo({String, ->, ->})", Generic.new("Foo".path, [Generic.new(Path.global("Tuple"), ["String".path, ProcNotation.new, ProcNotation.new] of ASTNode)] of ASTNode)
    it_parses "[] of {String, ->}", ArrayLiteral.new([] of ASTNode, Generic.new(Path.global("Tuple"), ["String".path, ProcNotation.new] of ASTNode))
    it_parses "x([] of Foo, Bar.new)", Call.new("x", ArrayLiteral.new([] of ASTNode, "Foo".path), Call.new("Bar".path, "new"))

    context "calls with blocks within index operator (#12818)" do
      it_parses "foo[bar { 1 }]", Call.new("foo".call, "[]", Call.new("bar", block: Block.new(body: 1.int32)))
      it_parses "foo.[bar { 1 }]", Call.new("foo".call, "[]", Call.new("bar", block: Block.new(body: 1.int32)))
      it_parses "foo.[](bar { 1 })", Call.new("foo".call, "[]", Call.new("bar", block: Block.new(body: 1.int32)))
      it_parses "foo[bar do; 1; end]", Call.new("foo".call, "[]", Call.new("bar", block: Block.new(body: 1.int32)))
      it_parses "foo.[bar do; 1; end]", Call.new("foo".call, "[]", Call.new("bar", block: Block.new(body: 1.int32)))
      it_parses "foo.[](bar do; 1; end)", Call.new("foo".call, "[]", Call.new("bar", block: Block.new(body: 1.int32)))
    end

    it_parses "Foo(x: U)", Generic.new("Foo".path, [] of ASTNode, named_args: [NamedArgument.new("x", "U".path)])
    it_parses "Foo(x: U, y: V)", Generic.new("Foo".path, [] of ASTNode, named_args: [NamedArgument.new("x", "U".path), NamedArgument.new("y", "V".path)])
    it_parses "Foo(X: U, Y: V)", Generic.new("Foo".path, [] of ASTNode, named_args: [NamedArgument.new("X", "U".path), NamedArgument.new("Y", "V".path)])
    assert_syntax_error "Foo(T, x: U)"
    assert_syntax_error "Foo(x: T y: U)"
    assert_syntax_error "Foo(\"\": T)", "named argument cannot have an empty name"

    it_parses %(Foo("foo bar": U)), Generic.new("Foo".path, [] of ASTNode, named_args: [NamedArgument.new("foo bar", "U".path)])
    it_parses %(Foo("foo": U, "bar": V)), Generic.new("Foo".path, [] of ASTNode, named_args: [NamedArgument.new("foo", "U".path), NamedArgument.new("bar", "V".path)])

    it_parses "Foo({x: X})", Generic.new("Foo".path, [Generic.new(Path.global("NamedTuple"), [] of ASTNode, named_args: [NamedArgument.new("x", "X".path)])] of ASTNode)
    it_parses "Foo({x: X, y: Y})", Generic.new("Foo".path, [Generic.new(Path.global("NamedTuple"), [] of ASTNode, named_args: [NamedArgument.new("x", "X".path), NamedArgument.new("y", "Y".path)])] of ASTNode)
    it_parses "Foo({X: X, Y: Y})", Generic.new("Foo".path, [Generic.new(Path.global("NamedTuple"), [] of ASTNode, named_args: [NamedArgument.new("X", "X".path), NamedArgument.new("Y", "Y".path)])] of ASTNode)
    it_parses "Foo(T, {x: X})", Generic.new("Foo".path, ["T".path, Generic.new(Path.global("NamedTuple"), [] of ASTNode, named_args: [NamedArgument.new("x", "X".path)])] of ASTNode)
    it_parses "Foo({x: X, typeof: Y})", Generic.new("Foo".path, [Generic.new(Path.global("NamedTuple"), [] of ASTNode, named_args: [NamedArgument.new("x", "X".path), NamedArgument.new("typeof", "Y".path)])] of ASTNode)
    assert_syntax_error "Foo({x: X, x: Y})", "duplicated key: x"

    it_parses %(Foo({"foo bar": X})), Generic.new("Foo".path, [Generic.new(Path.global("NamedTuple"), [] of ASTNode, named_args: [NamedArgument.new("foo bar", "X".path)])] of ASTNode)
    it_parses %(Foo({"foo": X, "bar": Y})), Generic.new("Foo".path, [Generic.new(Path.global("NamedTuple"), [] of ASTNode, named_args: [NamedArgument.new("foo", "X".path), NamedArgument.new("bar", "Y".path)])] of ASTNode)

    it_parses %(Foo{"x" => "y"}), HashLiteral.new([HashLiteral::Entry.new("x".string, "y".string)], name: "Foo".path)
    it_parses %(::Foo{"x" => "y"}), HashLiteral.new([HashLiteral::Entry.new("x".string, "y".string)], name: Path.global("Foo"))

    it_parses "Foo(*T)", Generic.new("Foo".path, ["T".path.splat] of ASTNode)

    it_parses "Foo(X, sizeof(Int32))", Generic.new("Foo".path, ["X".path, SizeOf.new("Int32".path)] of ASTNode)
    it_parses "Foo(X, instance_sizeof(Int32))", Generic.new("Foo".path, ["X".path, InstanceSizeOf.new("Int32".path)] of ASTNode)
    it_parses "Foo(X, alignof(Int32))", Generic.new("Foo".path, ["X".path, AlignOf.new("Int32".path)] of ASTNode)
    it_parses "Foo(X, instance_alignof(Int32))", Generic.new("Foo".path, ["X".path, InstanceAlignOf.new("Int32".path)] of ASTNode)
    it_parses "Foo(X, offsetof(Foo, @a))", Generic.new("Foo".path, ["X".path, OffsetOf.new("Foo".path, "@a".instance_var)] of ASTNode)

    it_parses "Foo(\n)", Generic.new("Foo".path, [] of ASTNode)
    it_parses "Foo(\nT\n)", Generic.new("Foo".path, ["T".path] of ASTNode)
    it_parses "Foo(\nT,\nU,\n)", Generic.new("Foo".path, ["T".path, "U".path] of ASTNode)
    it_parses "Foo(\nx:\nT,\ny:\nU,\n)", Generic.new("Foo".path, [] of ASTNode, named_args: [NamedArgument.new("x", "T".path), NamedArgument.new("y", "U".path)])

    it_parses "module Foo; end", ModuleDef.new("Foo".path)
    it_parses "module Foo\ndef foo; end; end", ModuleDef.new("Foo".path, [Def.new("foo")] of ASTNode)
    it_parses "module Foo(T); end", ModuleDef.new("Foo".path, type_vars: ["T"])

    it_parses "while true; end;", While.new(true.bool)
    it_parses "while true; 1; end;", While.new(true.bool, 1.int32)

    it_parses "until true; end;", Until.new(true.bool)
    it_parses "until true; 1; end;", Until.new(true.bool, 1.int32)

    it_parses "foo do; 1; end", Call.new("foo", block: Block.new(body: 1.int32))
    it_parses "foo do |a|; 1; end", Call.new("foo", block: Block.new(["a".var], 1.int32))

    it_parses "foo { 1 }", Call.new("foo", block: Block.new(body: 1.int32))
    it_parses "foo { |a| 1 }", Call.new("foo", block: Block.new(["a".var], 1.int32))
    it_parses "foo { |a, b| 1 }", Call.new("foo", block: Block.new(["a".var, "b".var], 1.int32))
    it_parses "foo { |a, b, | 1 }", Call.new("foo", block: Block.new(["a".var, "b".var], 1.int32))
    it_parses "1.foo do; 1; end", Call.new(1.int32, "foo", block: Block.new(body: 1.int32))
    it_parses "a b() {}", Call.new("a", Call.new("b", block: Block.new))

    assert_syntax_error "foo(&block) {}"

    it_parses "foo { |a, (b, c), (d, e)| a; b; c; d; e }", Call.new("foo",
      block: Block.new(
        ["a".var, "".var, "".var],
        Expressions.new([
          "a".var,
          "b".var,
          "c".var,
          "d".var,
          "e".var,
        ] of ASTNode),
        unpacks: {
          1 => Expressions.new(["b".var, "c".var] of ASTNode),
          2 => Expressions.new(["d".var, "e".var] of ASTNode),
        },
      ),
    )

    it_parses "foo { |(_, c)| c }", Call.new("foo",
      block: Block.new(["".var],
        "c".var,
        unpacks: {0 => Expressions.new([Underscore.new, "c".var] of ASTNode)},
      )
    )

    it_parses "foo { |(_, c, )| c }", Call.new("foo",
      block: Block.new(["".var],
        "c".var,
        unpacks: {0 => Expressions.new([Underscore.new, "c".var] of ASTNode)},
      )
    )

    it_parses "foo { |(a, (b, (c, d)))| }", Call.new("foo",
      block: Block.new(
        ["".var],
        Nop.new,
        unpacks: {
          0 => Expressions.new([
            "a".var,
            Expressions.new([
              "b".var,
              Expressions.new([
                "c".var,
                "d".var,
              ] of ASTNode),
            ]),
          ]),
        },
      ),
    )

    it_parses "foo { |(a, *b, c)| }", Call.new("foo",
      block: Block.new(
        ["".var],
        Nop.new,
        unpacks: {
          0 => Expressions.new([
            "a".var,
            Splat.new("b".var),
            "c".var,
          ]),
        },
      ),
    )

    assert_syntax_error "foo { |a b| }", "expecting ',' or '|', not b"
    assert_syntax_error "foo { |(a b)| }", "expecting ',' or ')', not b"

    it_parses "1 ? 2 : 3", If.new(1.int32, 2.int32, 3.int32)
    it_parses "1 ? a : b", If.new(1.int32, "a".call, "b".call)
    it_parses "1 ? a : b ? c : 3", If.new(1.int32, "a".call, If.new("b".call, "c".call, 3.int32))
    it_parses "a ? 1 : b ? 2 : c ? 3 : 0", If.new("a".call, 1.int32, If.new("b".call, 2.int32, If.new("c".call, 3.int32, 0.int32)))
    it_parses "a ? 1
              : b", If.new("a".call, 1.int32, "b".call)
    it_parses "a ? 1 :
              b ? 2 :
              c ? 3
              : 0", If.new("a".call, 1.int32, If.new("b".call, 2.int32, If.new("c".call, 3.int32, 0.int32)))
    it_parses "a ? 1
              : b ? 2
              : c ? 3
              : 0", If.new("a".call, 1.int32, If.new("b".call, 2.int32, If.new("c".call, 3.int32, 0.int32)))
    it_parses "a ?
              b ? b1 : b2
              : c ? 3
              : 0", If.new("a".call, If.new("b".call, "b1".call, "b2".call), If.new("c".call, 3.int32, 0.int32))

    it_parses "1 if 3", If.new(3.int32, 1.int32)
    it_parses "1 unless 3", Unless.new(3.int32, 1.int32)
    it_parses "r = 1; r.x += 2", [Assign.new("r".var, 1.int32), OpAssign.new(Call.new("r".var, "x"), "+", 2.int32)] of ASTNode

    it_parses "foo if 3", If.new(3.int32, "foo".call)
    it_parses "foo unless 3", Unless.new(3.int32, "foo".call)

    it_parses "a = 1; a += 10 if a += 20", [Assign.new("a".var, 1.int32), If.new(OpAssign.new("a".var, "+", 20.int32), OpAssign.new("a".var, "+", 10.int32))]
    it_parses "puts a if true", If.new(true.bool, Call.new("puts", "a".call))
    it_parses "puts ::foo", Call.new("puts", Call.new("foo", global: true))

    it_parses "puts __FILE__", Call.new("puts", "/foo/bar/baz.cr".string)
    it_parses "puts __DIR__", Call.new("puts", "/foo/bar".string)
    it_parses "puts __LINE__", Call.new("puts", 1.int32)
    it_parses "puts _", Call.new("puts", Underscore.new)

    it_parses "x = 2; foo do bar x end", [Assign.new("x".var, 2.int32), Call.new("foo", block: Block.new(body: Call.new("bar", "x".var)))] of ASTNode

    { {"break", Break}, {"return", Return}, {"next", Next} }.each do |(keyword, klass)|
      it_parses "#{keyword}", klass.new
      it_parses "#{keyword};", klass.new
      it_parses "#{keyword} 1", klass.new(1.int32)
      it_parses "#{keyword} 1, 2", klass.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode))
      it_parses "#{keyword} {1, 2}", klass.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode))
      it_parses "#{keyword} {1 => 2}", klass.new(HashLiteral.new([HashLiteral::Entry.new(1.int32, 2.int32)]))
      it_parses "#{keyword} 1 if true", If.new(true.bool, klass.new(1.int32))
      it_parses "#{keyword} if true", If.new(true.bool, klass.new)

      it_parses "#{keyword} *1", klass.new(TupleLiteral.new([1.int32.splat] of ASTNode))
      it_parses "#{keyword} *1, 2", klass.new(TupleLiteral.new([1.int32.splat, 2.int32]))
      it_parses "#{keyword} 1, *2", klass.new(TupleLiteral.new([1.int32, 2.int32.splat]))
      it_parses "#{keyword} *{1, 2}", klass.new(TupleLiteral.new([TupleLiteral.new([1.int32, 2.int32] of ASTNode).splat] of ASTNode))

      it_parses "#{keyword} {a: 1}", klass.new(NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("a", 1.int32)]))
      it_parses "#{keyword} foo a: 1", klass.new(Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)]))
      it_parses "#{keyword} foo(a: 1)", klass.new(Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)]))

      assert_syntax_error "#{keyword} a: 1", "named arguments are not allowed in `#{keyword}`", 1, keyword.size + 2
      assert_syntax_error "#{keyword} 1, a: 2", "named arguments are not allowed in `#{keyword}`", 1, keyword.size + 5
      assert_syntax_error %(#{keyword} "a": 1), "named arguments are not allowed in `#{keyword}`", 1, keyword.size + 2
      assert_syntax_error "#{keyword}(a: 1)", "named arguments are not allowed in `#{keyword}`", 1, keyword.size + 2
      assert_syntax_error "#{keyword}(1, a: 2)", "named arguments are not allowed in `#{keyword}`", 1, keyword.size + 5
      assert_syntax_error %(#{keyword}("a": 1)), "named arguments are not allowed in `#{keyword}`", 1, keyword.size + 2
      assert_syntax_error "#{keyword} a:", "named arguments are not allowed in `#{keyword}`", 1, keyword.size + 2

      assert_syntax_error "a = #{keyword}", "void value expression"
      assert_syntax_error "a = 1; a += #{keyword}", "void value expression"
      assert_syntax_error "yield #{keyword}", "void value expression"
      assert_syntax_error "foo(#{keyword})", "void value expression"
      assert_syntax_error "foo[#{keyword}]", "void value expression"
      assert_syntax_error "foo[1] = #{keyword}", "void value expression"
      assert_syntax_error "if #{keyword}; end", "void value expression"
      assert_syntax_error "unless #{keyword}; end", "void value expression"
      assert_syntax_error "while #{keyword}; end", "void value expression"
      assert_syntax_error "until #{keyword}; end", "void value expression"
      assert_syntax_error "1 if #{keyword}", "void value expression"
      assert_syntax_error "1 unless #{keyword}", "void value expression"
      assert_syntax_error "#{keyword}.foo", "void value expression"
      assert_syntax_error "#{keyword}.as(Int32)", "void value expression"
      assert_syntax_error "#{keyword}[]", "void value expression"
      assert_syntax_error "#{keyword}[0]", "void value expression"
      assert_syntax_error "#{keyword}[0]= 1", "void value expression"
      assert_syntax_error "#{keyword} .. 1", "void value expression"
      assert_syntax_error "#{keyword} ... 1", "void value expression"
      assert_syntax_error "1 .. #{keyword}", "void value expression"
      assert_syntax_error "1 ... #{keyword}", "void value expression"
      assert_syntax_error "#{keyword} ? 1 : 2", "void value expression"
      assert_syntax_error "+#{keyword}", "void value expression"
      assert_syntax_error "#{keyword} << 1", "void value expression"
      assert_syntax_error "#{keyword} < 1", "void value expression"
      assert_syntax_error "#{keyword} <= 1", "void value expression"
      assert_syntax_error "#{keyword} == 1", "void value expression"
      assert_syntax_error "#{keyword} >> 1", "void value expression"
      assert_syntax_error "#{keyword} > 1", "void value expression"
      assert_syntax_error "#{keyword} >= 1", "void value expression"
      assert_syntax_error "#{keyword} + 1", "void value expression"
      assert_syntax_error "#{keyword} - 1", "void value expression"
      assert_syntax_error "#{keyword} * 1", "void value expression"
      assert_syntax_error "#{keyword} / 1", "void value expression"
      assert_syntax_error "#{keyword} // 1", "void value expression"
      assert_syntax_error "#{keyword} % 1", "void value expression"
      assert_syntax_error "#{keyword} | 1", "void value expression"
      assert_syntax_error "#{keyword} & 1", "void value expression"
      assert_syntax_error "#{keyword} ^ 1", "void value expression"
      assert_syntax_error "#{keyword} ** 1", "void value expression"
      assert_syntax_error "#{keyword} === 1", "void value expression"
      assert_syntax_error "#{keyword} &+ 1", "void value expression"
      assert_syntax_error "#{keyword} &- 1", "void value expression"
      assert_syntax_error "#{keyword} &* 1", "void value expression"
      assert_syntax_error "#{keyword} &** 1", "void value expression"
      assert_syntax_error "case #{keyword}; when 1; end; end", "void value expression"
      assert_syntax_error "case 1; when #{keyword}; end; end", "void value expression"
    end

    assert_syntax_error "break when true"

    it_parses "yield", Yield.new
    it_parses "yield;", Yield.new
    it_parses "yield 1", Yield.new([1.int32] of ASTNode)
    it_parses "yield 1 if true", If.new(true.bool, Yield.new([1.int32] of ASTNode))
    it_parses "yield if true", If.new(true.bool, Yield.new)
    it_parses "yield({a: 1})", Yield.new([NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("a", 1.int32)])] of ASTNode, has_parentheses: true)
    it_parses "yield foo a: 1", Yield.new([Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)])] of ASTNode)
    it_parses "yield foo(a: 1)", Yield.new([Call.new("foo", named_args: [NamedArgument.new("a", 1.int32)])] of ASTNode)

    assert_syntax_error "yield a: 1", "named arguments are not allowed in `yield`", 1, 7
    assert_syntax_error "yield 1, a: 2", "named arguments are not allowed in `yield`", 1, 10
    assert_syntax_error %(yield "a": 1), "named arguments are not allowed in `yield`", 1, 7
    assert_syntax_error "yield(a: 1)", "named arguments are not allowed in `yield`", 1, 7
    assert_syntax_error "yield(1, a: 2)", "named arguments are not allowed in `yield`", 1, 10
    assert_syntax_error %(yield("a": 1)), "named arguments are not allowed in `yield`", 1, 7
    assert_syntax_error "yield a:", "named arguments are not allowed in `yield`", 1, 7
    assert_syntax_error "with 1 yield a: 1", "named arguments are not allowed in `yield`", 1, 14

    it_parses "Int", "Int".path

    it_parses "Int[]", Call.new("Int".path, "[]")
    it_parses "def []; end", Def.new("[]")
    it_parses "def []?; end", Def.new("[]?")
    it_parses "def []=(value); end", Def.new("[]=", ["value".arg])
    it_parses "def self.[]; end", Def.new("[]", receiver: "self".var)
    it_parses "def self.[]?; end", Def.new("[]?", receiver: "self".var)
    it_parses "def#<loc:push>foo(a)\nend", Def.new("foo", ["a".arg])
    it_parses "def#<loc:push>self.foo; end", Def.new("foo", receiver: "self".var)
    it_parses "def/(x); end", Def.new("/", ["x".arg])

    assert_syntax_error "def#<loc:push>foo bar(a)\nend", "parentheses are mandatory for def parameters"

    it_parses "Int[8]", Call.new("Int".path, "[]", 8.int32)
    it_parses "Int[8, 4]", Call.new("Int".path, "[]", 8.int32, 4.int32)
    it_parses "Int[8, 4,]", Call.new("Int".path, "[]", 8.int32, 4.int32)
    it_parses "Int[8]?", Call.new("Int".path, "[]?", 8.int32)
    it_parses "x[0] ? 1 : 0", If.new(Call.new("x".call, "[]", 0.int32), 1.int32, 0.int32)

    it_parses "def [](x); end", Def.new("[]", ["x".arg])

    it_parses "foo[0] = 1", Call.new("foo".call, "[]=", 0.int32, 1.int32)
    it_parses "foo[0] = 1 if 2", If.new(2.int32, Call.new("foo".call, "[]=", 0.int32, 1.int32))

    it_parses "begin; 1; end;", Expressions.new([1.int32] of ASTNode)
    it_parses "begin; 1; 2; 3; end;", Expressions.new([1.int32, 2.int32, 3.int32] of ASTNode)

    it_parses "self", "self".var

    it_parses "@foo", "@foo".instance_var
    it_parses "@foo = 1", Assign.new("@foo".instance_var, 1.int32)
    it_parses "-@foo", Call.new("@foo".instance_var, "-")

    it_parses "var.@foo", ReadInstanceVar.new("var".call, "@foo")
    it_parses "var.@foo.@bar", ReadInstanceVar.new(ReadInstanceVar.new("var".call, "@foo"), "@bar")

    it_parses "@@foo", "@@foo".class_var
    it_parses "@@foo = 1", Assign.new("@@foo".class_var, 1.int32)
    it_parses "-@@foo", Call.new("@@foo".class_var, "-")

    it_parses "call @foo.bar", Call.new("call", Call.new("@foo".instance_var, "bar"))
    it_parses "call \"foo\"", Call.new("call", "foo".string)

    it_parses "def foo; end; if false; 1; else; 2; end", [Def.new("foo", [] of Arg), If.new(false.bool, 1.int32, 2.int32)]

    it_parses "A.new(\"x\", B.new(\"y\"))", Call.new("A".path, "new", "x".string, Call.new("B".path, "new", "y".string))

    it_parses "foo [1]", Call.new("foo", ([1.int32] of ASTNode).array)
    it_parses "foo.bar [1]", Call.new("foo".call, "bar", ([1.int32] of ASTNode).array)

    it_parses "class Foo; end\nwhile true; end", [ClassDef.new("Foo".path), While.new(true.bool)]
    it_parses "while true; end\nif true; end", [While.new(true.bool), If.new(true.bool)]
    it_parses "(1)\nif true; end", [Expressions.new([1.int32] of ASTNode), If.new(true.bool)]
    it_parses "begin\n1\nend\nif true; end", [Expressions.new([1.int32] of ASTNode), If.new(true.bool)]

    it_parses "Foo::Bar", ["Foo", "Bar"].path

    it_parses "lib LibC\nend", LibDef.new("LibC".path)
    it_parses "lib LibC\nfun getchar\nend", LibDef.new("LibC".path, [FunDef.new("getchar")] of ASTNode)
    it_parses "lib LibC\nfun getchar(...)\nend", LibDef.new("LibC".path, [FunDef.new("getchar", varargs: true)] of ASTNode)
    it_parses "lib LibC\nfun getchar : Int\nend", LibDef.new("LibC".path, [FunDef.new("getchar", return_type: "Int".path)] of ASTNode)
    it_parses "lib LibC\nfun getchar : (->)?\nend", LibDef.new("LibC".path, [FunDef.new("getchar", return_type: Crystal::Union.new([Crystal::Union.parens(ProcNotation.new), "Nil".path(true)] of ASTNode))] of ASTNode)
    it_parses "lib LibC\nfun getchar : ((->))?\nend", LibDef.new("LibC".path, [FunDef.new("getchar", return_type: Crystal::Union.new([Crystal::Union.parens(Crystal::Union.parens(ProcNotation.new)), "Nil".path(true)] of ASTNode))] of ASTNode)
    it_parses "lib LibC\nfun getchar(Int, Float)\nend", LibDef.new("LibC".path, [FunDef.new("getchar", [Arg.new("", restriction: "Int".path), Arg.new("", restriction: "Float".path)])] of ASTNode)
    it_parses "lib LibC\nfun getchar(a : Int, b : Float)\nend", LibDef.new("LibC".path, [FunDef.new("getchar", [Arg.new("a", restriction: "Int".path), Arg.new("b", restriction: "Float".path)])] of ASTNode)
    it_parses "lib LibC\nfun getchar(a : Int)\nend", LibDef.new("LibC".path, [FunDef.new("getchar", [Arg.new("a", restriction: "Int".path)])] of ASTNode)
    it_parses "lib LibC\nfun getchar(a : Int, b : Float) : Int\nend", LibDef.new("LibC".path, [FunDef.new("getchar", [Arg.new("a", restriction: "Int".path), Arg.new("b", restriction: "Float".path)], "Int".path)] of ASTNode)
    it_parses "lib LibC; fun getchar(a : Int, b : Float) : Int; end", LibDef.new("LibC".path, [FunDef.new("getchar", [Arg.new("a", restriction: "Int".path), Arg.new("b", restriction: "Float".path)], "Int".path)] of ASTNode)
    it_parses "lib LibC; fun foo(a : Int*); end", LibDef.new("LibC".path, [FunDef.new("foo", [Arg.new("a", restriction: "Int".path.pointer_of)])] of ASTNode)
    it_parses "lib LibC; fun foo(a : Int**); end", LibDef.new("LibC".path, [FunDef.new("foo", [Arg.new("a", restriction: "Int".path.pointer_of.pointer_of)])] of ASTNode)
    it_parses "lib LibC; fun foo : Int*; end", LibDef.new("LibC".path, [FunDef.new("foo", return_type: "Int".path.pointer_of)] of ASTNode)
    it_parses "lib LibC; fun foo : Int**; end", LibDef.new("LibC".path, [FunDef.new("foo", return_type: "Int".path.pointer_of.pointer_of)] of ASTNode)
    it_parses "lib LibC; fun foo(a : ::B, ::C -> ::D); end", LibDef.new("LibC".path, [FunDef.new("foo", [Arg.new("a", restriction: ProcNotation.new([Path.global("B"), Path.global("C")] of ASTNode, Path.global("D")))])] of ASTNode)
    it_parses "lib LibC; type A = B; end", LibDef.new("LibC".path, [TypeDef.new("A", "B".path)] of ASTNode)
    it_parses "lib LibC; type A = B*; end", LibDef.new("LibC".path, [TypeDef.new("A", "B".path.pointer_of)] of ASTNode)
    it_parses "lib LibC; type A = B**; end", LibDef.new("LibC".path, [TypeDef.new("A", "B".path.pointer_of.pointer_of)] of ASTNode)
    it_parses "lib LibC; type A = B.class; end", LibDef.new("LibC".path, [TypeDef.new("A", Metaclass.new("B".path))] of ASTNode)
    it_parses "lib LibC; struct Foo; end end", LibDef.new("LibC".path, [CStructOrUnionDef.new("Foo")] of ASTNode)
    it_parses "lib LibC; struct Foo; x : Int; y : Float; end end", LibDef.new("LibC".path, [CStructOrUnionDef.new("Foo", [TypeDeclaration.new("x".var, "Int".path), TypeDeclaration.new("y".var, "Float".path)] of ASTNode)] of ASTNode)
    it_parses "lib LibC; struct Foo; x : Int*; end end", LibDef.new("LibC".path, [CStructOrUnionDef.new("Foo", Expressions.from(TypeDeclaration.new("x".var, "Int".path.pointer_of)))] of ASTNode)
    it_parses "lib LibC; struct Foo; x : Int**; end end", LibDef.new("LibC".path, [CStructOrUnionDef.new("Foo", Expressions.from(TypeDeclaration.new("x".var, "Int".path.pointer_of.pointer_of)))] of ASTNode)
    it_parses "lib LibC; struct Foo; x, y, z : Int; end end", LibDef.new("LibC".path, [CStructOrUnionDef.new("Foo", [TypeDeclaration.new("x".var, "Int".path), TypeDeclaration.new("y".var, "Int".path), TypeDeclaration.new("z".var, "Int".path)] of ASTNode)] of ASTNode)
    it_parses "lib LibC; union Foo; end end", LibDef.new("LibC".path, [CStructOrUnionDef.new("Foo", union: true)] of ASTNode)
    it_parses "lib LibC; enum Foo; A\nB; C\nD = 1; end end", LibDef.new("LibC".path, [EnumDef.new("Foo".path, [Arg.new("A"), Arg.new("B"), Arg.new("C"), Arg.new("D", 1.int32)] of ASTNode)] of ASTNode)
    it_parses "lib LibC; enum Foo; A = 1; B; end end", LibDef.new("LibC".path, [EnumDef.new("Foo".path, [Arg.new("A", 1.int32), Arg.new("B")] of ASTNode)] of ASTNode)
    it_parses "lib LibC; enum Foo : UInt8; A; end end", LibDef.new("LibC".path, [EnumDef.new("Foo".path, [Arg.new("A")] of ASTNode, "UInt8".path)] of ASTNode)
    assert_syntax_error "lib LibC; enum ::Foo; A; end end", "expecting token 'CONST', not '::'"
    assert_syntax_error "lib LibC; enum Foo::Bar; A; end end", "expecting any of these tokens: ;, NEWLINE (not '::')"
    it_parses "lib LibC; Foo = 1; end", LibDef.new("LibC".path, [Assign.new("Foo".path, 1.int32)] of ASTNode)
    it_parses "lib LibC\nfun getch = GetChar\nend", LibDef.new("LibC".path, [FunDef.new("getch", real_name: "GetChar")] of ASTNode)
    it_parses %(lib LibC\nfun getch = "get.char"\nend), LibDef.new("LibC".path, [FunDef.new("getch", real_name: "get.char")] of ASTNode)
    it_parses %(lib LibC\nfun getch = "get.char" : Int32\nend), LibDef.new("LibC".path, [FunDef.new("getch", return_type: "Int32".path, real_name: "get.char")] of ASTNode)
    it_parses %(lib LibC\nfun getch = "get.char"(x : Int32)\nend), LibDef.new("LibC".path, [FunDef.new("getch", [Arg.new("x", restriction: "Int32".path)], real_name: "get.char")] of ASTNode)
    it_parses "lib LibC\n$errno : Int32\n$errno2 : Int32\nend", LibDef.new("LibC".path, [ExternalVar.new("errno", "Int32".path), ExternalVar.new("errno2", "Int32".path)] of ASTNode)
    it_parses "lib LibC\n$errno : B, C -> D\nend", LibDef.new("LibC".path, [ExternalVar.new("errno", ProcNotation.new(["B".path, "C".path] of ASTNode, "D".path))] of ASTNode)
    it_parses "lib LibC\n$errno = Foo : Int32\nend", LibDef.new("LibC".path, [ExternalVar.new("errno", "Int32".path, "Foo")] of ASTNode)
    it_parses "lib LibC\n$errno = \"llvm.foo\" : Int32\nend", LibDef.new("LibC".path, [ExternalVar.new("errno", "Int32".path, "llvm.foo")] of ASTNode)
    it_parses "lib LibC\n$errno =\n  \"llvm.foo\" : Int32\nend", LibDef.new("LibC".path, [ExternalVar.new("errno", "Int32".path, "llvm.foo")] of ASTNode)
    it_parses "lib LibC\n$errno = \"\\u{1}foo@@\" : Int32\nend", LibDef.new("LibC".path, [ExternalVar.new("errno", "Int32".path, "\u{1}foo@@")] of ASTNode)
    it_parses "lib LibC\nalias Foo = Bar\nend", LibDef.new("LibC".path, [Alias.new("Foo".path, "Bar".path)] of ASTNode)
    it_parses "lib LibC; struct Foo; include Bar; end; end", LibDef.new("LibC".path, [CStructOrUnionDef.new("Foo", Include.new("Bar".path))] of ASTNode)

    it_parses "lib LibC\nfun SomeFun\nend", LibDef.new("LibC".path, [FunDef.new("SomeFun")] of ASTNode)

    it_parses "lib Foo::Bar\nend", LibDef.new(Path.new("Foo", "Bar"))

    it_parses "fun foo(x : Int32) : Int64\nx\nend", FunDef.new("foo", [Arg.new("x", restriction: "Int32".path)], "Int64".path, body: "x".var)
    assert_syntax_error "fun foo(Int32); end", "top-level fun parameter must have a name"
    assert_syntax_error "fun Foo : Int64\nend"

    it_parses "lib LibC; {{ 1 }}; end", LibDef.new("LibC".path, body: [MacroExpression.new(1.int32)] of ASTNode)
    it_parses "lib LibC; {% if 1 %}2{% end %}; end", LibDef.new("LibC".path, body: [MacroIf.new(1.int32, MacroLiteral.new("2"))] of ASTNode)

    it_parses "lib LibC; struct Foo; {{ 1 }}; end; end", LibDef.new("LibC".path, body: CStructOrUnionDef.new("Foo", Expressions.from([MacroExpression.new(1.int32)] of ASTNode)))
    it_parses "lib LibC; struct Foo; {% if 1 %}2{% end %}; end; end", LibDef.new("LibC".path, body: CStructOrUnionDef.new("Foo", Expressions.from([MacroIf.new(1.int32, MacroLiteral.new("2"))] of ASTNode)))

    it_parses "1 .. 2", RangeLiteral.new(1.int32, 2.int32, false)
    it_parses "1 ... 2", RangeLiteral.new(1.int32, 2.int32, true)
    it_parses "(1 .. )", Expressions.new([RangeLiteral.new(1.int32, Nop.new, false)] of ASTNode)
    it_parses "(1 ... )", Expressions.new([RangeLiteral.new(1.int32, Nop.new, true)] of ASTNode)
    it_parses "foo(1.., 2)", Call.new("foo", [RangeLiteral.new(1.int32, Nop.new, false), 2.int32] of ASTNode)
    it_parses "1..;", RangeLiteral.new(1.int32, Nop.new, false)
    it_parses "1..\n2..", Expressions.new([RangeLiteral.new(1.int32, Nop.new, false), RangeLiteral.new(2.int32, Nop.new, false)] of ASTNode)
    it_parses "{1.. => 2};", HashLiteral.new([HashLiteral::Entry.new(RangeLiteral.new(1.int32, Nop.new, false), 2.int32)])
    it_parses "..2", RangeLiteral.new(Nop.new, 2.int32, false)
    it_parses "...2", RangeLiteral.new(Nop.new, 2.int32, true)
    it_parses "foo..2", RangeLiteral.new("foo".call, 2.int32, false)
    it_parses "foo ..2", RangeLiteral.new("foo".call, 2.int32, false)
    it_parses "foo(..2)", Call.new("foo", RangeLiteral.new(Nop.new, 2.int32, false))
    it_parses "x[..2]", Call.new("x".call, "[]", RangeLiteral.new(Nop.new, 2.int32, false))
    it_parses "x[1, ..2]", Call.new("x".call, "[]", [1.int32, RangeLiteral.new(Nop.new, 2.int32, false)] of ASTNode)
    it_parses "{..2}", TupleLiteral.new([RangeLiteral.new(Nop.new, 2.int32, false)] of ASTNode)
    it_parses "[..2]", ArrayLiteral.new([RangeLiteral.new(Nop.new, 2.int32, false)] of ASTNode)

    it_parses "A = 1", Assign.new("A".path, 1.int32)

    it_parses "puts %w(one two)", Call.new("puts", (["one".string, "two".string] of ASTNode).array_of(Path.global("String")))
    it_parses "puts %w{one two}", Call.new("puts", (["one".string, "two".string] of ASTNode).array_of(Path.global("String")))
    it_parses "puts %i(one two)", Call.new("puts", (["one".symbol, "two".symbol] of ASTNode).array_of(Path.global("Symbol")))
    it_parses "puts {{1}}", Call.new("puts", MacroExpression.new(1.int32))
    it_parses "puts {{\n1\n}}", Call.new("puts", MacroExpression.new(1.int32))
    it_parses "puts {{*1}}", Call.new("puts", MacroExpression.new(1.int32.splat))
    it_parses "puts {{**1}}", Call.new("puts", MacroExpression.new(DoubleSplat.new(1.int32)))
    it_parses "{{a = 1 if 2}}", MacroExpression.new(If.new(2.int32, Assign.new("a".var, 1.int32)))
    it_parses "{% a = 1 %}", MacroExpression.new(Assign.new("a".var, 1.int32), output: false)
    it_parses "{%\na = 1\n%}", MacroExpression.new(Assign.new("a".var, 1.int32), output: false)
    it_parses "{% a = 1 if 2 %}", MacroExpression.new(If.new(2.int32, Assign.new("a".var, 1.int32)), output: false)
    it_parses "{% if 1; 2; end %}", MacroExpression.new(If.new(1.int32, 2.int32), output: false)
    it_parses "{%\nif 1; 2; end\n%}", MacroExpression.new(If.new(1.int32, 2.int32), output: false)
    it_parses "{% if 1\n  x\nend %}", MacroExpression.new(If.new(1.int32, "x".var), output: false)
    it_parses "{% x if 1 %}", MacroExpression.new(If.new(1.int32, "x".var), output: false)
    it_parses "{% unless 1; 2; end %}", MacroExpression.new(Unless.new(1.int32, 2.int32, Nop.new), output: false)
    it_parses "{% unless 1; 2; else 3; end %}", MacroExpression.new(Unless.new(1.int32, 2.int32, 3.int32), output: false)
    it_parses "{% unless 1\n  x\nend %}", MacroExpression.new(Unless.new(1.int32, "x".var), output: false)
    it_parses "{% x unless 1 %}", MacroExpression.new(Unless.new(1.int32, "x".var), output: false)
    it_parses "{%\n1\n2\n3\n%}", MacroExpression.new(Expressions.new([1.int32, 2.int32, 3.int32] of ASTNode), output: false)

    assert_syntax_error "{% unless 1; 2; elsif 3; 4; end %}"
    assert_syntax_error "{% unless 1 %} 2 {% elsif 3 %} 3 {% end %}"

    it_parses "{% if 1; 2; end; %}", MacroExpression.new(If.new(1.int32, 2.int32), output: false)
    it_parses "{% if 1; 2; end; 3 %}", MacroExpression.new(Expressions.new([If.new(1.int32, 2.int32), 3.int32]), output: false)
    it_parses "{%\nif 1; 2; end; 3\n%}", MacroExpression.new(Expressions.new([If.new(1.int32, 2.int32), 3.int32]), output: false)
    it_parses "{% 2 if 1; 3 %}", MacroExpression.new(Expressions.new([If.new(1.int32, 2.int32), 3.int32]), output: false)
    it_parses "{%\n2 if 1; 3\n%}", MacroExpression.new(Expressions.new([If.new(1.int32, 2.int32), 3.int32]), output: false)
    it_parses "{% if 1; 2; elsif 3; 4; else; 5; end; 6 %}", MacroExpression.new(Expressions.new([If.new(1.int32, 2.int32, If.new(3.int32, 4.int32, 5.int32)), 6.int32]), output: false)

    it_parses "{% unless 1; 2; end; %}", MacroExpression.new(Unless.new(1.int32, 2.int32), output: false)
    it_parses "{% unless 1; 2; end; 3 %}", MacroExpression.new(Expressions.new([Unless.new(1.int32, 2.int32), 3.int32]), output: false)
    it_parses "{%\nunless 1; 2; end; 3\n%}", MacroExpression.new(Expressions.new([Unless.new(1.int32, 2.int32), 3.int32]), output: false)
    it_parses "{% 2 unless 1; 3 %}", MacroExpression.new(Expressions.new([Unless.new(1.int32, 2.int32), 3.int32]), output: false)
    it_parses "{%\n2 unless 1; 3\n%}", MacroExpression.new(Expressions.new([Unless.new(1.int32, 2.int32), 3.int32]), output: false)

    it_parses "{{ 1 // 2 }}", MacroExpression.new(Expressions.from([Call.new(1.int32, "//", 2.int32)] of ASTNode))
    it_parses "{{ //.options }}", MacroExpression.new(Expressions.from([Call.new(RegexLiteral.new(StringLiteral.new("")), "options")] of ASTNode))

    it_parses "[] of Int", ([] of ASTNode).array_of("Int".path)
    it_parses "[1, 2] of Int", ([1.int32, 2.int32] of ASTNode).array_of("Int".path)

    it_parses "::A::B", Path.global(["A", "B"])

    assert_syntax_error "$foo", "$global_variables are not supported, use @@class_variables instead"

    it_parses "macro foo;end", Macro.new("foo", [] of Arg, Expressions.new)
    it_parses "macro [];end", Macro.new("[]", [] of Arg, Expressions.new)
    it_parses %(macro foo; 1 + 2; end), Macro.new("foo", [] of Arg, Expressions.from([" 1 + 2; ".macro_literal] of ASTNode))
    it_parses %(macro foo(x); 1 + 2; end), Macro.new("foo", ([Arg.new("x")]), Expressions.from([" 1 + 2; ".macro_literal] of ASTNode))
    it_parses %(macro foo(x)\n 1 + 2; end), Macro.new("foo", ([Arg.new("x")]), Expressions.from([" 1 + 2; ".macro_literal] of ASTNode))
    it_parses "macro foo; 1 + 2 {{foo}} 3 + 4; end", Macro.new("foo", [] of Arg, Expressions.from([" 1 + 2 ".macro_literal, MacroExpression.new("foo".var), " 3 + 4; ".macro_literal] of ASTNode))
    it_parses "macro foo; 1 + 2 {{ foo }} 3 + 4; end", Macro.new("foo", [] of Arg, Expressions.from([" 1 + 2 ".macro_literal, MacroExpression.new("foo".var), " 3 + 4; ".macro_literal] of ASTNode))
    it_parses "macro foo;bar{% for x in y %}body{% end %}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroFor.new(["x".var], "y".var, "body".macro_literal), "baz;".macro_literal] of ASTNode))
    it_parses "macro foo;bar{% for x, y in z %}body{% end %}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroFor.new(["x".var, "y".var], "z".var, "body".macro_literal), "baz;".macro_literal] of ASTNode))
    it_parses "macro foo;bar{% if x %}body{% end %}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroIf.new("x".var, "body".macro_literal), "baz;".macro_literal] of ASTNode))
    it_parses "macro foo;bar{% if x %}body{% else %}body2{%end%}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroIf.new("x".var, "body".macro_literal, "body2".macro_literal), "baz;".macro_literal] of ASTNode))
    it_parses "macro foo;bar{% if x %}body{% elsif y %}body2{%end%}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroIf.new("x".var, "body".macro_literal, MacroIf.new("y".var, "body2".macro_literal)), "baz;".macro_literal] of ASTNode))
    it_parses "macro foo;bar{% if x %}body{% elsif y %}body2{% else %}body3{%end%}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroIf.new("x".var, "body".macro_literal, MacroIf.new("y".var, "body2".macro_literal, "body3".macro_literal)), "baz;".macro_literal] of ASTNode))
    it_parses "macro foo;bar{% unless x %}body{% end %}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroIf.new("x".var, Nop.new, "body".macro_literal, is_unless: true), "baz;".macro_literal] of ASTNode))

    it_parses "macro foo;bar{% for x in y %}\\  \n   body{% end %}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroFor.new(["x".var], "y".var, "body".macro_literal), "baz;".macro_literal] of ASTNode))
    it_parses "macro foo;bar{% for x in y %}\\  \n   body{% end %}\\   baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroFor.new(["x".var], "y".var, "body".macro_literal), "baz;".macro_literal] of ASTNode))
    it_parses "macro foo; 1 + 2 {{foo}}\\ 3 + 4; end", Macro.new("foo", [] of Arg, Expressions.from([" 1 + 2 ".macro_literal, MacroExpression.new("foo".var), "3 + 4; ".macro_literal] of ASTNode))

    it_parses "macro foo(\na = 0\n)\nend", Macro.new("foo", [Arg.new("a", default_value: 0.int32)], Expressions.new)

    it_parses "macro foo;{% verbatim do %}1{% foo %}2{% end %};end", Macro.new("foo", [] of Arg, Expressions.from([MacroVerbatim.new(Expressions.from(["1".macro_literal, MacroExpression.new("foo".var, false), "2".macro_literal] of ASTNode), "1{% foo %}2"), ";".macro_literal] of ASTNode))

    it_parses "macro foo\n{%\nif 1\n2\nelse\n3\nend\n%}end", Macro.new("foo", body: MacroExpression.new(If.new(1.int32, 2.int32, 3.int32), output: false))

    it_parses "macro foo\neenum\nend", Macro.new("foo", body: Expressions.from(["eenum\n".macro_literal] of ASTNode))
    it_parses "macro foo\n'\\''\nend", Macro.new("foo", body: Expressions.from(["'\\''\n".macro_literal] of ASTNode))
    it_parses "macro foo\n'\\\\'\nend", Macro.new("foo", body: Expressions.from(["'\\\\'\n".macro_literal] of ASTNode))
    it_parses %(macro foo\n"\\'"\nend), Macro.new("foo", body: Expressions.from([%("\\'"\n).macro_literal] of ASTNode))
    it_parses %(macro foo\n"\\\\"\nend), Macro.new("foo", body: Expressions.from([%("\\\\"\n).macro_literal] of ASTNode))

    it_parses "macro foo;bar(end: 1);end", Macro.new("foo", body: Expressions.from(["bar(".macro_literal, "end: 1);".macro_literal] of ASTNode))
    it_parses "def foo;bar(end: 1);end", Def.new("foo", body: Expressions.from([Call.new("bar", named_args: [NamedArgument.new("end", 1.int32)])] of ASTNode))

    # Macros with annotated parameters
    it_parses "macro foo(@[Foo] var);end", Macro.new("foo", ["var".arg(annotations: ["Foo".ann])], Expressions.new)
    it_parses "macro foo(@[Foo] outer inner);end", Macro.new("foo", ["inner".arg(annotations: ["Foo".ann], external_name: "outer")], Expressions.new)
    it_parses "macro foo(@[Foo]  var);end", Macro.new("foo", ["var".arg(annotations: ["Foo".ann])], Expressions.new)
    it_parses "macro foo(a, @[Foo] var);end", Macro.new("foo", ["a".arg, "var".arg(annotations: ["Foo".ann])], Expressions.new)
    it_parses "macro foo(a, @[Foo] &block);end", Macro.new("foo", ["a".arg], Expressions.new, block_arg: "block".arg(annotations: ["Foo".ann]))
    it_parses "macro foo(@[Foo] *args);end", Macro.new("foo", ["args".arg(annotations: ["Foo".ann])], Expressions.new, splat_index: 0)
    it_parses "macro foo(@[Foo] **args);end", Macro.new("foo", body: Expressions.new, double_splat: "args".arg(annotations: ["Foo".ann]))
    it_parses <<-CRYSTAL, Macro.new("foo", ["id".arg(annotations: ["Foo".ann]), "name".arg(annotations: ["Bar".ann])], Expressions.new)
      macro foo(
        @[Foo]
        id,
        @[Bar] name
      );end
    CRYSTAL

    assert_syntax_error "macro foo; {% foo = 1 }; end"
    assert_syntax_error "macro def foo : String; 1; end"

    it_parses "macro foo=;end", Macro.new("foo=", body: Expressions.new)
    assert_syntax_error "macro Foo;end", "macro can't have a receiver"
    assert_syntax_error "macro foo.bar;end", "macro can't have a receiver"
    assert_syntax_error "macro Foo.bar;end", "macro can't have a receiver"
    assert_syntax_error "macro foo&&;end"
    assert_syntax_error "macro foo"

    describe "operator as macro name" do
      it_parses "macro `;end", Macro.new("`", body: Expressions.new)
      it_parses "macro <<;end", Macro.new("<<", body: Expressions.new)
      it_parses "macro <;end", Macro.new("<", body: Expressions.new)
      it_parses "macro <=;end", Macro.new("<=", body: Expressions.new)
      it_parses "macro ==;end", Macro.new("==", body: Expressions.new)
      it_parses "macro ===;end", Macro.new("===", body: Expressions.new)
      it_parses "macro !=;end", Macro.new("!=", body: Expressions.new)
      it_parses "macro =~;end", Macro.new("=~", body: Expressions.new)
      it_parses "macro !~;end", Macro.new("!~", body: Expressions.new)
      it_parses "macro >>;end", Macro.new(">>", body: Expressions.new)
      it_parses "macro >;end", Macro.new(">", body: Expressions.new)
      it_parses "macro >=;end", Macro.new(">=", body: Expressions.new)
      it_parses "macro +;end", Macro.new("+", body: Expressions.new)
      it_parses "macro -;end", Macro.new("-", body: Expressions.new)
      it_parses "macro *;end", Macro.new("*", body: Expressions.new)
      it_parses "macro /;end", Macro.new("/", body: Expressions.new)
      it_parses "macro //;end", Macro.new("//", body: Expressions.new)
      it_parses "macro ~;end", Macro.new("~", body: Expressions.new)
      it_parses "macro %;end", Macro.new("%", body: Expressions.new)
      it_parses "macro &;end", Macro.new("&", body: Expressions.new)
      it_parses "macro |;end", Macro.new("|", body: Expressions.new)
      it_parses "macro ^;end", Macro.new("^", body: Expressions.new)
      it_parses "macro **;end", Macro.new("**", body: Expressions.new)
      it_parses "macro []?;end", Macro.new("[]?", body: Expressions.new)
      it_parses "macro []=;end", Macro.new("[]=", body: Expressions.new)
      it_parses "macro <=>;end", Macro.new("<=>", body: Expressions.new)
      it_parses "macro &+;end", Macro.new("&+", body: Expressions.new)
      it_parses "macro &-;end", Macro.new("&-", body: Expressions.new)
      it_parses "macro &*;end", Macro.new("&*", body: Expressions.new)
      it_parses "macro &**;end", Macro.new("&**", body: Expressions.new)
    end

    assert_syntax_error "macro !;end", "'!' is a pseudo-method and can't be redefined"

    it_parses "def foo;{{@type}};end", Def.new("foo", body: Expressions.from([MacroExpression.new("@type".instance_var)] of ASTNode), macro_def: true)

    it_parses "macro foo;bar{% begin %}body{% end %}baz;end", Macro.new("foo", [] of Arg, Expressions.from(["bar".macro_literal, MacroIf.new(true.bool, "body".macro_literal), "baz;".macro_literal] of ASTNode))

    it_parses "macro x\n%{}\nend", Macro.new("x", body: MacroLiteral.new("%{}\n"))

    it_parses "def foo : Int32\n1\nend", Def.new("foo", body: 1.int32, return_type: "Int32".path)
    it_parses "def foo(x) : Int32\n1\nend", Def.new("foo", args: ["x".arg], body: 1.int32, return_type: "Int32".path)

    it_parses "abstract def foo : Int32", Def.new("foo", return_type: "Int32".path, abstract: true)
    it_parses "abstract def foo(x) : Int32", Def.new("foo", args: ["x".arg], return_type: "Int32".path, abstract: true)

    it_parses "{% for x in y %}body{% end %}", MacroFor.new(["x".var], "y".var, "body".macro_literal)
    it_parses "{% for _, x, _ in y %}body{% end %}", MacroFor.new(["_".var, "x".var, "_".var], "y".var, "body".macro_literal)
    it_parses "{% if x %}body{% end %}", MacroIf.new("x".var, "body".macro_literal)
    it_parses "{% begin %}{% if true %}if true{% end %}\n{% if true %}end{% end %}{% end %}", MacroIf.new(true.bool, [MacroIf.new(true.bool, "if true".macro_literal), "\n".macro_literal, MacroIf.new(true.bool, "end".macro_literal)] of ASTNode)
    it_parses "{{ foo }}", MacroExpression.new("foo".var)

    it_parses "macro foo;%var;end", Macro.new("foo", [] of Arg, Expressions.from([MacroVar.new("var"), MacroLiteral.new(";")] of ASTNode))
    it_parses "macro foo;%var{1, x} = hello;end", Macro.new("foo", [] of Arg, Expressions.from([MacroVar.new("var", [1.int32, "x".var] of ASTNode), MacroLiteral.new(" = hello;")] of ASTNode))
    it_parses "macro foo;%var{}end", Macro.new("foo", [] of Arg, Expressions.from([MacroVar.new("var", [] of ASTNode)] of ASTNode))
    it_parses "macro foo;%var{{1}}end", Macro.new("foo", [] of Arg, Expressions.from([MacroVar.new("var"), MacroExpression.new(1.int32)] of ASTNode))
    assert_syntax_error "macro foo;%var{{x}end", %q(expecting token '}', not 'end')

    # #12731
    it_parses "macro foo;%var{{{1}}}end", Macro.new("foo", [] of Arg, Expressions.from([MacroVar.new("var"), MacroExpression.new(TupleLiteral.new([1.int32] of ASTNode))] of ASTNode))
    it_parses "macro foo;%var{1, {2}}end", Macro.new("foo", [] of Arg, Expressions.from([MacroVar.new("var", [1.int32, TupleLiteral.new([2.int32] of ASTNode)] of ASTNode)] of ASTNode))
    assert_syntax_error "macro foo;%var{{{1}} = 1;end", %q(expecting token '}', not 'SPACE')

    # #4087
    describe "suffix `if`/`unless` in macros after macro var" do
      it_parses "macro foo;%var if true;end", Macro.new("foo", [] of Arg, Expressions.from([MacroVar.new("var"), " if true;".macro_literal] of ASTNode))
      it_parses "macro foo;var if true;end", Macro.new("foo", [] of Arg, "var if true;".macro_literal)
      it_parses "macro foo;if %var;true;end;end", Macro.new("foo", [] of Arg, Expressions.from(["if ".macro_literal, MacroVar.new("var"), ";true;".macro_literal, "end;".macro_literal] of ASTNode))
      it_parses "macro foo;if var;true;end;end", Macro.new("foo", [] of Arg, Expressions.from(["if var;true;".macro_literal, "end;".macro_literal] of ASTNode))

      it_parses "macro foo;%var unless true;end", Macro.new("foo", [] of Arg, Expressions.from([MacroVar.new("var"), " unless true;".macro_literal] of ASTNode))
      it_parses "macro foo;var unless true;end", Macro.new("foo", [] of Arg, "var unless true;".macro_literal)
      it_parses "macro foo;unless %var;true;end;end", Macro.new("foo", [] of Arg, Expressions.from(["unless ".macro_literal, MacroVar.new("var"), ";true;".macro_literal, "end;".macro_literal] of ASTNode))
      it_parses "macro foo;unless var;true;end;end", Macro.new("foo", [] of Arg, Expressions.from(["unless var;true;".macro_literal, "end;".macro_literal] of ASTNode))
    end

    {'i', 'q', 'r', 'w', 'W', 'x', 'Q'}.each do |ch|
      it_parses "macro foo;%#{ch}[#{ch}];end", Macro.new("foo", [] of Arg, "%#{ch}[#{ch}];".macro_literal)
    end

    it_parses "a = 1; pointerof(a)", [Assign.new("a".var, 1.int32), PointerOf.new("a".var)]
    it_parses "pointerof(@a)", PointerOf.new("@a".instance_var)
    it_parses "a = 1; pointerof(a)", [Assign.new("a".var, 1.int32), PointerOf.new("a".var)]
    it_parses "pointerof(@a)", PointerOf.new("@a".instance_var)

    it_parses "sizeof(X)", SizeOf.new("X".path)
    it_parses "instance_sizeof(X)", InstanceSizeOf.new("X".path)
    it_parses "alignof(X)", AlignOf.new("X".path)
    it_parses "instance_alignof(X)", InstanceAlignOf.new("X".path)
    it_parses "offsetof(X, @a)", OffsetOf.new("X".path, "@a".instance_var)
    it_parses "offsetof(X, 1)", OffsetOf.new("X".path, 1.int32)
    assert_syntax_error "offsetof(X, 1.0)", "expecting an integer offset, not '1.0'"
    assert_syntax_error "offsetof(X, 'c')", "expecting an instance variable or a integer offset, not 'c'"

    it_parses "foo.is_a?(Const)", IsA.new("foo".call, "Const".path)
    it_parses "foo.is_a?(Foo | Bar)", IsA.new("foo".call, Crystal::Union.new(["Foo".path, "Bar".path] of ASTNode))
    it_parses "foo.is_a? Const", IsA.new("foo".call, "Const".path)
    it_parses "foo.responds_to?(:foo)", RespondsTo.new("foo".call, "foo")
    it_parses "foo.responds_to? :foo", RespondsTo.new("foo".call, "foo")
    it_parses "if foo.responds_to? :foo\nx = 1\nend", If.new(RespondsTo.new("foo".call, "foo"), Assign.new("x".var, 1.int32))

    it_parses "is_a?(Const)", IsA.new("self".var, "Const".path)
    it_parses "responds_to?(:foo)", RespondsTo.new("self".var, "foo")
    it_parses "nil?", IsA.new("self".var, Path.global("Nil"), nil_check: true)
    it_parses "nil?(  )", IsA.new("self".var, Path.global("Nil"), nil_check: true)

    it_parses "foo.nil?", IsA.new("foo".call, Path.global("Nil"), nil_check: true)
    it_parses "foo.nil?(  )", IsA.new("foo".call, Path.global("Nil"), nil_check: true)

    it_parses "foo &.nil?", Call.new("foo", block: Block.new([Var.new("__arg0")], IsA.new(Var.new("__arg0"), Path.global("Nil"), nil_check: true)))
    it_parses "foo &.baz.qux do\nend", Call.new("foo",
      block: Block.new(["__arg0".var],
        Call.new(Call.new("__arg0".var, "baz"), "qux", block: Block.new)
      )
    )

    it_parses "{{ foo.nil? }}", MacroExpression.new(Call.new(Var.new("foo"), "nil?"))
    it_parses "{{ foo &.nil? }}", MacroExpression.new(Call.new("foo", block: Block.new([Var.new("__arg0")], Call.new(Var.new("__arg0"), "nil?"))))
    it_parses "{{ foo.nil?(foo) }}", MacroExpression.new(Call.new(Var.new("foo"), "nil?", [Var.new("foo")] of ASTNode))
    it_parses "{{ nil?(foo) }}", MacroExpression.new(Call.new("nil?", [Var.new("foo")] of ASTNode))

    it_parses "foo.!", Not.new("foo".call)
    it_parses "foo.!.!", Not.new(Not.new("foo".call))
    it_parses "foo.!(  )", Not.new("foo".call)

    it_parses "foo &.!", Call.new("foo", block: Block.new([Var.new("__arg0")], Not.new(Var.new("__arg0"))))

    # multiline pseudo methods (#8318)
    it_parses "sizeof(\n  Int32\n)", SizeOf.new(Path.new("Int32"))
    it_parses "instance_sizeof(\n  Int32\n)", InstanceSizeOf.new(Path.new("Int32"))
    it_parses "alignof(\n  Int32\n)", AlignOf.new(Path.new("Int32"))
    it_parses "instance_alignof(\n  Int32\n)", InstanceAlignOf.new(Path.new("Int32"))
    it_parses "typeof(\n  1\n)", TypeOf.new([1.int32] of ASTNode)
    it_parses "offsetof(\n  Foo,\n  @foo\n)", OffsetOf.new(Path.new("Foo"), InstanceVar.new("@foo"))
    it_parses "pointerof(\n  foo\n)", PointerOf.new("foo".call)
    it_parses "1.as(\n  Int32\n)", Cast.new(1.int32, Path.new("Int32"))
    it_parses "1.as?(\n  Int32\n)", NilableCast.new(1.int32, Path.new("Int32"))
    it_parses "1.is_a?(\n  Int32\n)", IsA.new(1.int32, Path.new("Int32"))
    it_parses "1.responds_to?(\n  :foo\n)", RespondsTo.new(1.int32, "foo")
    it_parses "1.nil?(\n)", IsA.new(1.int32, Path.global("Nil"), nil_check: true)
    it_parses "1.!(\n)", Not.new(1.int32)

    it_parses "/foo/", regex("foo")
    it_parses "/foo/i", regex("foo", Regex::CompileOptions::IGNORE_CASE)
    it_parses "/foo/m", regex("foo", Regex::CompileOptions::MULTILINE)
    it_parses "/foo/x", regex("foo", Regex::CompileOptions::EXTENDED)
    it_parses "/foo/imximx", regex("foo", Regex::CompileOptions::IGNORE_CASE | Regex::CompileOptions::MULTILINE | Regex::CompileOptions::EXTENDED)
    it_parses "/fo\\so/", regex("fo\\so")
    it_parses "/fo\#{1}o/", RegexLiteral.new(StringInterpolation.new(["fo".string, 1.int32, "o".string] of ASTNode))
    it_parses "/(fo\#{\"bar\"}\#{1}o)/", RegexLiteral.new(StringInterpolation.new(["(fo".string, "bar".string, 1.int32, "o)".string] of ASTNode))
    it_parses "%r(foo(bar))", regex("foo(bar)")
    it_parses "/ /", regex(" ")
    it_parses "/=/", regex("=")
    it_parses "/ hi /", regex(" hi ")
    it_parses "self / number", Call.new("self".var, "/", "number".call)
    it_parses "a == / /", Call.new("a".call, "==", regex(" "))
    it_parses "/ /", regex(" ")
    it_parses "/ /; / /", [regex(" "), regex(" ")] of ASTNode
    it_parses "/ /\n/ /", [regex(" "), regex(" ")] of ASTNode
    it_parses "a = / /", Assign.new("a".var, regex(" "))
    it_parses "(/ /)", Expressions.new([regex(" ")] of ASTNode)
    it_parses "a = /=/", Assign.new("a".var, regex("="))
    it_parses "a; if / /; / /; elsif / /; / /; end", ["a".call, If.new(regex(" "), regex(" "), If.new(regex(" "), regex(" ")))]
    it_parses "a; if / /\n/ /\nelsif / /\n/ /\nend", ["a".call, If.new(regex(" "), regex(" "), If.new(regex(" "), regex(" ")))]
    it_parses "a; unless / /; / /; else; / /; end", ["a".call, Unless.new(regex(" "), regex(" "), regex(" "))]
    it_parses "a\nunless / /\n/ /\nelse\n/ /\nend", ["a".call, Unless.new(regex(" "), regex(" "), regex(" "))]
    it_parses "a\nwhile / /; / /; end", ["a".call, While.new(regex(" "), regex(" "))]
    it_parses "a\nwhile / /\n/ /\nend", ["a".call, While.new(regex(" "), regex(" "))]
    it_parses "[/ /, / /]", ArrayLiteral.new([regex(" "), regex(" ")] of ASTNode)
    it_parses "{/ / => / /, / / => / /}", HashLiteral.new([HashLiteral::Entry.new(regex(" "), regex(" ")), HashLiteral::Entry.new(regex(" "), regex(" "))])
    it_parses "{/ /, / /}", TupleLiteral.new([regex(" "), regex(" ")] of ASTNode)
    it_parses "begin; / /; end", Expressions.new([regex(" ")] of ASTNode)
    it_parses "begin\n/ /\nend", Expressions.new([regex(" ")] of ASTNode)
    it_parses "/\\//", regex("/")
    it_parses "/\\ /", regex(" ")
    it_parses "%r(/)", regex("/")
    it_parses "%r(\\/)", regex("/")
    it_parses "%r(\\ )", regex(" ")
    it_parses "a()/3", Call.new("a".call, "/", 3.int32)
    it_parses "a() /3", Call.new("a".call, "/", 3.int32)
    it_parses "a.b() /3", Call.new(Call.new("a".call, "b"), "/", 3.int32)
    it_parses "def foo(x = / /); end", Def.new("foo", [Arg.new("x", regex(" "))])
    it_parses "begin 1 end / 2", Call.new(Expressions.new([1.int32] of ASTNode), "/", 2.int32)

    it_parses "1 =~ 2", Call.new(1.int32, "=~", 2.int32)
    it_parses "1.=~(2)", Call.new(1.int32, "=~", 2.int32)
    it_parses "def =~; end", Def.new("=~", [] of Arg)

    describe "global regex match data" do
      it_parses "$~", Global.new("$~")
      it_parses "$~.foo", Call.new(Global.new("$~"), "foo")
      it_parses "$0", Call.new(Global.new("$~"), "[]", 0.int32)
      it_parses "$1", Call.new(Global.new("$~"), "[]", 1.int32)
      it_parses "$1?", Call.new(Global.new("$~"), "[]?", 1.int32)
      it_parses "foo $1", Call.new("foo", Call.new(Global.new("$~"), "[]", 1.int32))
      it_parses "$~ = 1", Assign.new("$~".var, 1.int32)

      assert_syntax_error "$0 = 1", "global match data cannot be assigned to"
      assert_syntax_error "$0, $1 = [1, 2]", "global match data cannot be assigned to"
      assert_syntax_error "$0, a = {1, 2}", "global match data cannot be assigned to"

      assert_syntax_error "$2147483648"
      assert_syntax_error "$99999999999999999999999?", "Index $99999999999999999999999 doesn't fit in an Int32"

      it_parses "$?", Global.new("$?")
      it_parses "$?.foo", Call.new(Global.new("$?"), "foo")
      it_parses "foo $?", Call.new("foo", Global.new("$?"))
      it_parses "$? = 1", Assign.new("$?".var, 1.int32)
    end

    it_parses "foo /a/", Call.new("foo", regex("a"))
    it_parses "foo(/a/)", Call.new("foo", regex("a"))
    it_parses "foo(//)", Call.new("foo", regex(""))
    it_parses "foo(regex: //)", Call.new("foo", [] of ASTNode, named_args: [NamedArgument.new("regex", regex(""))])

    it_parses "foo(/ /)", Call.new("foo", regex(" "))
    it_parses "foo(/ /, / /)", Call.new("foo", [regex(" "), regex(" ")] of ASTNode)
    it_parses "foo a, / /", Call.new("foo", ["a".call, regex(" ")] of ASTNode)
    it_parses "foo /;/", Call.new("foo", regex(";"))

    it_parses "foo out x; x", [Call.new("foo", Out.new("x".var)), "x".var]
    it_parses "foo(out x); x", [Call.new("foo", Out.new("x".var)), "x".var]
    it_parses "foo out @x; @x", [Call.new("foo", Out.new("@x".instance_var)), "@x".instance_var]
    it_parses "foo(out @x); @x", [Call.new("foo", Out.new("@x".instance_var)), "@x".instance_var]
    it_parses "foo out _", Call.new("foo", Out.new(Underscore.new))
    it_parses "foo z: out x; x", [Call.new("foo", named_args: [NamedArgument.new("z", Out.new("x".var))]), "x".var]
    it_parses "property out : Int32", Call.new("property", TypeDeclaration.new("out".var, "Int32".path))
    it_parses "property out : Int32 = 1", Call.new("property", TypeDeclaration.new("out".var, "Int32".path, 1.int32))
    it_parses "foo(out)", Call.new("foo", "out".call)
    it_parses "foo out", Call.new("foo", "out".call)
    it_parses "foo(out, 1)", Call.new("foo", "out".call, 1.int32)
    it_parses "foo(out.bar)", Call.new("foo", Call.new("out".call, "bar"))
    it_parses "foo(z: out)", Call.new("foo", named_args: [NamedArgument.new("z", "out".call)])
    it_parses "foo(out\n)", Call.new("foo", "out".call)
    it_parses "foo(out # comment\n)", Call.new("foo", "out".call)
    it_parses "foo(out\nx); x", [Call.new("foo", Out.new("x".var)), "x".var]
    it_parses "foo(out # comment\nx); x", [Call.new("foo", Out.new("x".var)), "x".var]
    it_parses "foo(z: out\n)", Call.new("foo", named_args: [NamedArgument.new("z", "out".call)])

    it_parses "{1 => 2, 3 => 4}", HashLiteral.new([HashLiteral::Entry.new(1.int32, 2.int32), HashLiteral::Entry.new(3.int32, 4.int32)])
    it_parses "{1 =>\n2, 3 =>\n4}", HashLiteral.new([HashLiteral::Entry.new(1.int32, 2.int32), HashLiteral::Entry.new(3.int32, 4.int32)])
    it_parses %({A::B => 1, C::D => 2}), HashLiteral.new([HashLiteral::Entry.new(Path.new("A", "B"), 1.int32), HashLiteral::Entry.new(Path.new("C", "D"), 2.int32)])
    assert_syntax_error %({"foo" => 1, "bar": 2}), "can't use 'key: value' syntax in a hash literal"

    it_parses "{a: 1}", NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("a", 1.int32)])
    it_parses "{a: 1, b: 2}", NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("a", 1.int32), NamedTupleLiteral::Entry.new("b", 2.int32)])
    it_parses "{A: 1, B: 2}", NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("A", 1.int32), NamedTupleLiteral::Entry.new("B", 2.int32)])

    it_parses %({"foo": 1}), NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("foo", 1.int32)])
    it_parses %({"foo": 1, "bar": 2}), NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("foo", 1.int32), NamedTupleLiteral::Entry.new("bar", 2.int32)])

    assert_syntax_error "{\"\": 1}", "named tuple name cannot be empty"
    assert_syntax_error "{a: 1, \"\": 2}", "named tuple name cannot be empty"
    assert_syntax_error "{a: 1, a: 2}", "duplicated key: a"
    assert_syntax_error "{a[0]: 1}", "expecting token '=>', not ':'"
    assert_syntax_error "{a[]: 1}", "expecting token '=>', not ':'"

    it_parses "{} of Int => Double", HashLiteral.new([] of HashLiteral::Entry, of: HashLiteral::Entry.new("Int".path, "Double".path))
    it_parses "{} of Int32 -> Int32 => Int32", HashLiteral.new([] of HashLiteral::Entry, of: HashLiteral::Entry.new(ProcNotation.new(["Int32".path] of ASTNode, "Int32".path), "Int32".path))

    it_parses "require \"foo\"", Require.new("foo")
    it_parses "require \"foo\"; [1]", [Require.new("foo"), ([1.int32] of ASTNode).array]

    it_parses "case 1; when 1; 2; else; 3; end", Case.new(1.int32, [When.new([1.int32] of ASTNode, 2.int32)], 3.int32, exhaustive: false)
    it_parses "case 1; when 0, 1; 2; else; 3; end", Case.new(1.int32, [When.new([0.int32, 1.int32] of ASTNode, 2.int32)], 3.int32, exhaustive: false)
    it_parses "case 1\nwhen 1\n2\nelse\n3\nend", Case.new(1.int32, [When.new([1.int32] of ASTNode, 2.int32)], 3.int32, exhaustive: false)
    it_parses "case 1\nwhen 1\n2\nend", Case.new(1.int32, [When.new([1.int32] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case / /; when / /; / /; else; / /; end", Case.new(regex(" "), [When.new([regex(" ")] of ASTNode, regex(" "))], regex(" "), exhaustive: false)
    it_parses "case / /\nwhen / /\n/ /\nelse\n/ /\nend", Case.new(regex(" "), [When.new([regex(" ")] of ASTNode, regex(" "))], regex(" "), exhaustive: false)

    it_parses "case 1; when 1 then 2; else; 3; end", Case.new(1.int32, [When.new([1.int32] of ASTNode, 2.int32)], 3.int32, exhaustive: false)
    it_parses "case 1; when x then 2; else; 3; end", Case.new(1.int32, [When.new(["x".call] of ASTNode, 2.int32)], 3.int32, exhaustive: false)
    it_parses "case 1\nwhen 1\n2\nend\nif a\nend", [Case.new(1.int32, [When.new([1.int32] of ASTNode, 2.int32)], else: nil, exhaustive: false), If.new("a".call)]
    it_parses "case\n1\nwhen 1\n2\nend\nif a\nend", [Case.new(1.int32, [When.new([1.int32] of ASTNode, 2.int32)], else: nil, exhaustive: false), If.new("a".call)]

    it_parses "case 1\nwhen .foo\n2\nend", Case.new(1.int32, [When.new([Call.new(ImplicitObj.new, "foo")] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .responds_to?(:foo)\n2\nend", Case.new(1.int32, [When.new([RespondsTo.new(ImplicitObj.new, "foo")] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .is_a?(T)\n2\nend", Case.new(1.int32, [When.new([IsA.new(ImplicitObj.new, "T".path)] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .as(T)\n2\nend", Case.new(1.int32, [When.new([Cast.new(ImplicitObj.new, "T".path)] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .as?(T)\n2\nend", Case.new(1.int32, [When.new([NilableCast.new(ImplicitObj.new, "T".path)] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .!()\n2\nend", Case.new(1.int32, [When.new([Not.new(ImplicitObj.new)] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo.bar\n2\nend", Case.new(1.int32, [When.new([Call.new(Call.new(ImplicitObj.new, "foo"), "bar")] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo[0]\n2\nend", Case.new(1.int32, [When.new([Call.new(Call.new(ImplicitObj.new, "foo"), "[]", 0.int32)] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo.is_a?(T)\n2\nend", Case.new(1.int32, [When.new([IsA.new(Call.new(ImplicitObj.new, "foo"), "T".path)] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo.!\n2\nend", Case.new(1.int32, [When.new([Not.new(Call.new(ImplicitObj.new, "foo"))] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .!.foo\n2\nend", Case.new(1.int32, [When.new([Call.new(Not.new(ImplicitObj.new), "foo")] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo > 2\n3\nend", Case.new(1.int32, [When.new([Call.new(Call.new(ImplicitObj.new, "foo"), ">", 2.int32)] of ASTNode, 3.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo + 2 * 3\n4\nend", Case.new(1.int32, [When.new([Call.new(Call.new(ImplicitObj.new, "foo"), "+", Call.new(2.int32, "*", 3.int32))] of ASTNode, 4.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo * 2 + 3\n4\nend", Case.new(1.int32, [When.new([Call.new(Call.new(Call.new(ImplicitObj.new, "foo"), "*", 2.int32), "+", 3.int32)] of ASTNode, 4.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo && bar\n2\nend", Case.new(1.int32, [When.new([And.new(Call.new(ImplicitObj.new, "foo"), "bar".call)] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo || bar\n2\nend", Case.new(1.int32, [When.new([Or.new(Call.new(ImplicitObj.new, "foo"), "bar".call)] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo > 2, .bar < 3\n4\nend", Case.new(1.int32, [When.new([Call.new(Call.new(ImplicitObj.new, "foo"), ">", 2.int32), Call.new(Call.new(ImplicitObj.new, "bar"), "<", 3.int32)] of ASTNode, 4.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .foo > 2 then 3\nend", Case.new(1.int32, [When.new([Call.new(Call.new(ImplicitObj.new, "foo"), ">", 2.int32)] of ASTNode, 3.int32)], else: nil, exhaustive: false)
    it_parses "case 1\nwhen .> 2\n3\nend", Case.new(1.int32, [When.new([Call.new(ImplicitObj.new, ">", 2.int32)] of ASTNode, 3.int32)], else: nil, exhaustive: false)
    it_parses "foo = 1\ncase 2\nwhen .foo + 3\n4\nend", [Assign.new("foo".var, 1.int32), Case.new(2.int32, [When.new([Call.new(Call.new(ImplicitObj.new, "foo"), "+", 3.int32)] of ASTNode, 4.int32)], else: nil, exhaustive: false)] of ASTNode
    it_parses "case {1, 2}\nwhen {.foo.bar, .baz > 3}\n4\nend", Case.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode), [When.new([TupleLiteral.new([Call.new(Call.new(ImplicitObj.new, "foo"), "bar"), Call.new(Call.new(ImplicitObj.new, "baz"), ">", 3.int32)] of ASTNode)] of ASTNode, 4.int32)], else: nil, exhaustive: false)
    it_parses "foo = 1\n[2].map &.foo + 3", [Assign.new("foo".var, 1.int32), Call.new(Call.new(([2.int32] of ASTNode).array, "map", block: Block.new(["__arg0".var], Call.new("__arg0".var, "foo"))), "+", 3.int32)] of ASTNode
    assert_syntax_error "case 1\nwhen .foo.bar += 2\n3\nend", "expected a call on the implicit object of the case expression"
    assert_syntax_error "case 1\nwhen .foo : Int32\n2\nend", "expected a call on the implicit object of the case expression"
    assert_syntax_error "case 1\nwhen .foo = 2\n3\nend", "expecting ',', ';' or '\\n'"
    assert_syntax_error "case 1\nwhen .foo..2\n3\nend", "expecting ',', ';' or '\\n'"
    assert_syntax_error "case 1\nwhen .foo ? 2 : 3\n4\nend", "expecting ',', ';' or '\\n'"
    assert_syntax_error "case 1\nwhen .foo > .bar\n2\nend", "unexpected token: \".\""
    assert_syntax_error "case 1\nwhen .foo(.bar)\n2\nend", "unterminated call"
    assert_syntax_error "case 1\nin .foo.bar?; 2; end", "expression of exhaustive case (case ... in) must be a constant"
    assert_syntax_error "case 1\nin .foo? && bar; 2; end", "expression of exhaustive case (case ... in) must be a constant"
    assert_syntax_error "case {1, 2}\nin .foo.bar?; 3; end", "expression of exhaustive case (case ... in) must be a constant"
    assert_syntax_error "case {1, 2}\nin {.foo.bar?, Int32}; 3; end", "expression of exhaustive case (case ... in) must be a constant"
    it_parses "case {1, 2}\nin .foo; 3; end", Case.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode), [When.new([Call.new(ImplicitObj.new, "foo")] of ASTNode, 3.int32)], else: nil, exhaustive: true)
    it_parses "case {1, 2}\nin .nil?; 3; end", Case.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode), [When.new([IsA.new(ImplicitObj.new, Path.global("Nil"), nil_check: true)] of ASTNode, 3.int32)], else: nil, exhaustive: true)
    it_parses "case a\nwhen .b\n/ /\nelse\n/ /\nend", Case.new("a".call, [When.new([Call.new(ImplicitObj.new, "b")] of ASTNode, RegexLiteral.new(StringLiteral.new(" ")))], RegexLiteral.new(StringLiteral.new(" ")), exhaustive: false)
    it_parses "case when 1\n2\nend", Case.new(nil, [When.new([1.int32] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case \nwhen 1\n2\nend", Case.new(nil, [When.new([1.int32] of ASTNode, 2.int32)], else: nil, exhaustive: false)
    it_parses "case {1, 2}\nwhen {3, 4}\n5\nend", Case.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode), [When.new([TupleLiteral.new([3.int32, 4.int32] of ASTNode)] of ASTNode, 5.int32)], else: nil, exhaustive: false)
    it_parses "case {1, 2}\nwhen {3, 4}, {5, 6}\n7\nend", Case.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode), [When.new([TupleLiteral.new([3.int32, 4.int32] of ASTNode), TupleLiteral.new([5.int32, 6.int32] of ASTNode)] of ASTNode, 7.int32)], else: nil, exhaustive: false)
    it_parses "case {1, 2}\nwhen {.foo, .bar}\n5\nend", Case.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode), [When.new([TupleLiteral.new([Call.new(ImplicitObj.new, "foo"), Call.new(ImplicitObj.new, "bar")] of ASTNode)] of ASTNode, 5.int32)], else: nil, exhaustive: false)
    it_parses "case {1, 2}\nwhen foo\n5\nend", Case.new(TupleLiteral.new([1.int32, 2.int32] of ASTNode), [When.new(["foo".call] of ASTNode, 5.int32)], else: nil, exhaustive: false)
    it_parses "case a\nwhen b\n1 / 2\nelse\n1 / 2\nend", Case.new("a".call, [When.new(["b".call] of ASTNode, Call.new(1.int32, "/", 2.int32))], Call.new(1.int32, "/", 2.int32), exhaustive: false)
    it_parses "case a\nwhen b\n/ /\n\nelse\n/ /\nend", Case.new("a".call, [When.new(["b".call] of ASTNode, RegexLiteral.new(StringLiteral.new(" ")))], RegexLiteral.new(StringLiteral.new(" ")), exhaustive: false)
    assert_syntax_error "case {1, 2}; when {3}; 4; end", "wrong number of tuple elements (given 1, expected 2)", 1, 19
    it_parses "case 1; end", Case.new(1.int32, [] of When, else: nil, exhaustive: false)
    it_parses "case foo; end", Case.new("foo".call, [] of When, else: nil, exhaustive: false)
    it_parses "case\nend", Case.new(nil, [] of When, else: nil, exhaustive: false)
    it_parses "case;end", Case.new(nil, [] of When, else: nil, exhaustive: false)
    it_parses "case 1\nelse\n2\nend", Case.new(1.int32, [] of When, 2.int32, exhaustive: false)
    it_parses "a = 1\ncase 1\nwhen a then 1\nend", [Assign.new("a".var, 1.int32), Case.new(1.int32, [When.new(["a".var] of ASTNode, 1.int32)], else: nil, exhaustive: false)] of ASTNode
    it_parses "case\nwhen true\n1\nend", Case.new(nil, [When.new([true.bool] of ASTNode, 1.int32)] of When, else: nil, exhaustive: false)
    it_parses "case;when true;1;end", Case.new(nil, [When.new([true.bool] of ASTNode, 1.int32)] of When, else: nil, exhaustive: false)

    it_parses "case 1\nin Int32; 2; end", Case.new(1.int32, [When.new(["Int32".path] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case 1\nin Int32.class; 2; end", Case.new(1.int32, [When.new([Call.new("Int32".path, "class")] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case 1\nin Foo(Int32); 2; end", Case.new(1.int32, [When.new([Generic.new("Foo".path, ["Int32".path] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case 1\nin false; 2; end", Case.new(1.int32, [When.new([false.bool] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case 1\nin true; 2; end", Case.new(1.int32, [When.new([true.bool] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case 1\nin nil; 2; end", Case.new(1.int32, [When.new([NilLiteral.new] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case 1\nin .bar?; 2; end", Case.new(1.int32, [When.new([Call.new(ImplicitObj.new, "bar?")] of ASTNode, 2.int32)], else: nil, exhaustive: true)

    it_parses "case {1}\nin {Int32}; 2; end", Case.new(TupleLiteral.new([1.int32] of ASTNode), [When.new([TupleLiteral.new(["Int32".path] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case {1}\nin {Int32.class}; 2; end", Case.new(TupleLiteral.new([1.int32] of ASTNode), [When.new([TupleLiteral.new([Call.new("Int32".path, "class")] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case {1}\nin {Foo(Int32)}; 2; end", Case.new(TupleLiteral.new([1.int32] of ASTNode), [When.new([TupleLiteral.new([Generic.new("Foo".path, ["Int32".path] of ASTNode)] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case {1}\nin {false}; 2; end", Case.new(TupleLiteral.new([1.int32] of ASTNode), [When.new([TupleLiteral.new([false.bool] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case {1}\nin {true}; 2; end", Case.new(TupleLiteral.new([1.int32] of ASTNode), [When.new([TupleLiteral.new([true.bool] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case {1}\nin {nil}; 2; end", Case.new(TupleLiteral.new([1.int32] of ASTNode), [When.new([TupleLiteral.new([NilLiteral.new] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case {1}\nin {.bar?}; 2; end", Case.new(TupleLiteral.new([1.int32] of ASTNode), [When.new([TupleLiteral.new([Call.new(ImplicitObj.new, "bar?")] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)
    it_parses "case {1}\nin {_}; 2; end", Case.new(TupleLiteral.new([1.int32] of ASTNode), [When.new([TupleLiteral.new([Underscore.new] of ASTNode)] of ASTNode, 2.int32)], else: nil, exhaustive: true)

    assert_syntax_error "case 1\nin Int32; 2; when 2", "expected 'in', not 'when'"
    assert_syntax_error "case 1\nwhen Int32; 2; in 2", "expected 'when', not 'in'"
    assert_syntax_error "case 1\nin Int32; 2; else", "exhaustive case (case ... in) doesn't allow an 'else'"
    assert_syntax_error "case 1\nin 1; 2", "expression of exhaustive case (case ... in) must be a constant (like `IO::Memory`), a generic (like `Array(Int32)`), a bool literal (true or false), a nil literal (nil) or a question method (like `.red?`)"
    assert_syntax_error "case 1\nin .nil?; 2", "expression of exhaustive case (case ... in) must be a constant (like `IO::Memory`), a generic (like `Array(Int32)`), a bool literal (true or false), a nil literal (nil) or a question method (like `.red?`)"
    assert_syntax_error "case 1\nin _;", "'when _' is not supported"

    atomic_methods = Crystal::Parser::AtomicWithMethodCheck.join(", ")
    assert_syntax_error "case 1\nwhen .=(2)", "expecting any of these tokens: #{atomic_methods} (not '=')"
    assert_syntax_error "case 1\nwhen .+=(2)", "expecting any of these tokens: #{atomic_methods} (not '+=')"
    assert_syntax_error "case 1\nwhen .&&(2)", "expecting any of these tokens: #{atomic_methods} (not '&&')"

    it_parses "case 1; when 2 then /foo/; end", Case.new(1.int32, [When.new([2.int32] of ASTNode, RegexLiteral.new("foo".string))], else: nil, exhaustive: false)

    it_parses "select\nwhen foo\n2\nend", Select.new([When.new("foo".call, 2.int32)])
    it_parses "select\nwhen foo\n2\nwhen bar\n4\nend", Select.new([When.new("foo".call, 2.int32), When.new("bar".call, 4.int32)])
    it_parses "select\nwhen foo\n2\nelse\n3\nend", Select.new([When.new("foo".call, 2.int32)], 3.int32)

    assert_syntax_error "select\nwhen 1\n2\nend", "invalid select when expression: must be an assignment or call"

    it_parses "def foo(x); end; x", [Def.new("foo", ["x".arg]), "x".call]
    it_parses "def foo; / /; end", Def.new("foo", body: regex(" "))

    it_parses "\"foo\#{bar}baz\"", StringInterpolation.new(["foo".string, "bar".call, "baz".string] of ASTNode)
    it_parses "qux \"foo\#{bar do end}baz\"", Call.new("qux", StringInterpolation.new(["foo".string, Call.new("bar", block: Block.new), "baz".string] of ASTNode))
    it_parses "\"\#{1\n}\"", StringInterpolation.new([1.int32] of ASTNode)

    # When interpolating a string we don't necessarily need interpolation.
    # This is useful for example when interpolating __FILE__ and __DIR__
    it_parses "\"foo\#{\"bar\"}baz\"", "foobarbaz".string

    it_parses "lib LibFoo\nend\nif true\nend", [LibDef.new("LibFoo".path), If.new(true.bool)]

    it_parses "foo(\n1\n)", Call.new("foo", 1.int32)

    it_parses "a = 1\nfoo - a", [Assign.new("a".var, 1.int32), Call.new("foo".call, "-", "a".var)]
    it_parses "a = 1\nfoo -a", [Assign.new("a".var, 1.int32), Call.new("foo", Call.new("a".var, "-"))]

    it_parses "a : Foo", TypeDeclaration.new("a".var, "Foo".path)
    it_parses "a : Foo | Int32", TypeDeclaration.new("a".var, Crystal::Union.new(["Foo".path, "Int32".path] of ASTNode))
    it_parses "@a : Foo", TypeDeclaration.new("@a".instance_var, "Foo".path)
    it_parses "@a : Foo | Int32", TypeDeclaration.new("@a".instance_var, Crystal::Union.new(["Foo".path, "Int32".path] of ASTNode))
    it_parses "@@a : Foo", TypeDeclaration.new("@@a".class_var, "Foo".path)

    it_parses "a : Foo = 1", TypeDeclaration.new("a".var, "Foo".path, 1.int32)
    it_parses "@a : Foo = 1", TypeDeclaration.new("@a".instance_var, "Foo".path, 1.int32)
    it_parses "@@a : Foo = 1", TypeDeclaration.new("@@a".class_var, "Foo".path, 1.int32)

    it_parses "FOO : Int64 = 1", TypeDeclaration.new("FOO".path, "Int64".path, 1.int32)
    it_parses "FOO : Foo::Bar = 1", TypeDeclaration.new("FOO".path, Path.new(["Foo", "Bar"]), 1.int32)
    it_parses "Foo::BAR : Int64 = 1", TypeDeclaration.new(Path.new(["Foo", "BAR"]), "Int64".path, 1.int32)
    it_parses "::FOO : Int64 = 1", TypeDeclaration.new("FOO".path(global: true), "Int64".path, 1.int32)
    it_parses "::Foo::BAR : Int64 = 1", TypeDeclaration.new(Path.new(["Foo", "BAR"], global: true), "Int64".path, 1.int32)
    assert_syntax_warning "FOO: Int64 = 1", "space required before colon in type declaration (run `crystal tool format` to fix this)"
    assert_syntax_warning "::FOO: Int64 = 1", "space required before colon in type declaration (run `crystal tool format` to fix this)"
    assert_syntax_error "FOO : Int64", "expected '=' for constant type declaration"
    assert_syntax_error "::FOO : Int64", "expected '=' for constant type declaration"

    it "computes name_size for a TypeDeclaration whose var is a Path (#13443)" do
      Parser.parse("FOO : Int64 = 1").as(TypeDeclaration).name_size.should eq("FOO".size)
      Parser.parse("Foo::BAR : Int64 = 1").as(TypeDeclaration).name_size.should eq("Foo::BAR".size)
      Parser.parse("::FOO : Int64 = 1").as(TypeDeclaration).name_size.should eq("::FOO".size)
    end

    it_parses "Foo?", Generic.new("Union".path(global: true), ["Foo".path, "Nil".path(global: true)] of ASTNode)
    it_parses "a : Foo*", TypeDeclaration.new("a".var, Generic.new("Pointer".path(global: true), ["Foo".path] of ASTNode, suffix: Generic::Suffix::Asterisk))
    it_parses "a : Foo[12]", TypeDeclaration.new("a".var, Generic.new("StaticArray".path(global: true), ["Foo".path, 12.int32] of ASTNode, suffix: Generic::Suffix::Bracket))

    it_parses "Foo()?", Generic.new("Union".path(global: true), [Generic.new("Foo".path, [] of ASTNode), "Nil".path(global: true)] of ASTNode)
    it_parses "a : Foo()*", TypeDeclaration.new("a".var, Generic.new("Pointer".path(global: true), [Generic.new("Foo".path, [] of ASTNode)] of ASTNode, suffix: Generic::Suffix::Asterisk))
    it_parses "a : Foo()[12]", TypeDeclaration.new("a".var, Generic.new("StaticArray".path(global: true), [Generic.new("Foo".path, [] of ASTNode), 12.int32] of ASTNode, suffix: Generic::Suffix::Bracket))

    it_parses "a = uninitialized Foo; a", [UninitializedVar.new("a".var, "Foo".path), "a".var]
    it_parses "@a = uninitialized Foo", UninitializedVar.new("@a".instance_var, "Foo".path)
    it_parses "@@a = uninitialized Foo", UninitializedVar.new("@@a".class_var, "Foo".path)

    it_parses "()", Expressions.new([Nop.new] of ASTNode)
    it_parses "(1; 2; 3)", [1.int32, 2.int32, 3.int32] of ASTNode

    it_parses "begin; rescue; end", ExceptionHandler.new(Nop.new, [Rescue.new])
    it_parses "begin; 1; rescue; 2; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32)])
    it_parses "begin; 1; ensure; 2; end", ExceptionHandler.new(1.int32, ensure: 2.int32)
    it_parses "begin\n1\nensure\n2\nend", ExceptionHandler.new(1.int32, ensure: 2.int32)
    it_parses "begin; 1; rescue Foo; 2; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32, ["Foo".path] of ASTNode)])
    it_parses "begin; 1; rescue ::Foo; 2; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32, [Path.global("Foo")] of ASTNode)])
    it_parses "begin; 1; rescue Foo | Bar; 2; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32, ["Foo".path, "Bar".path] of ASTNode)])
    it_parses "begin; 1; rescue ::Foo | ::Bar; 2; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32, [Path.global("Foo"), Path.global("Bar")] of ASTNode)])
    it_parses "begin; 1; rescue ex : Foo | Bar; 2; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32, ["Foo".path, "Bar".path] of ASTNode, "ex")])
    it_parses "begin; 1; rescue ex : ::Foo | ::Bar; 2; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32, [Path.global("Foo"), Path.global("Bar")] of ASTNode, "ex")])
    it_parses "begin; 1; rescue ex; 2; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32, nil, "ex")])
    it_parses "begin; 1; rescue; 2; else; 3; end", ExceptionHandler.new(1.int32, [Rescue.new(2.int32)], 3.int32)
    it_parses "begin; 1; rescue ex; 2; end; ex", [ExceptionHandler.new(1.int32, [Rescue.new(2.int32, nil, "ex")]), "ex".var]
    it_parses "begin; begin; ensure; end; end", [Expressions.new([ExceptionHandler.new(Nop.new, ensure: Nop.new)] of ASTNode)]
    it_parses "begin; begin; ensure; end; rescue; end", [ExceptionHandler.new(ExceptionHandler.new(Nop.new, ensure: Nop.new), rescues: [Rescue.new])]

    it_parses "def foo(); 1; rescue; 2; end", Def.new("foo", body: ExceptionHandler.new(1.int32, [Rescue.new(2.int32)]))

    it_parses "1.tap do; 1; rescue; 2; end", Call.new(1.int32, "tap", block: Block.new(body: ExceptionHandler.new(1.int32, [Rescue.new(2.int32)])))
    it_parses "-> do; 1; rescue; 2; end", ProcLiteral.new(Def.new("->", body: ExceptionHandler.new(1.int32, [Rescue.new(2.int32)])))
    it_parses "1.tap do |x|; 1; rescue; x; end", Call.new(1.int32, "tap", block: Block.new(["x".var], body: ExceptionHandler.new(1.int32, [Rescue.new("x".var)])))

    it_parses "1 rescue 2", ExceptionHandler.new(1.int32, [Rescue.new(2.int32)])
    it_parses "1 rescue 2 ensure 3", ExceptionHandler.new(1.int32, [Rescue.new(2.int32)], ensure: 3.int32)
    it_parses "begin; 1; rescue; 2; end ensure 3", ExceptionHandler.new(1.int32, [Rescue.new(2.int32)], ensure: 3.int32)
    it_parses "x = 1 rescue 2", Assign.new("x".var, ExceptionHandler.new(1.int32, [Rescue.new(2.int32)]))
    it_parses "x = 1 ensure 2", Assign.new("x".var, ExceptionHandler.new(1.int32, ensure: 2.int32))
    it_parses "x = 1 rescue 2 ensure 3", Assign.new("x".var, ExceptionHandler.new(1.int32, [Rescue.new(2.int32)], ensure: 3.int32))
    it_parses "x = begin; 1; rescue; 2; end ensure 3", Assign.new("x".var, ExceptionHandler.new(1.int32, [Rescue.new(2.int32)], ensure: 3.int32))
    it_parses "a = 1; a rescue a", [Assign.new("a".var, 1.int32), ExceptionHandler.new("a".var, [Rescue.new("a".var)])]
    it_parses "a = 1; yield a rescue a", [Assign.new("a".var, 1.int32), ExceptionHandler.new(Yield.new(["a".var] of ASTNode), [Rescue.new("a".var)])]

    it_parses "1 ensure 2", ExceptionHandler.new(1.int32, ensure: 2.int32)
    it_parses "1 rescue 2", ExceptionHandler.new(1.int32, [Rescue.new(2.int32)])

    it_parses "foo ensure 2", ExceptionHandler.new("foo".call, ensure: 2.int32)
    it_parses "foo rescue 2", ExceptionHandler.new("foo".call, [Rescue.new(2.int32)])

    it_parses "a = 1; a ensure a", [Assign.new("a".var, 1.int32), ExceptionHandler.new("a".var, ensure: "a".var)]
    it_parses "a = 1; yield a ensure a", [Assign.new("a".var, 1.int32), ExceptionHandler.new(Yield.new(["a".var] of ASTNode), ensure: "a".var)]

    it_parses "1 <= 2 <= 3", Call.new(Call.new(1.int32, "<=", 2.int32), "<=", 3.int32)
    it_parses "1 == 2 == 3 == 4", Call.new(Call.new(Call.new(1.int32, "==", 2.int32), "==", 3.int32), "==", 4.int32)

    it_parses "-> do end", ProcLiteral.new
    it_parses "-> { }", ProcLiteral.new
    it_parses "->() { }", ProcLiteral.new
    it_parses "->(x : Int32) { }", ProcLiteral.new(Def.new("->", [Arg.new("x", restriction: "Int32".path)]))
    it_parses "->(x : Int32) { x }", ProcLiteral.new(Def.new("->", [Arg.new("x", restriction: "Int32".path)], "x".var))
    it_parses "->(x) { x }", ProcLiteral.new(Def.new("->", [Arg.new("x")], "x".var))
    it_parses "x = 1; ->{ x }", [Assign.new("x".var, 1.int32), ProcLiteral.new(Def.new("->", body: "x".var))]
    it_parses "f ->{ a do\n end\n }", Call.new("f", ProcLiteral.new(Def.new("->", body: Call.new("a", block: Block.new))))

    it_parses "-> : Int32 { }", ProcLiteral.new(Def.new("->", return_type: "Int32".path))
    it_parses "->\n:\nInt32\n{\n}", ProcLiteral.new(Def.new("->", return_type: "Int32".path))
    it_parses "->() : Int32 { }", ProcLiteral.new(Def.new("->", return_type: "Int32".path))
    it_parses "->() : Int32 do end", ProcLiteral.new(Def.new("->", return_type: "Int32".path))
    it_parses "->(x : Int32) : Int32 { }", ProcLiteral.new(Def.new("->", [Arg.new("x", restriction: "Int32".path)], return_type: "Int32".path))

    assert_syntax_error "-> :Int32 { }", "a space is mandatory between ':' and return type"
    assert_syntax_error "->() :Int32 { }", "a space is mandatory between ':' and return type"

    %w(foo foo= foo? foo!).each do |method|
      it_parses "->#{method}", ProcPointer.new(nil, method)
      it_parses "foo = 1; ->foo.#{method}", [Assign.new("foo".var, 1.int32), ProcPointer.new("foo".var, method)]
      it_parses "->Foo.#{method}", ProcPointer.new("Foo".path, method)
      it_parses "->@foo.#{method}", ProcPointer.new("@foo".instance_var, method)
      it_parses "->@@foo.#{method}", ProcPointer.new("@@foo".class_var, method)
      it_parses "->::#{method}", ProcPointer.new(nil, method, global: true)
      it_parses "->::Foo.#{method}", ProcPointer.new(Path.global("Foo"), method)
    end

    assert_syntax_error "->::foo.foo", "ProcPointer of local variable cannot be global"
    assert_syntax_error "->::@foo.foo", "ProcPointer of instance variable cannot be global"
    assert_syntax_error "->::@@foo.foo", "ProcPointer of class variable cannot be global"

    it_parses "->Foo::Bar::Baz.foo", ProcPointer.new(["Foo", "Bar", "Baz"].path, "foo")
    it_parses "->foo(Int32, Float64)", ProcPointer.new(nil, "foo", ["Int32".path, "Float64".path] of ASTNode)
    it_parses "foo = 1; ->foo.bar(Int32)", [Assign.new("foo".var, 1.int32), ProcPointer.new("foo".var, "bar", ["Int32".path] of ASTNode)]
    it_parses "->foo(Void*)", ProcPointer.new(nil, "foo", ["Void".path.pointer_of] of ASTNode)
    it_parses "call ->foo", Call.new("call", ProcPointer.new(nil, "foo"))
    it_parses "[] of ->\n", ArrayLiteral.new(of: ProcNotation.new)

    it_parses "foo &->bar", Call.new("foo", block_arg: ProcPointer.new(nil, "bar"))

    it_parses "foo.bar = {} of Int32 => Int32", Call.new("foo".call, "bar=", HashLiteral.new(of: HashLiteral::Entry.new("Int32".path, "Int32".path)))

    it_parses "alias Foo = Bar", Alias.new("Foo".path, "Bar".path)
    it_parses "alias Foo::Bar = Baz", Alias.new(Path.new("Foo", "Bar"), "Baz".path)
    assert_syntax_error "alias Foo?"

    it_parses "def foo\n1\nend\nif 1\nend", [Def.new("foo", body: 1.int32), If.new(1.int32)] of ASTNode

    assert_syntax_error "1 as Bar"
    assert_syntax_error "1 as? Bar"

    it_parses "1.as Bar", Cast.new(1.int32, "Bar".path)
    it_parses "1.as(Bar)", Cast.new(1.int32, "Bar".path)
    it_parses "foo.as(Bar)", Cast.new("foo".call, "Bar".path)
    it_parses "foo.bar.as(Bar)", Cast.new(Call.new("foo".call, "bar"), "Bar".path)
    it_parses "call(foo.as Bar, Baz)", Call.new("call", args: [Cast.new("foo".call, "Bar".path), "Baz".path] of ASTNode)

    it_parses "as(Bar)", Cast.new(Var.new("self"), "Bar".path)

    it_parses "1.as? Bar", NilableCast.new(1.int32, "Bar".path)
    it_parses "1.as?(Bar)", NilableCast.new(1.int32, "Bar".path)
    it_parses "as?(Bar)", NilableCast.new(Var.new("self"), "Bar".path)

    it_parses "typeof(1)", TypeOf.new([1.int32] of ASTNode)

    # #10521
    it_parses "typeof(a = 1); a", [TypeOf.new([Assign.new("a".var, 1.int32)] of ASTNode), "a".call]

    it_parses "puts ~1", Call.new("puts", Call.new(1.int32, "~"))

    it_parses "foo\n.bar", Call.new("foo".call, "bar")
    it_parses "foo\n   .bar", Call.new("foo".call, "bar")
    it_parses "foo\n\n  .bar", Call.new("foo".call, "bar")
    it_parses "foo\n  #comment\n  .bar", Call.new("foo".call, "bar")

    it_parses "{1}", TupleLiteral.new([1.int32] of ASTNode)
    it_parses "{1, 2, 3}", TupleLiteral.new([1.int32, 2.int32, 3.int32] of ASTNode)
    it_parses "{A::B}", TupleLiteral.new([Path.new("A", "B")] of ASTNode)
    it_parses "{\n1,\n2\n}", TupleLiteral.new([1.int32, 2.int32] of ASTNode)
    it_parses "{\n1\n}", TupleLiteral.new([1.int32] of ASTNode)
    it_parses "{\n{1}\n}", TupleLiteral.new([TupleLiteral.new([1.int32] of ASTNode)] of ASTNode)
    it_parses %({"".id}), TupleLiteral.new([Call.new("".string, "id")] of ASTNode)

    it_parses "foo { a = 1 }; a", [Call.new("foo", block: Block.new(body: Assign.new("a".var, 1.int32))), "a".call] of ASTNode

    it_parses "foo.bar(1).baz", Call.new(Call.new("foo".call, "bar", 1.int32), "baz")

    it_parses "b.c ||= 1", OpAssign.new(Call.new("b".call, "c"), "||", 1.int32)
    it_parses "b.c &&= 1", OpAssign.new(Call.new("b".call, "c"), "&&", 1.int32)

    it_parses "a = 1; class Foo; @x = a; end", [Assign.new("a".var, 1.int32), ClassDef.new("Foo".path, Assign.new("@x".instance_var, "a".call))]

    it_parses "@[Foo]", Annotation.new("Foo".path)
    it_parses "@[Foo()]", Annotation.new("Foo".path)
    it_parses "@[Foo(1)]", Annotation.new("Foo".path, [1.int32] of ASTNode)
    it_parses "@[Foo(\"hello\")]", Annotation.new("Foo".path, ["hello".string] of ASTNode)
    it_parses "@[Foo(1, foo: 2)]", Annotation.new("Foo".path, [1.int32] of ASTNode, [NamedArgument.new("foo", 2.int32)])
    it_parses "@[Foo(1, foo: 2\n)]", Annotation.new("Foo".path, [1.int32] of ASTNode, [NamedArgument.new("foo", 2.int32)])
    it_parses "@[Foo(\n1, foo: 2\n)]", Annotation.new("Foo".path, [1.int32] of ASTNode, [NamedArgument.new("foo", 2.int32)])
    it_parses "@[Foo::Bar]", Annotation.new(Path.new("Foo", "Bar"))

    assert_syntax_error "@[Foo(\"\": 1)]"

    it_parses "lib LibC\n@[Bar]; end", LibDef.new("LibC".path, Annotation.new("Bar".path))

    it_parses "Foo(_)", Generic.new("Foo".path, [Underscore.new] of ASTNode)

    it_parses "{% if true %}\n{% end %}\n{% if true %}\n{% end %}", [MacroIf.new(true.bool, MacroLiteral.new("\n")), MacroIf.new(true.bool, MacroLiteral.new("\n"))] of ASTNode
    it_parses "fun foo : Int32; 1; end; 2", [FunDef.new("foo", return_type: "Int32".path, body: 1.int32), 2.int32]

    it_parses "[] of ->;", ArrayLiteral.new([] of ASTNode, ProcNotation.new)
    it_parses "[] of ->\n1", [ArrayLiteral.new([] of ASTNode, ProcNotation.new), 1.int32]

    it_parses "def foo(x, *y); 1; end", Def.new("foo", [Arg.new("x"), Arg.new("y")], 1.int32, splat_index: 1)
    it_parses "macro foo(x, *y);end", Macro.new("foo", [Arg.new("x"), Arg.new("y")], body: Expressions.new, splat_index: 1)

    it_parses "def foo(x = 1, *y); 1; end", Def.new("foo", [Arg.new("x", 1.int32), Arg.new("y")], 1.int32, splat_index: 1)
    it_parses "def foo(x, *y : Int32); 1; end", Def.new("foo", [Arg.new("x"), Arg.new("y", restriction: "Int32".path)], 1.int32, splat_index: 1)
    it_parses "def foo(*y : *T); 1; end", Def.new("foo", [Arg.new("y", restriction: "T".path.splat)], 1.int32, splat_index: 0)

    it_parses "foo *bar", Call.new("foo", "bar".call.splat)
    it_parses "foo(*bar)", Call.new("foo", "bar".call.splat)
    it_parses "foo x, *bar", Call.new("foo", "x".call, "bar".call.splat)
    it_parses "foo(x, *bar, *baz, y)", Call.new("foo", ["x".call, "bar".call.splat, "baz".call.splat, "y".call] of ASTNode)
    it_parses "foo.bar=(*baz)", Call.new("foo".call, "bar=", "baz".call.splat)
    it_parses "foo.bar= *baz", Call.new("foo".call, "bar=", "baz".call.splat)
    it_parses "foo.bar = (1).abs", Call.new("foo".call, "bar=", Call.new(Expressions.new([1.int32] of ASTNode), "abs"))
    it_parses "foo[*baz]", Call.new("foo".call, "[]", "baz".call.splat)
    it_parses "foo[*baz] = 1", Call.new("foo".call, "[]=", ["baz".call.splat, 1.int32] of ASTNode)

    it_parses "foo **bar", Call.new("foo", DoubleSplat.new("bar".call))
    it_parses "foo(**bar)", Call.new("foo", DoubleSplat.new("bar".call))

    it_parses "foo 1, **bar", Call.new("foo", [1.int32, DoubleSplat.new("bar".call)] of ASTNode)
    it_parses "foo(1, **bar)", Call.new("foo", [1.int32, DoubleSplat.new("bar".call)] of ASTNode)

    it_parses "foo 1, **bar, &block", Call.new("foo", args: [1.int32, DoubleSplat.new("bar".call)] of ASTNode, block_arg: "block".call)
    it_parses "foo(1, **bar, &block)", Call.new("foo", args: [1.int32, DoubleSplat.new("bar".call)] of ASTNode, block_arg: "block".call)

    assert_syntax_error "foo **bar, 1", "argument not allowed after double splat"
    assert_syntax_error "foo(**bar, 1)", "argument not allowed after double splat"

    assert_syntax_error "foo **bar, *x", "splat not allowed after double splat"
    assert_syntax_error "foo(**bar, *x)", "splat not allowed after double splat"

    assert_syntax_error "foo **bar, out x", "out argument not allowed after double splat"
    assert_syntax_error "foo(**bar, out x)", "out argument not allowed after double splat"

    it_parses "private def foo; end", VisibilityModifier.new(Visibility::Private, Def.new("foo"))
    it_parses "protected def foo; end", VisibilityModifier.new(Visibility::Protected, Def.new("foo"))

    it_parses "`foo`", Call.new("`", "foo".string)
    it_parses "`foo\#{1}bar`", Call.new("`", StringInterpolation.new(["foo".string, 1.int32, "bar".string] of ASTNode))
    it_parses "`foo\\``", Call.new("`", "foo`".string)
    it_parses "%x(`which(foo)`)", Call.new("`", "`which(foo)`".string)

    it_parses "def `(cmd); 1; end", Def.new("`", ["cmd".arg], 1.int32)

    it_parses "def foo(bar = 1\n); 2; end", Def.new("foo", [Arg.new("bar", default_value: 1.int32)], 2.int32)

    it_parses "Set {1, 2, 3}", ArrayLiteral.new([1.int32, 2.int32, 3.int32] of ASTNode, name: "Set".path)
    it_parses "Set() {1, 2, 3}", ArrayLiteral.new([1.int32, 2.int32, 3.int32] of ASTNode, name: Generic.new("Set".path, [] of ASTNode))
    it_parses "Set(Int32) {1, 2, 3}", ArrayLiteral.new([1.int32, 2.int32, 3.int32] of ASTNode, name: Generic.new("Set".path, ["Int32".path] of ASTNode))

    describe "single splats inside container literals" do
      it_parses "{*1}", TupleLiteral.new([1.int32.splat] of ASTNode)
      it_parses "{*1, 2}", TupleLiteral.new([1.int32.splat, 2.int32] of ASTNode)
      it_parses "{1, *2}", TupleLiteral.new([1.int32, 2.int32.splat] of ASTNode)
      it_parses "{*1, *2}", TupleLiteral.new([1.int32.splat, 2.int32.splat] of ASTNode)
      it_parses "{1, *2, 3, *4, 5}", TupleLiteral.new([1.int32, 2.int32.splat, 3.int32, 4.int32.splat, 5.int32] of ASTNode)

      it_parses "[*1]", ArrayLiteral.new([1.int32.splat] of ASTNode)
      it_parses "[*1, 2]", ArrayLiteral.new([1.int32.splat, 2.int32] of ASTNode)
      it_parses "[1, *2]", ArrayLiteral.new([1.int32, 2.int32.splat] of ASTNode)
      it_parses "[*1, *2]", ArrayLiteral.new([1.int32.splat, 2.int32.splat] of ASTNode)
      it_parses "[1, *2, 3, *4, 5]", ArrayLiteral.new([1.int32, 2.int32.splat, 3.int32, 4.int32.splat, 5.int32] of ASTNode)

      it_parses "Set {*1, 2, *3}", ArrayLiteral.new([1.int32.splat, 2.int32, 3.int32.splat] of ASTNode, name: "Set".path)

      it_parses "[*[*[1]], *[2]]", ArrayLiteral.new([ArrayLiteral.new([ArrayLiteral.new([1.int32] of ASTNode).splat] of ASTNode).splat, ArrayLiteral.new([2.int32] of ASTNode).splat] of ASTNode)

      assert_syntax_error "{*1 => 2}"
      assert_syntax_error "{*a: 1}"
      assert_syntax_error "{1 => 2, *3}"
      assert_syntax_error "{a: 1, *2}"

      assert_syntax_error "case {*1}\nwhen {2}; 3; end", "splat is not allowed inside case expression"
      assert_syntax_error "case {1}\nwhen {*2}; 3; end"
      it_parses "case 1\nwhen {*2}; 3; end", Case.new(1.int32, [When.new([TupleLiteral.new([2.int32.splat] of ASTNode)] of ASTNode, 3.int32)], else: nil, exhaustive: false)

      it_parses "x = {*1}", Assign.new("x".var, TupleLiteral.new([1.int32.splat] of ASTNode))

      it_parses "{*1 * 2}", TupleLiteral.new([Call.new(1.int32, "*", 2.int32).splat] of ASTNode)
      it_parses "[*1 ** 2]", ArrayLiteral.new([Call.new(1.int32, "**", 2.int32).splat] of ASTNode)
      it_parses "Set {*{1} * 2}", ArrayLiteral.new([Call.new(TupleLiteral.new([1.int32] of ASTNode), "*", 2.int32).splat] of ASTNode, name: "Set".path)
    end

    it_parses "foo(Bar) { 1 }", Call.new("foo", args: ["Bar".path] of ASTNode, block: Block.new(body: 1.int32))
    it_parses "foo Bar { 1 }", Call.new("foo", args: [ArrayLiteral.new([1.int32] of ASTNode, name: "Bar".path)] of ASTNode)
    it_parses "foo(Bar { 1 })", Call.new("foo", args: [ArrayLiteral.new([1.int32] of ASTNode, name: "Bar".path)] of ASTNode)

    it_parses "\n\n__LINE__", 3.int32
    it_parses "__FILE__", "/foo/bar/baz.cr".string
    it_parses "__DIR__", "/foo/bar".string

    it_parses "def foo(x = __LINE__); end", Def.new("foo", args: [Arg.new("x", default_value: MagicConstant.new(:MAGIC_LINE))])
    it_parses "def foo(x = __FILE__); end", Def.new("foo", args: [Arg.new("x", default_value: MagicConstant.new(:MAGIC_FILE))])
    it_parses "def foo(x = __DIR__); end", Def.new("foo", args: [Arg.new("x", default_value: MagicConstant.new(:MAGIC_DIR))])

    it_parses "macro foo(x = __LINE__);end", Macro.new("foo", body: Expressions.new, args: [Arg.new("x", default_value: MagicConstant.new(:MAGIC_LINE))])

    it_parses "1 \\\n + 2", Call.new(1.int32, "+", 2.int32)
    it_parses "1\\\n + 2", Call.new(1.int32, "+", 2.int32)
    it_parses "1 \\\r\n + 2", Call.new(1.int32, "+", 2.int32)
    it_parses "1\\\r\n + 2", Call.new(1.int32, "+", 2.int32)

    it_parses %("hello " \\\n "world"), StringLiteral.new("hello world")
    it_parses %("hello "\\\n"world"), StringLiteral.new("hello world")
    it_parses %("hello " \\\r\n "world"), StringLiteral.new("hello world")
    it_parses %("hello "\\\r\n"world"), StringLiteral.new("hello world")
    it_parses %("hello \#{1}" \\\n "\#{2} world"), StringInterpolation.new(["hello ".string, 1.int32, 2.int32, " world".string] of ASTNode)
    it_parses %("hello \#{1}" \\\r\n "\#{2} world"), StringInterpolation.new(["hello ".string, 1.int32, 2.int32, " world".string] of ASTNode)
    it_parses "<<-HERE\nHello, mom! I am HERE.\nHER dress is beautiful.\nHE is OK.\n  HERESY\nHERE",
      "Hello, mom! I am HERE.\nHER dress is beautiful.\nHE is OK.\n  HERESY".string_interpolation
    it_parses "<<-HERE\n   One\n  Zero\n  HERE", " One\nZero".string_interpolation
    it_parses "<<-HERE\n   One \\n Two\n  Zero\n  HERE", " One \n Two\nZero".string_interpolation
    it_parses "<<-HERE\n   One\n\n  Zero\n  HERE", " One\n\nZero".string_interpolation
    it_parses "<<-HERE\n   One\n \n  Zero\n  HERE", " One\n\nZero".string_interpolation
    it_parses "<<-HERE\n   \#{1}One\n  \#{2}Zero\n  HERE", StringInterpolation.new([" ".string, 1.int32, "One\n".string, 2.int32, "Zero".string] of ASTNode)
    it_parses "<<-HERE\n  foo\#{1}bar\n   baz\n  HERE", StringInterpolation.new(["foo".string, 1.int32, "bar\n baz".string] of ASTNode)
    it_parses "<<-HERE\r\n   One\r\n  Zero\r\n  HERE", " One\r\nZero".string_interpolation
    it_parses "<<-HERE\r\n   One\r\n  Zero\r\n  HERE\r\n", " One\r\nZero".string_interpolation
    it_parses "<<-SOME\n  Sa\n  Se\n  SOME", "Sa\nSe".string_interpolation
    it_parses "<<-HERE\n  \#{1} \#{2}\n  HERE", StringInterpolation.new([1.int32, " ".string, 2.int32] of ASTNode)
    it_parses "<<-HERE\n  \#{1} \\n \#{2}\n  HERE", StringInterpolation.new([1.int32, " \n ".string, 2.int32] of ASTNode)
    it_parses "<<-HERE\nHERE", "".string_interpolation
    it_parses "<<-HERE1; <<-HERE2\nHERE1\nHERE2", ["".string_interpolation, "".string_interpolation] of ASTNode
    it_parses "<<-HERE1; <<-HERE2\nhere1\nHERE1\nHERE2", ["here1".string_interpolation, "".string_interpolation] of ASTNode
    it_parses "<<-HERE1; <<-HERE2\nHERE1\nhere2\nHERE2", ["".string_interpolation, "here2".string_interpolation] of ASTNode
    assert_syntax_error "<<-HERE\n   One\nwrong\n  Zero\n  HERE", "heredoc line must have an indent greater than or equal to 2", 3, 1
    assert_syntax_error "<<-HERE\n   One\n wrong\n  Zero\n  HERE", "heredoc line must have an indent greater than or equal to 2", 3, 1
    assert_syntax_error "<<-HERE\n   One\n \#{1}\n  Zero\n  HERE", "heredoc line must have an indent greater than or equal to 2", 3, 1
    assert_syntax_error "<<-HERE\n   One\n  \#{1}\n wrong\n  HERE", "heredoc line must have an indent greater than or equal to 2", 4, 1
    assert_syntax_error "<<-HERE\n   One\n  \#{1}\n wrong\#{1}\n  HERE", "heredoc line must have an indent greater than or equal to 2", 4, 1
    assert_syntax_error "<<-HERE\n One\n  \#{1}\n  HERE", "heredoc line must have an indent greater than or equal to 2", 2, 1
    assert_syntax_error %("\#{<<-HERE}"\nHERE), "heredoc cannot be used inside interpolation"
    assert_syntax_error %("foo" "bar")

    it_parses "<<-'HERE'\n  hello \\n world\n  \#{1}\n  HERE", "hello \\n world\n\#{1}".string_interpolation
    assert_syntax_error "<<-'HERE\n", "expecting closing single quote"

    it_parses "<<-'HERE COMES HEREDOC'\n  hello \\n world\n  \#{1}\n  HERE COMES HEREDOC", "hello \\n world\n\#{1}".string_interpolation

    it_parses "<<-EOF.x\n  foo\nEOF", Call.new("  foo".string_interpolation, "x")
    it_parses "<<-'EOF'.x\n  foo\nEOF", Call.new("  foo".string_interpolation, "x")

    assert_syntax_error "<<-FOO\n1\nFOO.bar", "Unterminated heredoc: can't find \"FOO\" anywhere before the end of file"
    assert_syntax_error "<<-FOO\n1\nFOO + 2", "Unterminated heredoc: can't find \"FOO\" anywhere before the end of file"

    it_parses "<<-FOO\n\t1\n\tFOO", "1".string_interpolation
    it_parses "<<-FOO\n \t1\n \tFOO", "1".string_interpolation
    it_parses "<<-FOO\n \t 1\n \t FOO", "1".string_interpolation
    it_parses "<<-FOO\n\t 1\n\t FOO", "1".string_interpolation

    it_parses "x, y = <<-FOO, <<-BAR\nhello\nFOO\nworld\nBAR",
      MultiAssign.new(["x".var, "y".var] of ASTNode, ["hello".string_interpolation, "world".string_interpolation] of ASTNode)

    it_parses "x, y, z = <<-FOO, <<-BAR, <<-BAZ\nhello\nFOO\nworld\nBAR\n!\nBAZ",
      MultiAssign.new(["x".var, "y".var, "z".var] of ASTNode, ["hello".string_interpolation, "world".string_interpolation, "!".string_interpolation] of ASTNode)

    it_parses "enum Foo; A\nB; C\nD = 1; end", EnumDef.new("Foo".path, [Arg.new("A"), Arg.new("B"), Arg.new("C"), Arg.new("D", 1.int32)] of ASTNode)
    it_parses "enum Foo; A = 1; B; end", EnumDef.new("Foo".path, [Arg.new("A", 1.int32), Arg.new("B")] of ASTNode)
    it_parses "enum Foo : UInt16; end", EnumDef.new("Foo".path, base_type: "UInt16".path)
    it_parses "enum Foo : UInt16 ; end", EnumDef.new("Foo".path, base_type: "UInt16".path)
    it_parses "enum Foo : UInt16 # comment\nend", EnumDef.new("Foo".path, base_type: "UInt16".path)
    it_parses "enum Foo; def foo; 1; end; end", EnumDef.new("Foo".path, [Def.new("foo", body: 1.int32)] of ASTNode)
    it_parses "enum Foo; A = 1\ndef foo; 1; end; end", EnumDef.new("Foo".path, [Arg.new("A", 1.int32), Def.new("foo", body: 1.int32)] of ASTNode)
    it_parses "enum Foo; A = 1\ndef foo; 1; end\ndef bar; 2; end\nend", EnumDef.new("Foo".path, [Arg.new("A", 1.int32), Def.new("foo", body: 1.int32), Def.new("bar", body: 2.int32)] of ASTNode)
    it_parses "enum Foo; A = 1\ndef self.foo; 1; end\nend", EnumDef.new("Foo".path, [Arg.new("A", 1.int32), Def.new("foo", receiver: "self".var, body: 1.int32)] of ASTNode)
    it_parses "enum Foo::Bar; A = 1; end", EnumDef.new(Path.new("Foo", "Bar"), [Arg.new("A", 1.int32)] of ASTNode)

    it_parses "enum Foo; @@foo = 1\n A \n end", EnumDef.new("Foo".path, [Assign.new("@@foo".class_var, 1.int32), Arg.new("A")] of ASTNode)

    it_parses "enum Foo; private def foo; 1; end; end", EnumDef.new("Foo".path, [VisibilityModifier.new(Visibility::Private, Def.new("foo", body: 1.int32))] of ASTNode)
    it_parses "enum Foo; protected def foo; 1; end; end", EnumDef.new("Foo".path, [VisibilityModifier.new(Visibility::Protected, Def.new("foo", body: 1.int32))] of ASTNode)

    it_parses "enum Foo; {{1}}; end", EnumDef.new("Foo".path, [MacroExpression.new(1.int32)] of ASTNode)
    it_parses "enum Foo; {% if 1 %}2{% end %}; end", EnumDef.new("Foo".path, [MacroIf.new(1.int32, MacroLiteral.new("2"))] of ASTNode)

    it_parses "enum Foo; macro foo;end; end", EnumDef.new("Foo".path, [Macro.new("foo", [] of Arg, Expressions.new)] of ASTNode)

    it_parses "enum Foo; @[Bar]; end", EnumDef.new("Foo".path, [Annotation.new("Bar".path)] of ASTNode)

    assert_syntax_error "enum Foo; A B; end", "expecting ';', 'end' or newline after enum member"
    assert_syntax_error "enum Foo\n  A,   B,   C\nend\n", "expecting ';', 'end' or newline after enum member"

    it_parses "1.[](2)", Call.new(1.int32, "[]", 2.int32)
    it_parses "1.[]?(2)", Call.new(1.int32, "[]?", 2.int32)
    it_parses "1.[]=(2, 3)", Call.new(1.int32, "[]=", 2.int32, 3.int32)

    it_parses "a @b-1\nc", [Call.new("a", Call.new("@b".instance_var, "-", 1.int32)), "c".call] of ASTNode
    it_parses "4./(2)", Call.new(4.int32, "/", 2.int32)
    it_parses "foo[\n1\n]", Call.new("foo".call, "[]", 1.int32)
    it_parses "foo[\nfoo[\n1\n]\n]", Call.new("foo".call, "[]", Call.new("foo".call, "[]", 1.int32))

    it_parses "if (\ntrue\n)\n1\nend", If.new(Expressions.new([true.bool] of ASTNode), 1.int32)

    it_parses "my_def def foo\nloop do\nend\nend", Call.new("my_def", Def.new("foo", body: Call.new("loop", block: Block.new)))

    it_parses "foo(*{1})", Call.new("foo", Splat.new(TupleLiteral.new([1.int32] of ASTNode)))
    it_parses "foo *{1}", Call.new("foo", Splat.new(TupleLiteral.new([1.int32] of ASTNode)))

    it_parses "a.b/2", Call.new(Call.new("a".call, "b"), "/", 2.int32)
    it_parses "a.b /2/", Call.new("a".call, "b", regex("2"))
    it_parses "a.b / 2", Call.new(Call.new("a".call, "b"), "/", 2.int32)
    it_parses "a/b", Call.new("a".call, "/", "b".call)
    it_parses "T/1", Call.new("T".path, "/", 1.int32)
    it_parses "T::U/1", Call.new(Path.new(%w(T U)), "/", 1.int32)
    it_parses "::T/1", Call.new(Path.global("T"), "/", 1.int32)

    it_parses %(asm("nop" \n)), Asm.new("nop")
    it_parses %(asm("nop" : : )), Asm.new("nop")
    it_parses %(asm("nop" ::)), Asm.new("nop")
    it_parses %(asm("nop" :: : :)), Asm.new("nop")
    it_parses %(asm("nop" ::: :)), Asm.new("nop")
    it_parses %(asm("nop" ::::)), Asm.new("nop")
    it_parses %(asm("nop" : "a"(0))), Asm.new("nop", [AsmOperand.new("a", 0.int32)])
    it_parses %(asm("nop" : "a"(0) : "b"(1))), Asm.new("nop", [AsmOperand.new("a", 0.int32)], [AsmOperand.new("b", 1.int32)])
    it_parses %(asm("nop" : "a"(0) : "b"(1), "c"(2))), Asm.new("nop", [AsmOperand.new("a", 0.int32)], [AsmOperand.new("b", 1.int32), AsmOperand.new("c", 2.int32)])
    it_parses %(asm("nop" : "a"(0), "b"(1) : "c"(2), "d"(3))), Asm.new("nop", [AsmOperand.new("a", 0.int32), AsmOperand.new("b", 1.int32)], [AsmOperand.new("c", 2.int32), AsmOperand.new("d", 3.int32)])
    it_parses %(asm("nop" :: "b"(1), "c"(2))), Asm.new("nop", inputs: [AsmOperand.new("b", 1.int32), AsmOperand.new("c", 2.int32)])
    it_parses %(asm("nop" :: "b"(1), "c"(2) ::)), Asm.new("nop", inputs: [AsmOperand.new("b", 1.int32), AsmOperand.new("c", 2.int32)])
    it_parses %(asm(\n"nop"\n:\n"a"(0)\n:\n"b"(1),\n"c"(2)\n)), Asm.new("nop", [AsmOperand.new("a", 0.int32)], [AsmOperand.new("b", 1.int32), AsmOperand.new("c", 2.int32)])
    it_parses %(asm(\n"nop"\n:\n"a"(0),\n"b"(1)\n:\n"c"(2),\n"d"(3)\n)), Asm.new("nop", [AsmOperand.new("a", 0.int32), AsmOperand.new("b", 1.int32)], [AsmOperand.new("c", 2.int32), AsmOperand.new("d", 3.int32)])
    it_parses %(asm("nop" :: "b"(1), "c"(2) : "eax", "ebx" : "volatile", "alignstack", "intel")), Asm.new("nop", inputs: [AsmOperand.new("b", 1.int32), AsmOperand.new("c", 2.int32)], clobbers: %w(eax ebx), volatile: true, alignstack: true, intel: true)
    it_parses %(asm("nop" :: "b"(1), "c"(2) : "eax", "ebx"\n: "volatile", "alignstack"\n,\n"intel"\n)), Asm.new("nop", inputs: [AsmOperand.new("b", 1.int32), AsmOperand.new("c", 2.int32)], clobbers: %w(eax ebx), volatile: true, alignstack: true, intel: true)
    it_parses %(asm("nop" :::: "volatile")), Asm.new("nop", volatile: true)
    it_parses %(asm("bl trap" :::: "unwind")), Asm.new("bl trap", can_throw: true)

    assert_syntax_error %q(asm("nop" ::: "#{foo}")), "interpolation not allowed in asm clobber"
    assert_syntax_error %q(asm("nop" :::: "#{volatile}")), "interpolation not allowed in asm option"
    assert_syntax_error %q(asm("" ::: ""(var))), %{unexpected token: "("}
    assert_syntax_error %q(asm("" : 1)), %(unexpected token: "1")

    it_parses "foo begin\nbar do\nend\nend", Call.new("foo", Expressions.new([Call.new("bar", block: Block.new)] of ASTNode))
    it_parses "foo 1.bar do\nend", Call.new("foo", args: [Call.new(1.int32, "bar")] of ASTNode, block: Block.new)
    it_parses "return 1.bar do\nend", Return.new(Call.new(1.int32, "bar", block: Block.new))

    %w(
      begin nil true false yield with abstract
      def macro require case select if unless include
      extend class struct module enum while until return
      next break lib fun alias pointerof sizeof
      instance_sizeof offsetof typeof private protected asm
      end self in do else elsif when rescue ensure
    ).each do |keyword|
      it_parses "#{keyword} : Int32", TypeDeclaration.new(keyword.var, "Int32".path)
      it_parses "property #{keyword} : Int32", Call.new("property", TypeDeclaration.new(keyword.var, "Int32".path))
    end

    it_parses "call(foo : A, end : B)", Call.new("call", [TypeDeclaration.new("foo".var, "A".path), TypeDeclaration.new("end".var, "B".path)] of ASTNode)
    it_parses "call foo : A, end : B", Call.new("call", [TypeDeclaration.new("foo".var, "A".path), TypeDeclaration.new("end".var, "B".path)] of ASTNode)

    it_parses "case :foo; when :bar; 2; end", Case.new("foo".symbol, [When.new(["bar".symbol] of ASTNode, 2.int32)], else: nil, exhaustive: false)

    it_parses "Foo.foo(count: 3).bar { }", Call.new(Call.new("Foo".path, "foo", named_args: [NamedArgument.new("count", 3.int32)]), "bar", block: Block.new)

    it_parses %(
      class Foo
        def bar
          print as Foo
        end
      end
    ), ClassDef.new("Foo".path, Def.new("bar", body: Call.new("print", Cast.new(Var.new("self"), "Foo".path))))

    assert_syntax_error "a = a", "can't use variable name 'a' inside assignment to variable 'a'"

    assert_syntax_error "{{ {{ 1 }} }}", "can't nest macro expressions"
    assert_syntax_error "{{ {% begin %} }}", "can't nest macro expressions"

    it_parses "Foo?", Crystal::Generic.new(Path.global("Union"), ["Foo".path, Path.global("Nil")] of ASTNode)
    it_parses "Foo::Bar?", Crystal::Generic.new(Path.global("Union"), [Path.new(%w(Foo Bar)), Path.global("Nil")] of ASTNode)
    it_parses "Foo(T)?", Crystal::Generic.new(Path.global("Union"), [Generic.new("Foo".path, ["T".path] of ASTNode), Path.global("Nil")] of ASTNode)
    it_parses "Foo??", Crystal::Generic.new(Path.global("Union"), [
      Crystal::Generic.new(Path.global("Union"), ["Foo".path, Path.global("Nil")] of ASTNode),
      Path.global("Nil"),
    ] of ASTNode)

    it_parses "{1 => 2 / 3}", HashLiteral.new([HashLiteral::Entry.new(1.int32, Call.new(2.int32, "/", 3.int32))])
    it_parses "a { |x| x } / b", Call.new(Call.new("a", block: Block.new(args: ["x".var], body: "x".var)), "/", "b".call)

    it_parses "1 if /x/", If.new(RegexLiteral.new("x".string), 1.int32)

    it_parses "foo bar.baz(1) do\nend", Call.new("foo", args: [Call.new("bar".call, "baz", 1.int32)] of ASTNode, block: Block.new)

    it_parses "1 rescue 2 if 3", If.new(3.int32, ExceptionHandler.new(1.int32, [Rescue.new(2.int32)]))
    it_parses "1 ensure 2 if 3", If.new(3.int32, ExceptionHandler.new(1.int32, ensure: 2.int32))

    it_parses "yield foo do\nend", Yield.new([Call.new("foo", block: Block.new)] of ASTNode)

    it_parses "x.y=(1).to_s", Call.new("x".call, "y=", Call.new(Expressions.new([1.int32] of ASTNode), "to_s"))

    it_parses "1 ** -x", Call.new(1.int32, "**", Call.new("x".call, "-"))

    it_parses "foo.Bar", Call.new("foo".call, "Bar")

    [{'(', ')'}, {'[', ']'}, {'<', '>'}, {'{', '}'}, {'|', '|'}].each do |open, close|
      it_parses "{% begin %}%#{open} %s #{close}{% end %}", MacroIf.new(true.bool, MacroLiteral.new("%#{open} %s #{close}"))
      it_parses "{% begin %}%q#{open} %s #{close}{% end %}", MacroIf.new(true.bool, MacroLiteral.new("%q#{open} %s #{close}"))
      it_parses "{% begin %}%Q#{open} %s #{close}{% end %}", MacroIf.new(true.bool, MacroLiteral.new("%Q#{open} %s #{close}"))
      it_parses "{% begin %}%i#{open} %s #{close}{% end %}", MacroIf.new(true.bool, MacroLiteral.new("%i#{open} %s #{close}"))
      it_parses "{% begin %}%w#{open} %s #{close}{% end %}", MacroIf.new(true.bool, MacroLiteral.new("%w#{open} %s #{close}"))
      it_parses "{% begin %}%x#{open} %s #{close}{% end %}", MacroIf.new(true.bool, MacroLiteral.new("%x#{open} %s #{close}"))
      it_parses "{% begin %}%r#{open}\\A#{close}{% end %}", MacroIf.new(true.bool, MacroLiteral.new("%r#{open}\\A#{close}"))
    end

    it_parses "{% begin %}%-{% end %}", MacroIf.new(true.bool, MacroLiteral.new("%-"))

    it_parses %(foo(bar:"a", baz:"b")), Call.new("foo", named_args: [NamedArgument.new("bar", "a".string), NamedArgument.new("baz", "b".string)])
    it_parses %(foo(bar:a, baz:b)), Call.new("foo", named_args: [NamedArgument.new("bar", "a".call), NamedArgument.new("baz", "b".call)])
    it_parses %({foo:"a", bar:"b"}), NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("foo", "a".string), NamedTupleLiteral::Entry.new("bar", "b".string)])
    it_parses %({foo:'a', bar:'b'}), NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("foo", CharLiteral.new('a')), NamedTupleLiteral::Entry.new("bar", CharLiteral.new('b'))])
    it_parses %({foo:a, bar:b}), NamedTupleLiteral.new([NamedTupleLiteral::Entry.new("foo", "a".call), NamedTupleLiteral::Entry.new("bar", "b".call)])

    assert_syntax_error "return do\nend", %(unexpected token: "do")

    # #237
    describe "`class`, `module`, `def`, etc. inside a `def`" do
      assert_syntax_error "def foo\ndef\nend"
      assert_syntax_error "def foo\nmacro\nend"
      assert_syntax_error "def foo\nclass\nend"
      assert_syntax_error "def foo\nstruct\nend"
      assert_syntax_error "def foo\nmodule\nend"
      assert_syntax_error "def foo\nfun\nend"
      assert_syntax_error "def foo\nalias\nend"
      assert_syntax_error "def foo\nabstract\nend"
      assert_syntax_error "def foo\ninclude\nend"
      assert_syntax_error "def foo\nextend\nend"
      assert_syntax_error "def foo\nlib\nend"
    end

    assert_syntax_error "def foo(x = 1, y); end",
      "parameter must have a default value"

    assert_syntax_error " [1, 2, 3 end"
    assert_syntax_error " {1 => end"

    assert_syntax_error " {1, 2, 3 end"
    assert_syntax_error " (1, 2, 3 end",
      "unterminated parenthesized expression", 1, 2

    assert_syntax_error "foo(1, 2, 3 end",
      "expecting token ')', not 'end'", 1, 13

    assert_syntax_error "foo(foo(&.block)",
      "expecting token ')', not 'EOF'", 1, 17

    assert_syntax_error "case when .foo? then 1; end"
    assert_syntax_error "macro foo;{%end};end"
    assert_syntax_error "foo {1, 2}", %(unexpected token: ",")
    assert_syntax_error "pointerof(self)", "can't take address of self"
    assert_syntax_error "def foo 1; end"

    assert_syntax_error %<{"x": [] of Int32,\n}\n1.foo(>, "unterminated call", 3, 6

    assert_syntax_error "def foo x y; end", "parentheses are mandatory for def parameters"
    assert_syntax_error "macro foo(x y z); end"
    assert_syntax_error "macro foo x y; end", "parentheses are mandatory for macro parameters"
    assert_syntax_error "macro foo *y;end", "parentheses are mandatory for macro parameters"
    assert_syntax_error %(macro foo x; 1 + 2; end), "parentheses are mandatory for macro parameters"
    assert_syntax_error %(macro foo x\n 1 + 2; end), "parentheses are mandatory for macro parameters"

    assert_syntax_error "1 2", %(unexpected token: "2")
    assert_syntax_error "macro foo(*x, *y); end", %(unexpected token: "*")

    assert_syntax_error "foo x: 1, x: 1", "duplicated named argument: x", 1, 11

    assert_syntax_error "def foo(x, x); end", "duplicated def parameter name: x", 1, 12
    assert_syntax_error "def foo(x y, x z); end", "duplicated def parameter external name: x", 1, 14
    assert_syntax_error "class Foo(T, T); end", "duplicated type parameter name: T", 1, 14
    assert_syntax_error "->(x : Int32, x : Int32) {}", "duplicated proc literal parameter name: x", 1, 15
    assert_syntax_error "foo { |x, x| }", "duplicated block parameter name: x", 1, 11
    assert_syntax_error "foo { |x, (x)| }", "duplicated block parameter name: x", 1, 12
    assert_syntax_error "foo { |(x, x)| }", "duplicated block parameter name: x", 1, 12

    assert_syntax_error "def foo(*x, **x); end", "duplicated def parameter name: x"
    assert_syntax_error "def foo(*x, &x); end", "duplicated def parameter name: x"
    assert_syntax_error "def foo(**x, &x); end", "duplicated def parameter name: x"
    assert_syntax_error "def foo(x, **x); end", "duplicated def parameter name: x"

    assert_syntax_error "fun foo(x : Int32, x : Int64); end", "duplicated fun parameter name: x"
    assert_syntax_error "lib Foo; fun foo(x : Int32, x : Int64); end", "duplicated fun parameter name: x"

    assert_syntax_error "Set {1, 2, 3} of Int32"
    assert_syntax_error "Hash {foo: 1} of Int32 => Int32"
    assert_syntax_error "enum Foo < UInt16; end"
    assert_syntax_error "foo(1 2)"
    assert_syntax_error %(foo("bar" "baz"))

    assert_syntax_error "@:Foo"

    assert_syntax_error "false foo"
    assert_syntax_error "nil foo"
    assert_syntax_error "'a' foo"
    assert_syntax_error %("hello" foo)
    assert_syntax_error %(:bar foo)
    assert_syntax_error "1 foo"
    assert_syntax_error "1 then"
    assert_syntax_error "return 1 foo"
    assert_syntax_error "return false foo"

    assert_syntax_error "a = 1; b = 2; a, b += 1, 2"

    assert_syntax_error "lib LibC\n$Errno : Int32\nend", "external variables must start with lowercase, use for example `$errno = Errno : Int32`"

    assert_syntax_error "a += 1",
      "'+=' before definition of 'a'"
    assert_syntax_error "self = 1",
      "can't change the value of self"
    assert_syntax_error "self += 1",
      "can't change the value of self"
    assert_syntax_error "FOO, BAR = 1, 2",
      "Multiple assignment is not allowed for constants"
    assert_syntax_error "self, x = 1, 2",
      "can't change the value of self"
    assert_syntax_error "x, self = 1, 2",
      "can't change the value of self"

    assert_syntax_error "macro foo(x : Int32); end"

    assert_syntax_error "/foo)/", "invalid regex"
    assert_syntax_error "def =\nend"
    assert_syntax_error "def foo; A = 1; end", "dynamic constant assignment. Constants can only be declared at the top level or inside other types."
    assert_syntax_error "{1, ->{ |x| x } }", "unexpected token: \"|\", proc literals specify their parameters like this: ->(x : Type) { ... }"
    assert_syntax_error "{1, ->do\n|x| x\end }", "unexpected token: \"|\", proc literals specify their parameters like this: ->(x : Type) { ... }"
    assert_syntax_error "{1, ->{ |_| x } }", "unexpected token: \"|\", proc literals specify their parameters like this: ->(param : Type) { ... }"

    # #2874
    assert_syntax_error "A = B = 1", "dynamic constant assignment"
    assert_syntax_error "A = (B = 1)", "dynamic constant assignment"
    assert_syntax_error "A = foo(B = 1)", "dynamic constant assignment"
    assert_syntax_error "A = foo { B = 1 }", "dynamic constant assignment"
    assert_syntax_error "A = begin; B = 1; end", "dynamic constant assignment"
    assert_syntax_error "A = begin; 1; rescue; B = 1; end", "dynamic constant assignment"
    assert_syntax_error "A = begin; 1; rescue; 1; else; B = 1; end", "dynamic constant assignment"
    assert_syntax_error "A = begin; 1; ensure; B = 1; end", "dynamic constant assignment"

    assert_syntax_error "1 while 3", "trailing `while` is not supported"
    assert_syntax_error "1 until 3", "trailing `until` is not supported"
    assert_syntax_error "x++", "postfix increment is not supported, use `exp += 1`"
    assert_syntax_error "x--", "postfix decrement is not supported, use `exp -= 1`"
    assert_syntax_error "if 1 == 1 a; end", "unexpected token"
    assert_syntax_error "unless 1 == 1 a; end", "unexpected token"
    assert_syntax_error "while 1 == 1 a; end", "unexpected token"
    assert_syntax_error "case 1 == 1 a; when 2; end", "unexpected token"
    assert_syntax_error "case 1 == 1; when 2 a; end", "unexpected token"

    assert_syntax_error %(class Foo; require "bar"; end), "can't require inside type declarations"
    assert_syntax_error %(module Foo; require "bar"; end), "can't require inside type declarations"
    assert_syntax_error %(def foo; require "bar"; end), "can't require inside def"

    assert_syntax_error "def foo(x: Int32); end", "space required before colon in type restriction"
    assert_syntax_error "def foo(x :Int32); end", "space required after colon in type restriction"

    assert_syntax_error "def f end", %(unexpected token: "end" (expected ";" or newline))

    assert_syntax_error "fun foo\nclass", "can't define class inside fun"
    assert_syntax_error "fun foo\nFoo = 1", "dynamic constant assignment"

    assert_syntax_error %([\n"foo"\n"bar"\n])
    it_parses "[\n1\n]", ArrayLiteral.new([1.int32] of ASTNode)
    it_parses "[\n1,2\n]", ArrayLiteral.new([1.int32, 2.int32] of ASTNode)

    assert_syntax_error %({\n1 => 2\n3 => 4\n})
    assert_syntax_error %({\n1 => 2, 3 => 4\n5 => 6})

    assert_syntax_error %({\n"foo"\n"bar"\n})

    assert_syntax_error %(
      lib LibFoo
        fun foo(x : Int32
              y : Float64)
      end
      )

    assert_syntax_error <<-CRYSTAL, "invalid trailing comma in call", line: 2, column: 8
      if 1
        foo 1,
      end
      CRYSTAL

    assert_syntax_error "foo 1,", "invalid trailing comma in call", line: 1, column: 6

    assert_syntax_error "def foo:String\nend", "a space is mandatory between ':' and return type"
    assert_syntax_error "def foo :String\nend", "a space is mandatory between ':' and return type"
    assert_syntax_error "def foo():String\nend", "a space is mandatory between ':' and return type"
    assert_syntax_error "def foo() :String\nend", "a space is mandatory between ':' and return type"

    assert_syntax_error "foo.responds_to?"

    assert_syntax_error "foo :: Foo"
    assert_syntax_error "@foo :: Foo"
    assert_syntax_error "@@foo :: Foo"
    assert_syntax_error "$foo :: Foo"

    assert_syntax_error "def foo(var : Foo+); end"

    describe "`&&` and `||` are not methods" do
      assert_syntax_error "foo.&&"
      assert_syntax_error "foo.&&()"
      assert_syntax_error "foo &.&&"
      assert_syntax_error "foo &.&&()"

      assert_syntax_error "foo.||"
      assert_syntax_error "foo.||()"
      assert_syntax_error "foo &.||"
      assert_syntax_error "foo &.||()"
    end

    describe "redefine pseudo-method" do
      assert_syntax_error "def !; end", "'!' is a pseudo-method and can't be redefined"
      assert_syntax_error "def is_a?; end", "'is_a?' is a pseudo-method and can't be redefined"
      assert_syntax_error "def as; end", "'as' is a pseudo-method and can't be redefined"
      assert_syntax_error "def as?; end", "'as?' is a pseudo-method and can't be redefined"
      assert_syntax_error "def responds_to?; end", "'responds_to?' is a pseudo-method and can't be redefined"
      assert_syntax_error "def nil?; end", "'nil?' is a pseudo-method and can't be redefined"

      assert_syntax_error "def self.!; end", "'!' is a pseudo-method and can't be redefined"
      assert_syntax_error "def self.is_a?; end", "'is_a?' is a pseudo-method and can't be redefined"
      assert_syntax_error "def self.as; end", "'as' is a pseudo-method and can't be redefined"
      assert_syntax_error "def self.as?; end", "'as?' is a pseudo-method and can't be redefined"
      assert_syntax_error "def self.responds_to?; end", "'responds_to?' is a pseudo-method and can't be redefined"
      assert_syntax_error "def self.nil?; end", "'nil?' is a pseudo-method and can't be redefined"

      assert_syntax_error "macro is_a?; end", "'is_a?' is a pseudo-method and can't be redefined"
      assert_syntax_error "macro as; end", "'as' is a pseudo-method and can't be redefined"
      assert_syntax_error "macro as?; end", "'as?' is a pseudo-method and can't be redefined"
      assert_syntax_error "macro responds_to?; end", "'responds_to?' is a pseudo-method and can't be redefined"
      assert_syntax_error "macro nil?; end", "'nil?' is a pseudo-method and can't be redefined"
    end

    assert_syntax_error "Foo{one: :two, three: :four}", "can't use named tuple syntax for Hash-like literal"
    assert_syntax_error "{one: :two, three: :four} of Symbol => Symbol"
    assert_syntax_error %(Hash{"foo": 1}), "can't use named tuple syntax for Hash-like literal"
    assert_syntax_error %(Hash{"foo": 1, "bar": 2}), "can't use named tuple syntax for Hash-like literal"

    assert_syntax_error "{foo: 1\nbar: 2}"
    assert_syntax_error "{foo: 1, bar: 2\nbaz: 3}"

    assert_syntax_error "'''", "invalid empty char literal"

    assert_syntax_error "def foo(*args = 1); end", "splat parameter can't have default value"
    assert_syntax_error "def foo(**args = 1); end", "double splat parameter can't have default value"

    assert_syntax_error "require 1", "expected string literal for require"
    assert_syntax_error %(def foo("bar \#{1} qux" y); y; end), "interpolation not allowed in external name"
    assert_syntax_error %(lib LibC\n$foo = "bar \#{1}" : Int32\nend), "interpolation not allowed in external variable name"

    assert_syntax_error "def Foo(Int32).bar;end"

    assert_syntax_error "[\n]", "for empty arrays use '[] of ElementType'"
    assert_syntax_error "[1 1]"
    assert_syntax_error "{\n}", "for empty hashes use '{} of KeyType => ValueType'"
    assert_syntax_error "{1 => 2 3 => 4}"
    assert_syntax_error "{1 => 2, 3 => 4 5 => 6}"
    assert_syntax_error "{a: 1 b: 2}"
    assert_syntax_error "{a: 1, b: 2 c: 3}"
    assert_syntax_error "{1 2}"
    assert_syntax_error "{1, 2 3}"
    assert_syntax_error "(1, 2 3)"
    assert_syntax_error "Foo(T U)"
    assert_syntax_error "Foo(T, U V)"
    assert_syntax_error "class Foo(T U)"
    assert_syntax_error "class Foo(T, U V)"
    assert_syntax_error "->(x y) { }"
    assert_syntax_error "->(x, y z) { }"

    assert_syntax_error "x[1:-2]"

    assert_syntax_error "1 ? : 2 : 3"

    assert_syntax_error %(def foo("bar");end), "expected parameter internal name"

    it_parses "{[] of Foo, Bar::Baz.new}", TupleLiteral.new([ArrayLiteral.new([] of ASTNode, "Foo".path), Call.new(Path.new(%w[Bar Baz]), "new")] of ASTNode)
    it_parses "{[] of Foo, ::Bar::Baz.new}", TupleLiteral.new([ArrayLiteral.new([] of ASTNode, "Foo".path), Call.new(Path.new(%w[Bar Baz], global: true), "new")] of ASTNode)
    it_parses "{[] of Foo, Bar::Baz + 2}", TupleLiteral.new([ArrayLiteral.new([] of ASTNode, "Foo".path), Call.new(Path.new(%w[Bar Baz]), "+", [2.int32] of ASTNode)] of ASTNode)
    it_parses "{[] of Foo, Bar::Baz * 2}", TupleLiteral.new([ArrayLiteral.new([] of ASTNode, "Foo".path), Call.new(Path.new(%w[Bar Baz]), "*", [2.int32] of ASTNode)] of ASTNode)
    it_parses "{[] of Foo, Bar::Baz ** 2}", TupleLiteral.new([ArrayLiteral.new([] of ASTNode, "Foo".path), Call.new(Path.new(%w[Bar Baz]), "**", [2.int32] of ASTNode)] of ASTNode)
    it_parses "{[] of Foo, ::foo}", TupleLiteral.new([ArrayLiteral.new([] of ASTNode, "Foo".path), Call.new("foo", global: true)] of ASTNode)
    it_parses "{[] of Foo, self.foo}", TupleLiteral.new([ArrayLiteral.new([] of ASTNode, "Foo".path), Call.new("self".var, "foo")] of ASTNode)

    it_parses <<-'CRYSTAL', Macro.new("foo", body: Expressions.new([MacroLiteral.new("  <<-FOO\n    \#{ "), MacroVar.new("var"), MacroLiteral.new(" }\n  FOO\n")] of ASTNode))
      macro foo
        <<-FOO
          #{ %var }
        FOO
      end
      CRYSTAL

    it_parses <<-'CRYSTAL', Macro.new("foo", body: MacroLiteral.new("  <<-FOO, <<-BAR + \"\"\n  FOO\n  BAR\n"))
      macro foo
        <<-FOO, <<-BAR + ""
        FOO
        BAR
      end
      CRYSTAL

    it_parses <<-'CRYSTAL', Macro.new("foo", body: MacroLiteral.new("  <<-FOO\n    %foo\n  FOO\n"))
      macro foo
        <<-FOO
          %foo
        FOO
      end
      CRYSTAL

    it_parses "macro foo; bar class: 1; end", Macro.new("foo", body: MacroLiteral.new(" bar class: 1; "))

    assert_syntax_error "lib Foo%end", "expecting any of these tokens: ;, NEWLINE, SPACE (not '%')"

    it_parses %(class Foo "a" end), ClassDef.new("Foo".path, ["a".string] of ASTNode)
    it_parses "class Foo 'a' end", ClassDef.new("Foo".path, [CharLiteral.new('a')] of ASTNode)
    it_parses "class Foo [1] end", ClassDef.new("Foo".path, [([1.int32] of ASTNode).array] of ASTNode)
    it_parses "class Foo {1} end", ClassDef.new("Foo".path, [TupleLiteral.new([1.int32] of ASTNode)] of ASTNode)
    it_parses "class Foo ->{} end", ClassDef.new("Foo".path, [ProcLiteral.new(Def.new("->"))] of ASTNode)
    it_parses "class Foo ->(x : Bar){} end", ClassDef.new("Foo".path, [ProcLiteral.new(Def.new("->", [Arg.new("x", restriction: "Bar".path)]))] of ASTNode)
    it_parses "class Foo :Bar end", ClassDef.new("Foo".path, ["Bar".symbol] of ASTNode)
    it_parses "class Foo :bar end", ClassDef.new("Foo".path, ["bar".symbol] of ASTNode)
    it_parses "class Foo %x() end", ClassDef.new("Foo".path, [Call.new(nil, "`", "".string)] of ASTNode)
    it_parses "class Foo %w() end", ClassDef.new("Foo".path, [([] of ASTNode).array_of(Path.global("String"))] of ASTNode)
    it_parses "class Foo %() end", ClassDef.new("Foo".path, ["".string] of ASTNode)
    it_parses "class Foo < Bar :Qux end", ClassDef.new("Foo".path, ["Qux".symbol] of ASTNode, "Bar".path)
    it_parses "class Foo include Bar end", ClassDef.new("Foo".path, [Include.new("Bar".path)] of ASTNode)

    it_parses %(struct Foo "a" end), ClassDef.new("Foo".path, ["a".string] of ASTNode, struct: true)
    it_parses "struct Foo 'a' end", ClassDef.new("Foo".path, [CharLiteral.new('a')] of ASTNode, struct: true)
    it_parses "struct Foo [1] end", ClassDef.new("Foo".path, [([1.int32] of ASTNode).array] of ASTNode, struct: true)
    it_parses "struct Foo {1} end", ClassDef.new("Foo".path, [TupleLiteral.new([1.int32] of ASTNode)] of ASTNode, struct: true)
    it_parses "struct Foo ->{} end", ClassDef.new("Foo".path, [ProcLiteral.new(Def.new("->"))] of ASTNode, struct: true)
    it_parses "struct Foo ->(x : Bar){} end", ClassDef.new("Foo".path, [ProcLiteral.new(Def.new("->", [Arg.new("x", restriction: "Bar".path)]))] of ASTNode, struct: true)
    it_parses "struct Foo :Bar end", ClassDef.new("Foo".path, ["Bar".symbol] of ASTNode, struct: true)
    it_parses "struct Foo :bar end", ClassDef.new("Foo".path, ["bar".symbol] of ASTNode, struct: true)
    it_parses "struct Foo %x() end", ClassDef.new("Foo".path, [Call.new(nil, "`", "".string)] of ASTNode, struct: true)
    it_parses "struct Foo %w() end", ClassDef.new("Foo".path, [([] of ASTNode).array_of(Path.global("String"))] of ASTNode, struct: true)
    it_parses "struct Foo %() end", ClassDef.new("Foo".path, ["".string] of ASTNode, struct: true)
    it_parses "struct Foo < Bar :Qux end", ClassDef.new("Foo".path, ["Qux".symbol] of ASTNode, "Bar".path, struct: true)
    it_parses "struct Foo include Bar end", ClassDef.new("Foo".path, [Include.new("Bar".path)] of ASTNode, struct: true)

    it_parses %(module Foo "a" end), ModuleDef.new("Foo".path, ["a".string] of ASTNode)
    it_parses "module Foo 'a' end", ModuleDef.new("Foo".path, [CharLiteral.new('a')] of ASTNode)
    it_parses "module Foo [1] end", ModuleDef.new("Foo".path, [([1.int32] of ASTNode).array] of ASTNode)
    it_parses "module Foo {1} end", ModuleDef.new("Foo".path, [TupleLiteral.new([1.int32] of ASTNode)] of ASTNode)
    it_parses "module Foo ->{} end", ModuleDef.new("Foo".path, [ProcLiteral.new(Def.new("->"))] of ASTNode)
    it_parses "module Foo ->(x : Bar){} end", ModuleDef.new("Foo".path, [ProcLiteral.new(Def.new("->", [Arg.new("x", restriction: "Bar".path)]))] of ASTNode)
    it_parses "module Foo :Bar end", ModuleDef.new("Foo".path, ["Bar".symbol] of ASTNode)
    it_parses "module Foo :bar end", ModuleDef.new("Foo".path, ["bar".symbol] of ASTNode)
    it_parses "module Foo %x() end", ModuleDef.new("Foo".path, [Call.new(nil, "`", "".string)] of ASTNode)
    it_parses "module Foo %w() end", ModuleDef.new("Foo".path, [([] of ASTNode).array_of(Path.global("String"))] of ASTNode)
    it_parses "module Foo %() end", ModuleDef.new("Foo".path, ["".string] of ASTNode)
    it_parses "module Foo include Bar end", ModuleDef.new("Foo".path, [Include.new("Bar".path)] of ASTNode)

    [
      {"annotation Foo", %w(; NEWLINE SPACE)},
      {"class Foo", %w(; NEWLINE SPACE)},
      {"class Foo < Bar", %w(; NEWLINE SPACE)},
      {"enum Foo", %w(; NEWLINE)},
      {"enum Foo : Int32", %w(; NEWLINE)},
      {"lib Foo", %w(; NEWLINE SPACE)},
      {"lib Foo; enum Bar", %w(; NEWLINE)},
      {"lib Foo; struct Bar", %w(; NEWLINE SPACE)},
      {"lib Foo; union Bar", %w(; NEWLINE SPACE)},
      {"module Foo", %w(; NEWLINE SPACE)},
      {"struct Foo", %w(; NEWLINE SPACE)},
    ].each do |(header, expected)|
      expected = expected.join ", "
      assert_syntax_error %(#{header}"a"), "expecting any of these tokens: #{expected} (not 'DELIMITER_START')"
      assert_syntax_error "#{header}'a'", "expecting any of these tokens: #{expected} (not 'a')"
      assert_syntax_error "#{header}[1]", "expecting any of these tokens: #{expected} (not '[')"
      assert_syntax_error "#{header}{1}", "expecting any of these tokens: #{expected} (not '{')"
      assert_syntax_error "#{header}{|a|a}", "expecting any of these tokens: #{expected} (not '{')"
      assert_syntax_error "#{header} {|a|a}"
      assert_syntax_error "#{header}->{}", "expecting any of these tokens: #{expected} (not '->')"
      assert_syntax_error "#{header}->(x : Qux){}", "expecting any of these tokens: #{expected} (not '->')"
      assert_syntax_error "#{header}:Qux", "expecting any of these tokens: #{expected} (not 'Qux')"
      assert_syntax_error "#{header}:qux", "expecting any of these tokens: #{expected} (not 'qux')"
      assert_syntax_error "#{header}%x()", "expecting any of these tokens: #{expected} (not 'DELIMITER_START')"
      assert_syntax_error "#{header}%w()", "expecting any of these tokens: #{expected} (not 'STRING_ARRAY_START')"
      assert_syntax_error "#{header}%()", "expecting any of these tokens: #{expected} (not 'DELIMITER_START')"
    end

    assert_syntax_error "foo.[]? = 1"
    assert_syntax_error "foo.[]? += 1"
    assert_syntax_error "foo[0]? = 1"
    assert_syntax_error "foo[0]? += 1"
    assert_syntax_error "foo.[0]? = 1"
    assert_syntax_error "foo.[0]? += 1"
    assert_syntax_error "foo &.[0]? = 1"
    assert_syntax_error "foo &.[0]? += 1"

    assert_syntax_error "foo &.[]?=(1)"
    assert_syntax_error "foo &.[]? = 1"
    assert_syntax_error "foo &.[]? 0 =(1)"
    assert_syntax_error "foo &.[]? 0 = 1"
    assert_syntax_error "foo &.[]?(0)=(1)"
    assert_syntax_error "foo &.[]?(0) = 1"
    assert_syntax_error "foo &.[] 0 =(1)"
    assert_syntax_error "foo &.[] 0 = 1"
    assert_syntax_error "foo &.[](0)=(1)"
    assert_syntax_error "foo &.[](0) = 1"

    assert_syntax_error "foo &.bar.[] 0 =(1)"
    assert_syntax_error "foo &.bar.[] 0 = 1"
    assert_syntax_error "foo &.bar.[](0)=(1)"
    assert_syntax_error "foo &.bar.[](0) = 1"

    describe "end locations" do
      assert_end_location "nil"
      assert_end_location "false"
      assert_end_location "123"
      assert_end_location "123.45"
      assert_end_location "'a'"
      assert_end_location ":foo"
      assert_end_location %("hello")
      assert_end_location "[1, 2]"
      assert_end_location "[] of Int32"
      assert_end_location "{a: 1}"
      assert_end_location "{} of Int32 => String"
      assert_end_location "[] of Int32 | (String -> Bool)"
      assert_end_location "{} of Int32 => (String -> Bool)"
      assert_end_location "x : Int32 -> ( String -> Bool )"
      assert_end_location "1..3"
      assert_end_location "/foo/"
      assert_end_location "{1, 2}"
      assert_end_location "foo"
      assert_end_location "foo(1, 2)"
      assert_end_location "foo 1, 2"
      assert_end_location "Foo"
      assert_end_location "Foo(A)"
      assert_end_location "if 1; else; 2; end"
      assert_end_location "if 1; elseif; 2; end"
      assert_end_location "unless 1; 2; end"
      assert_end_location "a = 123"
      assert_end_location "a, b = 1, 2"
      assert_end_location "@foo"
      assert_end_location "foo.@foo"
      assert_end_location "@@foo"
      assert_end_location "a && b"
      assert_end_location "a || b"
      assert_end_location "def foo; end"
      assert_end_location "def foo; 1; end"
      assert_end_location "def foo; rescue ex; end"
      assert_end_location "abstract def foo"
      assert_end_location "abstract def foo : Int32"
      assert_end_location "begin; 1; end"
      assert_end_location "class Foo; end"
      assert_end_location "struct Foo; end"
      assert_end_location "module Foo; end"
      assert_end_location "alias Foo = Bar"
      assert_end_location "->{ }"
      assert_end_location "macro foo;end"
      assert_end_location "macro foo; 123; end"
      assert_end_location "!foo"
      assert_end_location "pointerof(@foo)"
      assert_end_location "sizeof(Foo)"
      assert_end_location "offsetof(Foo, @a)"
      assert_end_location "offsetof({X, Y}, 1)"
      assert_end_location "typeof(1)"
      assert_end_location "1 if 2"
      assert_end_location "while 1; end"
      assert_end_location "return"
      assert_end_location "return 1"
      assert_end_location "return()"
      assert_end_location "return(1)"
      assert_end_location "break(1, 2)"
      assert_end_location "next(1)"
      assert_end_location "yield"
      assert_end_location "yield 1"
      assert_end_location "yield()"
      assert_end_location "yield(1, 2)"
      assert_end_location "with obj yield(1)"
      assert_end_location "include Foo"
      assert_end_location "extend Foo"
      assert_end_location "1.as(Int32)"
      assert_end_location "1.as Int32"
      assert_end_location "1.as? Int32 | String"
      assert_end_location "puts obj.foo"
      assert_end_location "foo &.x=(1)"
      assert_end_location "a, b = 1, 2 if 3"
      assert_end_location "abstract def foo(x)"
      assert_end_location "::foo"
      assert_end_location "foo.[0] = 1"
      assert_end_location "x : Foo(A, *B, C)"
      assert_end_location "Int[8]?"
      assert_end_location "[1, 2,]"
      assert_end_location "foo(\n  &.block\n)", line_number: 3, column_number: 1
      assert_end_location "foo.bar(x) do; end"
      assert_end_location "foo(bar: 123)"
      assert_end_location "foo bar: 123"
      assert_end_location "f foo(bar: 123)"
      assert_end_location "f(foo bar: 123)"
      assert_end_location "f foo bar: 123"
      assert_end_location "f foo(x: 123, &.bar)"
      assert_end_location "f foo x: 123, &.bar"
      assert_end_location "%w(one two)"
      assert_end_location "{%\nif foo\n  bar\n end\n%}", line_number: 5, column_number: 2
      assert_end_location "foo bar, out baz"
      assert_end_location "Foo?"
      assert_end_location "foo : Foo.class"
      assert_end_location "foo : Foo?"
      assert_end_location "foo : Foo*"
      assert_end_location "foo : Foo**"
      assert_end_location "foo : Foo[42]"
      assert_end_location "foo ->bar"
      assert_end_location "foo ->bar="
      assert_end_location "foo ->self.bar"
      assert_end_location "foo ->self.bar="
      assert_end_location "foo ->Bar.baz"
      assert_end_location "foo ->Bar.baz="
      assert_end_location "foo ->@bar.baz"
      assert_end_location "foo ->@bar.baz="
      assert_end_location "foo ->@@bar.baz"
      assert_end_location "foo ->@@bar.baz="
      assert_end_location "foo ->bar(Baz)"
      assert_end_location "foo *bar"
      assert_end_location "foo **bar"
      assert_end_location "Foo { 1 }"
      assert_end_location "foo.!"
      assert_end_location "foo.!()"
      assert_end_location "f.x = foo"
      assert_end_location "f.x=(*foo)"
      assert_end_location "f.x=(foo).bar"
      assert_end_location "x : Foo ->"
      assert_end_location "x : Foo -> Bar"
      assert_end_location %(require "foo")
      assert_end_location "begin; 1; 2; 3; end"
      assert_end_location "1.."
      assert_end_location "foo.responds_to?(:foo)"
      assert_end_location "foo.responds_to? :foo"
      assert_end_location "foo.nil?"
      assert_end_location "foo.nil?(  )"
      assert_end_location "@a = uninitialized Foo"
      assert_end_location "@@a = uninitialized Foo"
      assert_end_location "1 rescue 2"
      assert_end_location "1 ensure 2"
      assert_end_location "foo.bar= *baz"
      assert_end_location "case :foo; when :bar; 2; end"
      assert_end_location %(asm("nop" ::))
      assert_end_location "select; when foo; 2; end"
      assert_end_location %("hello "\\\n"world"), line_number: 2, column_number: 7
      assert_end_location "foo(&.bar)"
      assert_end_location "foo &.bar"
      assert_end_location("foo &.bar = baz")
      assert_end_location("foo &.[bar] = baz")
      assert_end_location "foo(&bar)"
      assert_end_location "foo &bar"
    end

    assert_syntax_error %({"a" : 1}), "space not allowed between named argument name and ':'"
    assert_syntax_error %({"a": 1, "b" : 2}), "space not allowed between named argument name and ':'"

    assert_syntax_error "case x; when nil; 2; when nil; end", "duplicate when nil in case"
    assert_syntax_error "case x; when true; 2; when true; end", "duplicate when true in case"
    assert_syntax_error "case x; when 1; 2; when 1; end", "duplicate when 1 in case"
    assert_syntax_error "case x; when 'a'; 2; when 'a'; end", "duplicate when 'a' in case"
    assert_syntax_error %(case x; when "a"; 2; when "a"; end), %(duplicate when "a" in case)
    assert_syntax_error %(case x; when :a; 2; when :a; end), "duplicate when :a in case"
    assert_syntax_error %(case x; when {1, 2}; 2; when {1, 2}; end), "duplicate when {1, 2} in case"
    assert_syntax_error %(case x; when [1, 2]; 2; when [1, 2]; end), "duplicate when [1, 2] in case"
    assert_syntax_error %(case x; when 1..2; 2; when 1..2; end), "duplicate when 1..2 in case"
    assert_syntax_error %(case x; when /x/; 2; when /x/; end), "duplicate when /x/ in case"
    assert_syntax_error %(case x; when X; 2; when X; end), "duplicate when X in case"
    assert_syntax_error "case x; when _; end", "'when _' is not supported, use 'else' block instead"
    assert_syntax_error "case x; when 1; when _; end", "'when _' is not supported, use 'else' block instead"
    assert_syntax_error "case x; when 1, _; end", "'when _' is not supported, use 'else' block instead"

    it_parses "%w{one  two}", (["one".string, "two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%w{one\ntwo}", (["one".string, "two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%w{one\ttwo}", (["one".string, "two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%w{\n}", ([] of ASTNode).array_of(Path.global("String"))
    it_parses "%w{one\\ two}", (["one two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%w{one{} two}", (["one{}".string, "two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%w{\\{one}", (["{one".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%w{one\\}}", (["one}".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one  two}", (["one".string, "two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one\ntwo}", (["one".string, "two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one\ttwo}", (["one".string, "two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{\n}", ([] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one\\ two}", (["one two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one{} two}", (["one{}".string, "two".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{\\{one}", (["{one".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one\\}}", (["one}".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one \#{\"two\"} three}", (["one".string, "two".string, "three".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one \#{%w(two three)} four}", (["one".string, StringInterpolation.new([(["two".string, "three".string] of ASTNode).array_of(Path.global("String"))] of ASTNode), "four".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W{one a\#{\"two\"}b three}", (["one".string, "atwob".string, "three".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%i(one\\ two)", (["one two".symbol] of ASTNode).array_of(Path.global("Symbol"))
    it_parses "%i{(one two)}", (["(one".symbol, "two)".symbol] of ASTNode).array_of(Path.global("Symbol"))
    it_parses "%i((one two))", (["(one".symbol, "two)".symbol] of ASTNode).array_of(Path.global("Symbol"))
    it_parses "%i(foo(bar) baz)", (["foo(bar)".symbol, "baz".symbol] of ASTNode).array_of(Path.global("Symbol"))
    it_parses "%i{foo\\nbar baz}", (["foo\\nbar".symbol, "baz".symbol] of ASTNode).array_of(Path.global("Symbol"))

    describe "literal escape" do
      it_parses_literal "a\nb", {
        "%q[" => "a\nb".string,
        "%Q[" => "a\nb".string,
        "%["  => "a\nb".string,
        "\""  => "a\nb".string,
        "%r[" => regex("a\nb"),
        "/"   => regex("a\nb"),
        "%x[" => command("a\nb"),
        "`"   => command("a\nb"),
        "%w[" => string_array("a".string, "b".string),
        "%W[" => string_array("a".string, "b".string),
        "%i[" => symbol_array("a".symbol, "b".symbol),
        ":\"" => "a\nb".symbol,
      }
      it_parses_literal "a\tb", {
        "%q[" => "a\tb".string,
        "%Q[" => "a\tb".string,
        "%["  => "a\tb".string,
        "%r[" => regex("a\tb"),
        "/"   => regex("a\tb"),
        "%x[" => command("a\tb"),
        "`"   => command("a\tb"),
        "%w[" => string_array("a".string, "b".string),
        "%W[" => string_array("a".string, "b".string),
        "%i[" => symbol_array("a".symbol, "b".symbol),
        ":\"" => "a\tb".symbol,
      }
      it_parses_literal "a\r\nb", {
        "%q[" => "a\r\nb".string,
        "%Q[" => "a\r\nb".string,
        "%["  => "a\r\nb".string,
        "\""  => "a\r\nb".string,
        "%r[" => regex("a\r\nb"),
        "/"   => regex("a\r\nb"),
        "%x[" => command("a\r\nb"),
        "`"   => command("a\r\nb"),
        "%w[" => string_array("a".string, "b".string),
        "%W[" => string_array("a".string, "b".string),
        "%i[" => symbol_array("a".symbol, "b".symbol),
        ":\"" => "a\r\nb".symbol,
      }
      it_parses_literal "a\\nb", {
        "%q[" => "a\\nb".string,
        "%Q[" => "a\nb".string,
        "%["  => "a\nb".string,
        "\""  => "a\nb".string,
        "%r[" => regex("a\\nb"),
        "/"   => regex("a\\nb"),
        "%x[" => command("a\nb"),
        "`"   => command("a\nb"),
        "%w[" => string_array("a\\nb".string),
        "%W[" => string_array("a\nb".string),
        "%i[" => symbol_array("a\\nb".symbol),
        ":\"" => "a\nb".symbol,
      }
      it_parses_literal "a\\tb", {
        "%q[" => "a\\tb".string,
        "%Q[" => "a\tb".string,
        "%["  => "a\tb".string,
        "\""  => "a\tb".string,
        "%r[" => regex("a\\tb"),
        "/"   => regex("a\\tb"),
        "%x[" => command("a\tb"),
        "`"   => command("a\tb"),
        "%w[" => string_array("a\\tb".string),
        "%W[" => string_array("a\tb".string),
        "%i[" => symbol_array("a\\tb".symbol),
        ":\"" => "a\tb".symbol,
      }
      it_parses_literal "a\\rb", {
        "%q[" => "a\\rb".string,
        "%Q[" => "a\rb".string,
        "%["  => "a\rb".string,
        "\""  => "a\rb".string,
        "%r[" => regex("a\\rb"),
        "/"   => regex("a\\rb"),
        "%x[" => command("a\rb"),
        "`"   => command("a\rb"),
        "%w[" => string_array("a\\rb".string),
        "%W[" => string_array("a\rb".string),
        "%i[" => symbol_array("a\\rb".symbol),
        ":\"" => "a\rb".symbol,
      }
      it_parses_literal "a\\\nb", {
        "%q[" => "a\\\nb".string,
        "%Q[" => "ab".string,
        "%["  => "ab".string,
        "\""  => "ab".string,
        "%r[" => regex("a\nb"),
        "/"   => regex("a\nb"),
        "%x[" => command("ab"),
        "`"   => command("ab"),
        "%w[" => string_array("a\nb".string),
        "%W[" => string_array("ab".string),
        "%i[" => symbol_array("a\nb".symbol),
        ":\"" => "a\nb".symbol,
      }
      it_parses_literal "a\\u{41}b", {
        "%q[" => "a\\u{41}b".string,
        "%Q[" => "aAb".string,
        "%["  => "aAb".string,
        "\""  => "aAb".string,
        "%r[" => "invalid regex",
        "/"   => "invalid regex",
        "%x[" => command("aAb"),
        "`"   => command("aAb"),
        "%w[" => string_array("a\\u{41}b".string),
        "%W[" => string_array("aAb".string),
        "%i[" => symbol_array("a\\u{41}b".symbol),
        ":\"" => "aAb".symbol,
      }
      it_parses_literal "a\\x41b", {
        "%q[" => "a\\x41b".string,
        "%Q[" => "aAb".string,
        "%["  => "aAb".string,
        "\""  => "aAb".string,
        "%r[" => regex("a\\x41b"),
        "/"   => regex("a\\x41b"),
        "%x[" => command("aAb"),
        "`"   => command("aAb"),
        "%w[" => string_array("a\\x41b".string),
        "%W[" => string_array("aAb".string),
        "%i[" => symbol_array("a\\x41b".symbol),
        ":\"" => "aAb".symbol,
      }
      it_parses_literal "a\\101b", {
        "%q[" => "a\\101b".string,
        "%Q[" => "aAb".string,
        "%["  => "aAb".string,
        "\""  => "aAb".string,
        "%r[" => regex("a\\101b"),
        "/"   => regex("a\\101b"),
        "%x[" => command("aAb"),
        "`"   => command("aAb"),
        "%w[" => string_array("a\\101b".string),
        "%W[" => string_array("aAb".string),
        "%i[" => symbol_array("a\\101b".symbol),
        ":\"" => "aAb".symbol,
      }
      it_parses_literal "a\#{x}b", {
        "%q[" => "a\#{x}b".string,
        "%Q[" => StringInterpolation.new(["a".string, Call.new("x"), "b".string] of ASTNode),
        "%["  => StringInterpolation.new(["a".string, Call.new("x"), "b".string] of ASTNode),
        "\""  => StringInterpolation.new(["a".string, Call.new("x"), "b".string] of ASTNode),
        "%r[" => regex(StringInterpolation.new(["a".string, Call.new("x"), "b".string] of ASTNode)),
        "/"   => regex(StringInterpolation.new(["a".string, Call.new("x"), "b".string] of ASTNode)),
        "%x[" => command(StringInterpolation.new(["a".string, Call.new("x"), "b".string] of ASTNode)),
        "`"   => command(StringInterpolation.new(["a".string, Call.new("x"), "b".string] of ASTNode)),
        "%w[" => string_array("a\#{x}b".string),
        "%W[" => string_array(StringInterpolation.new(["a".string, Call.new("x"), "b".string] of ASTNode)),
        "%i[" => symbol_array("a\#{x}b".symbol),
        ":\"" => "a\#{x}b".symbol,
      }
      it_parses_literal "a\\\#{x}b", {
        "%q[" => "a\\\#{x}b".string,
        "%Q[" => "a\#{x}b".string,
        "%["  => "a\#{x}b".string,
        "\""  => "a\#{x}b".string,
        "%r[" => regex("a\\\#{x}b"),
        "/"   => regex("a\\\#{x}b"),
        "%x[" => command("a\#{x}b"),
        "`"   => command("a\#{x}b"),
        "%w[" => string_array("a\\\#{x}b".string),
        "%W[" => string_array("a\#{x}b".string),
        "%i[" => symbol_array("a\\\#{x}b".symbol),
        ":\"" => "a\#{x}b".symbol,
      }
      it_parses_literal "a\\]b", {
        "%q[" => %(unexpected token: "b"), # ref #5403
        "%q{" => "a\\]b".string,
        "%q|" => "a\\]b".string,
        "%Q[" => "a]b".string,
        "%["  => "a]b".string,
        "\""  => "a]b".string,
        "%r[" => regex("a\\]b"),
        "/"   => regex("a\\]b"),
        "%x[" => command("a]b"),
        "`"   => command("a]b"),
        "%w[" => string_array("a]b".string),
        "%w{" => string_array("a\\]b".string),
        "%w|" => string_array("a\\]b".string),
        "%W[" => string_array("a]b".string),
        "%i[" => symbol_array("a]b".symbol),
        "%i{" => symbol_array("a\\]b".symbol),
        "%i|" => symbol_array("a\\]b".symbol),
        ":\"" => "a]b".symbol,
      }
      it_parses_literal "a\\[b", {
        "%q[" => "Unterminated string literal", # ref #5403
        "%q{" => "a\\[b".string,
        "%q|" => "a\\[b".string,
        "%Q[" => "a[b".string,
        "%["  => "a[b".string,
        "\""  => "a[b".string,
        "%r[" => regex("a\\[b"),
        "/"   => regex("a\\[b"),
        "%x[" => command("a[b"),
        "`"   => command("a[b"),
        "%w[" => string_array("a[b".string),
        "%w{" => string_array("a\\[b".string),
        "%w|" => string_array("a\\[b".string),
        "%W[" => string_array("a[b".string),
        "%i[" => symbol_array("a[b".symbol),
        "%i{" => symbol_array("a\\[b".symbol),
        "%i|" => symbol_array("a\\[b".symbol),
        ":\"" => "a[b".symbol,
      }
      it_parses_literal "a\\[b\\]c", {
        "%q[" => "a\\[b\\]c".string,
        "%Q[" => "a[b]c".string,
        "%["  => "a[b]c".string,
        "\""  => "a[b]c".string,
        "%r[" => regex("a\\[b\\]c"),
        "/"   => regex("a\\[b\\]c"),
        "%x[" => command("a[b]c"),
        "`"   => command("a[b]c"),
        "%w[" => string_array("a[b]c".string),
        "%w{" => string_array("a\\[b\\]c".string),
        "%w|" => string_array("a\\[b\\]c".string),
        "%W[" => string_array("a[b]c".string),
        "%i[" => symbol_array("a[b]c".symbol),
        "%i{" => symbol_array("a\\[b\\]c".symbol),
        "%i|" => symbol_array("a\\[b\\]c".symbol),
        ":\"" => "a[b]c".symbol,
      }
      it_parses_literal "a[b\\]c", {
        "%q[" => "a[b\\]c".string,
        "%Q[" => "Unterminated string literal", # ref #5403
        "%Q{" => "a[b]c".string,
        "%Q|" => "a[b]c".string,
        "%["  => "Unterminated string literal", # ref #5403
        "%{"  => "a[b]c".string,
        "%|"  => "a[b]c".string,
        "\""  => "a[b]c".string,
        "%r[" => "Unterminated regular expression", # ref #5403
        "%r{" => "invalid regex: missing terminating ] for character class at 6",
        "%r|" => "invalid regex: missing terminating ] for character class at 6",
        "/"   => "invalid regex: missing terminating ] for character class at 6",
        "%x[" => "Unterminated command literal", # ref #5403
        "%x{" => command("a[b]c".string),
        "%x|" => command("a[b]c".string),
        "`"   => command("a[b]c"),
        "%w[" => "Unterminated string array literal", # ref #5403
        "%w{" => string_array("a[b\\]c".string),
        "%w|" => string_array("a[b\\]c".string),
        "%W[" => "Unterminated string array literal", # ref #5403
        "%W{" => string_array("a[b]c".string),
        "%W|" => string_array("a[b]c".string),
        "%i[" => "Unterminated symbol array literal", # ref #5403
        "%i{" => symbol_array("a[b\\]c".symbol),
        "%i|" => symbol_array("a[b\\]c".symbol),
        ":\"" => "a[b]c".symbol,
      }
      it_parses_literal "a\\\\ b", {
        "%q[" => "a\\\\ b".string,
        "%Q[" => "a\\ b".string,
        "%["  => "a\\ b".string,
        "\""  => "a\\ b".string,
        "%r[" => regex("a\\\\ b"),
        "/"   => regex("a\\\\ b"),
        "%x[" => command("a\\ b"),
        "`"   => command("a\\ b"),
        "%w[" => string_array("a\\".string, "b".string),
        "%W[" => string_array("a\\".string, "b".string),
        "%i[" => symbol_array("a\\".symbol, "b".symbol),
        ":\"" => "a\\ b".symbol,
      }
      it_parses_literal "\\\\a", {
        "%q[" => "\\\\a".string,
        "%Q[" => "\\a".string,
        "%["  => "\\a".string,
        "\""  => "\\a".string,
        "%r[" => regex("\\\\a"),
        "/"   => regex("\\\\a"),
        "%x[" => command("\\a"),
        "`"   => command("\\a"),
        "%w[" => string_array("\\a".string),
        "%W[" => string_array("\\a".string),
        "%i[" => symbol_array("\\a".symbol),
        ":\"" => "\\a".symbol,
      }
      it_parses_literal "\\", {
        "%q[" => "\\".string,
        "%Q[" => "Unterminated string literal",
        "%["  => "Unterminated string literal",
        "\""  => "Unterminated string literal",
        "%r[" => "Unterminated regular expression",
        "/"   => "Unterminated regular expression",
        "%x[" => "Unterminated command literal",
        "`"   => "Unterminated command literal",
        "%w[" => "Unterminated string array literal",
        "%W[" => "Unterminated string array literal",
        "%i[" => "Unterminated symbol array literal",
        ":\"" => "unterminated quoted symbol",
      }
      it_parses_literal "\\\\", {
        "%q[" => "\\\\".string,
        "%Q[" => "\\".string,
        "%["  => "\\".string,
        "\""  => "\\".string,
        "%r[" => regex("\\\\"),
        "/"   => regex("\\\\"),
        "%x[" => command("\\"),
        "`"   => command("\\"),
        "%w[" => string_array("\\".string),
        "%W[" => string_array("\\".string),
        "%i[" => symbol_array("\\".symbol),
        ":\"" => "\\".symbol,
      }
      it_parses_literal "\\\\\\", {
        "%q[" => "\\\\\\".string,
        "%Q[" => "Unterminated string literal",
        "%["  => "Unterminated string literal",
        "\""  => "Unterminated string literal",
        "%r[" => "Unterminated regular expression",
        "/"   => "Unterminated regular expression",
        "%x[" => "Unterminated command literal",
        "`"   => "Unterminated command literal",
        "%w[" => "Unterminated string array literal",
        "%W[" => "Unterminated string array literal",
        "%i[" => "Unterminated symbol array literal",
        ":\"" => "unterminated quoted symbol",
      }
    end

    it_parses "%W[ foo]", (["foo".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[foo ]", (["foo".string] of ASTNode).array_of(Path.global("String"))
    it_parses %q(%W[ #{1}]), ([StringInterpolation.new([1.int32] of ASTNode)] of ASTNode).array_of(Path.global("String"))
    it_parses %q(%W[#{1} ]), ([StringInterpolation.new([1.int32] of ASTNode)] of ASTNode).array_of(Path.global("String"))

    it_parses %(%W{hello \\n world}), (["hello".string, "\n".string, "world".string] of ASTNode).array_of(Path.global("String"))
    it_parses %(%w{hello \\n world}), (["hello".string, "\\n".string, "world".string] of ASTNode).array_of(Path.global("String"))

    it_parses "%W[a\nb]", (["a".string, "b".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[a\tb]", (["a".string, "b".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[a\r\nb]", (["a".string, "b".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[a\\nb]", (["a\nb".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[a\\tb]", (["a\tb".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[a\\rb]", (["a\rb".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[a\\\nb]", (["ab".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[a\\\n b]", (["ab".string] of ASTNode).array_of(Path.global("String"))
    it_parses "%W[a\\u{61}b]", (["aab".string] of ASTNode).array_of(Path.global("String"))

    describe "string array" do
      describe "parses %W interpolation into StringInterpolation" do
        it_parses %q[%W(one #{two} three)], ([
          "one".string,
          StringInterpolation.new([Call.new(nil, "two")] of ASTNode),
          "three".string,
        ] of ASTNode).array_of(Path.global("String"))
      end

      describe "parses %w without interpolation (keeps literal)" do
        it_parses %q[%w(one #{two} three)], ([
          "one".string,
          %q(#{two}).string,
          "three".string,
        ] of ASTNode).array_of(Path.global("String"))
      end

      describe "parses %W with escaped interpolation (keeps literal)" do
        it_parses %q[%W(one \#{two} three)], ([
          "one".string,
          %q(#{two}).string,
          "three".string,
        ] of ASTNode).array_of(Path.global("String"))
      end

      describe "collapses interpolation of string literal in %W" do
        it_parses %q[%W(one #{"two three"} four)], ([
          "one".string, "two three".string,
          "four".string,
        ] of ASTNode).array_of(Path.global("String"))
      end

      describe "keeps StringInterpolation for non-string expressions" do
        it_parses %q[%W(one #{two.bar} three)], ([
          "one".string,
          StringInterpolation.new([Call.new(Call.new(nil, "two"), "bar")] of ASTNode),
          "three".string,
        ] of ASTNode).array_of(Path.global("String"))
      end

      describe "raises on unterminated interpolation in %W" do
        assert_syntax_error(%q[%W(one #{two)], "Unterminated string interpolation")
      end

      describe "splat" do
        it_parses %q(%W[#{*%w(one two)}]), ([Splat.new((["one".string, "two".string] of ASTNode).array_of(Path.global("String")))] of ASTNode).array_of(Path.global("String"))
        it_parses %q(%W[#{*a}]), ([Splat.new(Call.new(nil, "a"))] of ASTNode).array_of(Path.global("String"))

        assert_syntax_error(%q(%W[a#{*b}]), "splat interpolation must be the only piece in a string array element")
        assert_syntax_error(%q(%W[#{a}#{*b}]), "splat interpolation must be the only piece in a string array element")
        assert_syntax_error(%q(%W[#{*a}b]), "splat interpolation must be the only piece in a string array element")
        assert_syntax_error(%q(%W[#{*a}#{b}]), "splat interpolation must be the only piece in a string array element")
      end
    end

    assert_syntax_error "%w(", "Unterminated string array literal"
    assert_syntax_error "%w{one}}", "expecting token 'EOF', not '}'"
    assert_syntax_error "%w{{one}", "Unterminated string array literal"
    assert_syntax_error "%W(", "Unterminated string array literal"
    assert_syntax_error "%W{one}}", "expecting token 'EOF', not '}'"
    assert_syntax_error "%W{{one}", "Unterminated string array literal"
    assert_syntax_error "%i(", "Unterminated symbol array literal"
    assert_syntax_error "%i{one}}", "expecting token 'EOF', not '}'"
    assert_syntax_error "%i{{one}", "Unterminated symbol array literal"
    assert_syntax_error "%x(", "Unterminated command literal"
    assert_syntax_error "%r(", "Unterminated regular expression"
    assert_syntax_error "%q(", "Unterminated string literal"
    assert_syntax_error "%Q(", "Unterminated string literal"
    assert_syntax_error "<<-HEREDOC", "Unexpected EOF on heredoc identifier"
    assert_syntax_error "<<-HEREDOC\n", "Unterminated heredoc"
    assert_syntax_error "<<-'HEREDOC'", "Unexpected EOF on heredoc identifier"
    assert_syntax_error "<<-'HEREDOC'\n", "Unterminated heredoc"

    assert_syntax_error "[1\n,2]", "expecting token ']', not ','"
    assert_syntax_error "{1\n,2}", "expecting token '}', not ','"
    assert_syntax_error "{1, 2\n,3}", "expecting token '}', not ','"
    assert_syntax_error "{1 => 2\n,3 => 4}", "expecting token '}', not ','"
    assert_syntax_error "foo(1\n,2)", "expecting token ')', not ','"
    assert_syntax_error "foo(a: 1\n,b: 2)", "expecting token ')', not ','"
    assert_syntax_error "def foo(x\n,y); 1; end", "expecting token ')', not ','"
    assert_syntax_error "macro foo(x\n,y); 1; end", "expecting token ')', not ','"
    assert_syntax_error "class Foo(X\n,Y); 1; end", "expecting token ')', not ','"
    assert_syntax_error "Foo(X\n,Y)", "expecting token ')', not ','"
    assert_syntax_error "Foo(x: X\n,y: Y)", "expecting token ')', not ','"

    it_parses "annotation Foo; end", AnnotationDef.new("Foo".path)
    it_parses "annotation Foo\n\nend", AnnotationDef.new("Foo".path)
    it_parses "annotation Foo::Bar\n\nend", AnnotationDef.new(Path.new("Foo", "Bar"))

    it_parses %(annotation Foo\nend\nrequire "bar"), [AnnotationDef.new("Foo".path), Require.new("bar")]

    assert_syntax_error "def foo(x : *Int32); end", "invalid type splat"
    assert_syntax_error "def foo(x : (*Int32)); end", "invalid type splat"
    assert_syntax_error "def foo(x : Int32, Int32); end"
    assert_syntax_error "def foo(x : (Int32, Int32)); end"
    assert_syntax_error "def foo(x : (Int32, Int32) | Int32); end"
    assert_syntax_error "def foo(x : Int32 | (Int32, Int32)); end"
    assert_syntax_error "def foo(x : {Int32, (Int32, Int32)}); end"
    assert_syntax_error "def foo(x : 1); end"
    assert_syntax_error "def foo(x : {sizeof(Int32), 2}); end"
    assert_syntax_error "def foo(x : Array({sizeof(Int32), 2})); end"

    it "gets corrects of ~" do
      node = Parser.parse("\n  ~1")
      loc = node.location.should_not be_nil
      loc.line_number.should eq(2)
      loc.column_number.should eq(3)
    end

    it "gets corrects end location for var" do
      parser = Parser.new("foo = 1\nfoo; 1")
      node = parser.parse.as(Expressions).expressions[1]
      end_loc = node.end_location.should_not be_nil
      end_loc.line_number.should eq(2)
      end_loc.column_number.should eq(3)
    end

    it "gets corrects end location for var + var" do
      parser = Parser.new("foo = 1\nfoo + nfoo; 1")
      node = parser.parse.as(Expressions).expressions[1].as(Call).obj.as(Var)
      end_loc = node.end_location.should_not be_nil
      end_loc.line_number.should eq(2)
      end_loc.column_number.should eq(3)
    end

    it "gets corrects end location for block with { ... }" do
      parser = Parser.new("foo { 1 + 2 }; 1")
      node = parser.parse.as(Expressions).expressions[0].as(Call)
      block = node.block.should_not be_nil
      end_loc = block.end_location.should_not be_nil
      end_loc.line_number.should eq(1)
      end_loc.column_number.should eq(13)
      node.end_location.should eq(end_loc)
    end

    it "gets corrects end location for block with do ... end" do
      parser = Parser.new("foo do\n  1 + 2\nend; 1")
      node = parser.parse.as(Expressions).expressions[0].as(Call)
      block = node.block.should_not be_nil
      end_loc = block.end_location.should_not be_nil
      end_loc.line_number.should eq(3)
      end_loc.column_number.should eq(3)
      node.end_location.should eq(end_loc)
    end

    it "gets correct location after macro with yield" do
      parser = Parser.new(<<-CRYSTAL)
        macro foo
          yield
        end

        1 + 'a'
        CRYSTAL
      node = parser.parse.as(Expressions).expressions[1]
      loc = node.location.should_not be_nil
      loc.line_number.should eq(5)
    end

    it "gets correct location with \r\n (#1558)" do
      nodes = Parser.parse("class Foo\r\nend\r\n\r\n1").as(Expressions)
      loc = nodes.last.location.should_not be_nil
      loc.line_number.should eq(4)
      loc.column_number.should eq(1)
    end

    it "sets location of enum method" do
      parser = Parser.new("enum Foo; A; def bar; end; end")
      node = parser.parse.as(EnumDef).members[1].as(Def)
      loc = node.location.should_not be_nil
      loc.line_number.should eq(1)
      loc.column_number.should eq(14)
    end

    it "gets correct location after macro with yield" do
      parser = Parser.new(%(\n  1 ? 2 : 3))
      node = parser.parse
      loc = node.location.should_not be_nil
      loc.line_number.should eq(2)
      loc.column_number.should eq(3)
    end

    it "gets correct location of empty exception handler inside def" do
      parser = Parser.new("def foo\nensure\nend")
      node = parser.parse.as(Def).body
      loc = node.location.should_not be_nil
      loc.line_number.should eq(2)
    end

    it "gets correct location of instance variable parameter assignment inside empty def" do
      parser = Parser.new("def foo(@bar)\nend")
      body = parser.parse.as(Def).body.should be_a(Expressions)
      body.location.should_not(be_nil).line_number.should eq(2)

      loc = body.expressions.first.location.should_not be_nil
      loc.line_number.should eq(1)
      loc.column_number.should eq(9)
    end

    it "sets location of +=" do
      parser = Parser.new("a = 1; a += 2")
      node = parser.parse.as(Expressions).expressions[1]

      node.name_location.should_not be_nil
      name_location = node.name_location.should_not be_nil

      name_location.line_number.should eq(1)
      name_location.column_number.should eq(10)
    end

    it "sets location of obj.x += as call" do
      parser = Parser.new("a = 1; a.x += 2")
      node = parser.parse.as(Expressions).expressions[1]

      node.name_location.should_not be_nil
      name_location = node.name_location.should_not be_nil

      name_location.line_number.should eq(1)
      name_location.column_number.should eq(12)
    end

    it "sets location of top-level fun name" do
      parser = Parser.new("fun foo; end")
      node = parser.parse.as(FunDef)

      name_location = node.name_location.should_not be_nil
      name_location.line_number.should eq(1)
      name_location.column_number.should eq(5)
    end

    it "sets location of lib fun name" do
      parser = Parser.new("lib Foo; fun foo; end")
      node = parser.parse.as(LibDef).body.as(FunDef)

      name_location = node.name_location.should_not be_nil
      name_location.line_number.should eq(1)
      name_location.column_number.should eq(14)
    end

    {
      {"def foo(bar); end", 9},
      {"def foo(bar baz); end", 13},
      {"def foo(bar  baz); end", 14},
      {"def foo(\"bar\" baz); end", 15},
      {"def foo(bar baz : Int32 = 1); end", 13},
      {"def foo(*bar); end", 10},
      {"def foo(**bar); end", 11},
      {"def foo(@bar); end", 10},
      {"def foo(@@bar); end", 11},
      {"def foo(baz @bar); end", 14},
      {"def foo(baz @@bar); end", 15},
      {"def foo(&bar); end", 10},
      {"def foo(&@bar); end", 11},
      {"macro foo(bar baz); end", 15},
    }.each do |source, column_number|
      it "sets location of parameter name in #{source.inspect}" do
        param =
          case node = Parser.new(source).parse
          when Def   then node.block_arg || node.double_splat || node.args.first
          when Macro then node.args.first
          else            fail "unexpected node: #{node}"
          end

        name_location = param.name_location.should_not be_nil
        name_location.line_number.should eq(1)
        name_location.column_number.should eq(column_number)
      end
    end

    {
      "def foo(bar); end",
      "def foo(baz bar); end",
      "def foo(@bar); end",
      "def foo(@@bar); end",
      "def foo(baz @bar); end",
      "def foo(baz @@bar); end",
      "def foo(&@bar); end",
    }.each do |source|
      it "sets correct location of parameter name in #{source.inspect}" do
        node = Parser.new(source).parse.as(Def)
        param = node.block_arg || node.args.first
        source_between(source, param.name_location, param.name_end_location).should eq("bar")
      end
    end

    it "doesn't set location of parameter name not present in the source" do
      node = Parser.new("def foo(@select); end").parse.as(Def)
      node.args.first.name.should eq("__arg0")
      node.args.first.name_location.should be_nil
    end

    it "sets correct location of proc literal" do
      parser = Parser.new("->(\n  x : Int32,\n  y : String\n) { }")
      node = parser.parse.as(ProcLiteral)
      loc = node.location.should_not be_nil
      loc.line_number.should eq(1)
      loc.column_number.should eq(1)
    end

    it "sets correct location of `else` of if statement" do
      parser = Parser.new("if foo\nelse\nend")
      node = parser.parse.as(If)
      node.location.should_not(be_nil).line_number.should eq(1)
      node.else_location.should_not(be_nil).line_number.should eq(2)
      node.end_location.should_not(be_nil).line_number.should eq(3)

      parser = Parser.new("if foo\nend")
      node = parser.parse.as(If)
      node.location.should_not(be_nil).line_number.should eq(1)
      node.else_location.should be_nil
      node.end_location.should_not(be_nil).line_number.should eq(2)
    end

    it "sets correct location of `elsif` of if statement" do
      parser = Parser.new("if foo\nelsif bar\nend")
      node = parser.parse.as(If)
      node.location.should_not(be_nil).line_number.should eq(1)
      node.else_location.should_not(be_nil).line_number.should eq(2)
      node.end_location.should_not(be_nil).line_number.should eq(3)
    end

    it "sets correct location of `else` of unless statement" do
      parser = Parser.new("unless foo\nelse\nend")
      node = parser.parse.as(Unless)
      node.location.should_not(be_nil).line_number.should eq(1)
      node.else_location.should_not(be_nil).line_number.should eq(2)
      node.end_location.should_not(be_nil).line_number.should eq(3)
    end

    it "sets correct location and end location of `begin` block" do
      parser = Parser.new("begin\nfoo\nend")
      node = parser.parse.as(Expressions)
      node.location.should_not(be_nil).line_number.should eq(1)
      node.end_location.should_not(be_nil).line_number.should eq(3)
    end

    it "sets correct location and end location of parenthesized empty block" do
      parser = Parser.new("()")
      node = parser.parse.as(Expressions)
      node.location.should_not(be_nil).column_number.should eq(1)
      node.end_location.should_not(be_nil).column_number.should eq(2)
    end

    it "sets correct location and end location of parenthesized block" do
      parser = Parser.new("(foo; bar)")
      node = parser.parse.as(Expressions)
      node.location.should_not(be_nil).column_number.should eq(1)
      node.end_location.should_not(be_nil).column_number.should eq(10)
    end

    it "sets correct locations of keywords of exception handler" do
      parser = Parser.new("begin\nrescue\nelse\nensure\nend")
      node = parser.parse.as(ExceptionHandler)
      node.location.should_not(be_nil).line_number.should eq(1)
      node.rescues.should_not(be_nil).first.location.should_not(be_nil).line_number.should eq(2)
      node.else_location.should_not(be_nil).line_number.should eq(3)
      node.ensure_location.should_not(be_nil).line_number.should eq(4)
      node.end_location.should_not(be_nil).line_number.should eq(5)
    end

    it "sets correct locations of macro if / else" do
      parser = Parser.new(<<-CRYSTAL)
        {% if 1 == val %}
          "one!"
          "bar"
        {% else %}
          "not one"
          "bar"
        {% end %}
        CRYSTAL

      node = parser.parse.as MacroIf

      location = node.cond.location.should_not be_nil
      location.line_number.should eq 1
      location = node.cond.end_location.should_not be_nil
      location.line_number.should eq 1

      location = node.then.location.should_not be_nil
      location.line_number.should eq 1
      location = node.then.end_location.should_not be_nil
      location.line_number.should eq 4

      location = node.else.location.should_not be_nil
      location.line_number.should eq 4
      location = node.else.end_location.should_not be_nil
      location.line_number.should eq 7
    end

    it "sets correct locations of macro if / elsif" do
      parser = Parser.new(<<-CRYSTAL)
        {% if 1 == val %}
          "one!"
          "bar"
        {% elsif 2 == val %}
          "not one"
          "bar"
        {% end %}
        CRYSTAL

      node = parser.parse.as MacroIf

      location = node.cond.location.should_not be_nil
      location.line_number.should eq 1
      location = node.cond.end_location.should_not be_nil
      location.line_number.should eq 1

      location = node.then.location.should_not be_nil
      location.line_number.should eq 1
      location = node.then.end_location.should_not be_nil
      location.line_number.should eq 4

      location = node.else.location.should_not be_nil
      location.line_number.should eq 4
      location = node.else.end_location.should_not be_nil
      location.line_number.should eq 7
    end

    it "sets correct locations of macro if / else / elsif" do
      parser = Parser.new(<<-CRYSTAL)
        {% if 1 == val %}
          "one!"
          "bar"
        {% elsif 2 == val %}
          "not one"
          "bar"
        {% else %}
          "biz"
          "blah"
        {% end %}
        CRYSTAL

      node = parser.parse.as MacroIf

      location = node.cond.location.should_not be_nil
      location.line_number.should eq 1
      location = node.cond.end_location.should_not be_nil
      location.line_number.should eq 1

      location = node.then.location.should_not be_nil
      location.line_number.should eq 1
      location = node.then.end_location.should_not be_nil
      location.line_number.should eq 4

      location = node.else.location.should_not be_nil
      location.line_number.should eq 4
      location = node.else.end_location.should_not be_nil
      location.line_number.should eq 10
    end

    it "sets the correct location for MacroExpressions in a MacroIf" do
      parser = Parser.new(<<-CRYSTAL)
        {% if 1 == 2 %}
          {{2 * 2}}
        {% else %}
           {%
             1 + 1
             2 + 2
           %}
        {% end %}
        CRYSTAL

      node = parser.parse.should be_a MacroIf
      location = node.location.should_not be_nil
      location.line_number.should eq 1
      location.column_number.should eq 1

      then_node = node.then.should be_a Expressions
      then_node_location = then_node.location.should_not be_nil
      then_node_location.line_number.should eq 1
      then_node_location = then_node.end_location.should_not be_nil
      then_node_location.line_number.should eq 3

      then_node_location = then_node.expressions[1].location.should_not be_nil
      then_node_location.line_number.should eq 2
      then_node_location.column_number.should eq 3
      then_node_location = then_node.expressions[1].end_location.should_not be_nil
      then_node_location.line_number.should eq 2
      then_node_location.column_number.should eq 11

      else_node = node.else.should be_a Expressions
      else_node_location = else_node.location.should_not be_nil
      else_node_location.line_number.should eq 3
      else_node_location = else_node.end_location.should_not be_nil
      else_node_location.line_number.should eq 8

      else_node = node.else.should be_a Expressions
      else_node_location = else_node.expressions[1].location.should_not be_nil
      else_node_location.line_number.should eq 4
      else_node_location = else_node.expressions[1].end_location.should_not be_nil
      else_node_location.line_number.should eq 7
    end

    it "sets correct location of Begin within another node" do
      parser = Parser.new(<<-CRYSTAL)
        macro finished
          {% begin %}
            {{2 * 2}}
             {%
               1 + 1
               2 + 2
             %}
          {% end %}
        end
        CRYSTAL

      node = parser.parse.should be_a Macro
      node = node.body.should be_a Expressions
      node = node.expressions[1].should be_a MacroIf

      location = node.location.should_not be_nil
      location.line_number.should eq 2
      location = node.end_location.should_not be_nil
      location.line_number.should eq 8
    end

    it "sets correct location of MacroIf within another node" do
      parser = Parser.new(<<-CRYSTAL)
        macro finished
          {% if false %}
            {{2 * 2}}
             {%
               1 + 1
               2 + 2
             %}
          {% end %}
        end
        CRYSTAL

      node = parser.parse.should be_a Macro
      node = node.body.should be_a Expressions
      node = node.expressions[1].should be_a MacroIf

      location = node.location.should_not be_nil
      location.line_number.should eq 2
      location = node.end_location.should_not be_nil
      location.line_number.should eq 8
    end

    it "sets correct location of MacroIf (unless) within another node" do
      parser = Parser.new(<<-CRYSTAL)
        macro finished
          {% unless false %}
            {{2 * 2}}
             {%
               1 + 1
               2 + 2
             %}
          {% end %}
        end
        CRYSTAL

      node = parser.parse.should be_a Macro
      node = node.body.should be_a Expressions
      node = node.expressions[1].should be_a MacroIf

      location = node.location.should_not be_nil
      location.line_number.should eq 2
      location = node.end_location.should_not be_nil
      location.line_number.should eq 8
    end

    it "sets correct location for output macro expression in for loop" do
      parser = Parser.new(<<-CRYSTAL)
        {% for foo in bar %}
          {{ if true
                foo
                bar
              end }}
        {% end %}
        CRYSTAL

      node = parser.parse.should be_a MacroFor
      node = node.body.should be_a Expressions

      node = node.expressions[1].should be_a MacroExpression

      location = node.location.should_not be_nil
      location.line_number.should eq 2
      location = node.end_location.should_not be_nil
      location.line_number.should eq 5

      node = node.exp.should be_a If

      location = node.location.should_not be_nil
      location.line_number.should eq 2
      location = node.end_location.should_not be_nil
      location.line_number.should eq 5
    end

    it "keeps the source of a macro verbatim block" do
      parser = Parser.new(<<-CRYSTAL)
        macro finished
          {% verbatim do %}
            # comment
            {% x = "a
              b" %}
            {{ x }}
          {% end %}
        end
        CRYSTAL

      node = parser.parse.should be_a Macro
      node = node.body.should be_a Expressions
      node = node.expressions[1].should be_a MacroVerbatim
      node.source.should eq(%(\n    # comment\n    {% x = "a\n      b" %}\n    {{ x }}\n  ))
    end

    it "skips the whitespace after `%}\\` in the source of a macro verbatim block" do
      parser = Parser.new("macro finished\n  {% verbatim do %}\\\n    1\n  {%end%}\nend")

      node = parser.parse.should be_a Macro
      node = node.body.should be_a Expressions
      node = node.expressions[1].should be_a MacroVerbatim
      node.exp.should eq(MacroLiteral.new("1\n  "))
      node.source.should eq("1\n  ")
    end

    it "sets correct location for single node within another node" do
      parser = Parser.new(<<-CRYSTAL)
        macro finished
          {% verbatim do %}
            {%

              a = 1 %}
          {% end %}
        end
        CRYSTAL

      node = parser.parse.should be_a Macro
      node = node.body.should be_a Expressions
      node = node.expressions[1].should be_a MacroVerbatim
      node = node.exp.should be_a Expressions
      node = node.expressions[1].should be_a MacroExpression

      location = node.location.should_not be_nil
      location.line_number.should eq 3
      location = node.end_location.should_not be_nil
      location.line_number.should eq 5

      assign = node.exp.should be_a Assign

      location = assign.location.should_not be_nil
      location.line_number.should eq 5
      location = assign.end_location.should_not be_nil
      location.line_number.should eq 5

      target = assign.target.should be_a Var

      location = target.location.should_not be_nil
      location.line_number.should eq 5
      location = target.end_location.should_not be_nil
      location.line_number.should eq 5

      value = assign.value.should be_a NumberLiteral

      location = value.location.should_not be_nil
      location.line_number.should eq 5
      location = value.end_location.should_not be_nil
      location.line_number.should eq 5
    end

    it "sets correct location for multiple nodes within another node" do
      parser = Parser.new(<<-CRYSTAL)
        macro finished
          {% verbatim do %}
            {%


              a = 1
              b = 2 %}
          {% end %}
        end
        CRYSTAL

      node = parser.parse.should be_a Macro
      node = node.body.should be_a Expressions
      node = node.expressions[1].should be_a MacroVerbatim
      node = node.exp.should be_a Expressions
      node = node.expressions[1].should be_a MacroExpression

      location = node.location.should_not be_nil
      location.line_number.should eq 3
      location = node.end_location.should_not be_nil
      location.line_number.should eq 7

      node = node.exp.should be_a Expressions
      assign = node.expressions[0].should be_a Assign

      location = assign.location.should_not be_nil
      location.line_number.should eq 6
      location = assign.end_location.should_not be_nil
      location.line_number.should eq 6

      target = assign.target.should be_a Var

      location = target.location.should_not be_nil
      location.line_number.should eq 6
      location = target.end_location.should_not be_nil
      location.line_number.should eq 6

      value = assign.value.should be_a NumberLiteral

      location = value.location.should_not be_nil
      location.line_number.should eq 6
      location = value.end_location.should_not be_nil
      location.line_number.should eq 6

      assign = node.expressions[1].should be_a Assign

      location = assign.location.should_not be_nil
      location.line_number.should eq 7
      location = assign.end_location.should_not be_nil
      location.line_number.should eq 7

      target = assign.target.should be_a Var

      location = target.location.should_not be_nil
      location.line_number.should eq 7
      location = target.end_location.should_not be_nil
      location.line_number.should eq 7

      value = assign.value.should be_a NumberLiteral

      location = value.location.should_not be_nil
      location.line_number.should eq 7
      location = value.end_location.should_not be_nil
      location.line_number.should eq 7
    end

    it "sets correct locations of MacroVar in MacroIf / else" do
      parser = Parser.new(<<-CRYSTAL)
        {% if true %}
          %a = {{ 1 + 1 }}
        {% else %}
          %b = {{ 2 + 2 }}
        {% end %}
        CRYSTAL

      node = parser.parse.should be_a MacroIf

      assert_location node.cond, 1, 1

      then_node = node.then.should be_a Expressions
      then_node = then_node.expressions[1].should be_a MacroVar
      assert_location then_node, 2, 2

      else_node = node.else.should be_a Expressions
      else_node = else_node.expressions[1].should be_a MacroVar
      assert_location else_node, 4, 4
    end

    it "sets correct location of trailing ensure" do
      parser = Parser.new("foo ensure bar")
      node = parser.parse.as(ExceptionHandler)
      ensure_location = node.ensure_location.should_not(be_nil)
      ensure_location.line_number.should eq(1)
      ensure_location.column_number.should eq(5)
    end

    it "sets correct location of trailing ensure in an assignment" do
      source = "foo = do_foo ensure bar"
      parser = Parser.new(source)
      node = parser.parse.as(Assign).value.should be_a(ExceptionHandler)
      node_source(source, node).should eq("do_foo ensure bar")
    end

    it "sets correct location of trailing rescue" do
      source = "foo rescue bar"
      parser = Parser.new(source)
      node = parser.parse.as(ExceptionHandler).rescues.should_not(be_nil)[0]
      node_source(source, node).should eq("rescue bar")
    end

    it "sets correct location of trailing rescue in an assignment" do
      source = "foo = do_foo rescue bar"
      parser = Parser.new(source)
      node = parser.parse.as(Assign).value.should be_a(ExceptionHandler)
      node_source(source, node).should eq("do_foo rescue bar")
    end

    it "sets correct location of call name" do
      source = "foo(bar)"
      node = Parser.new(source).parse.as(Call)
      source_between(source, node.name_location, node.name_end_location).should eq("foo")
    end

    it "sets correct location of call name in operator assignment" do
      source = "@foo.bar += 1"
      node = Parser.parse(source).as(OpAssign).target.as(Call)
      source_between(source, node.name_location, node.name_end_location).should eq("bar")
    end

    {
      "a < b"       => "<",
      "a <= b"      => "<=",
      "a >= b"      => ">=",
      "a == b"      => "==",
      "a != b"      => "!=",
      "a === b"     => "===",
      "a =~ b"      => "=~",
      "a <=> b"     => "<=>",
      "a.<=(b)"     => "<=",
      "a.==(b)"     => "==",
      "a.[](1)"     => "[]",
      "a.[]=(1, 2)" => "[]=",
      "a.foo = 1"   => "foo",
      "a.foo=(1)"   => "foo",
      "-a"          => "-",
    }.each do |source, name|
      it "sets correct location of call name in #{source.inspect}" do
        node = Parser.parse(source).as(Call)
        source_between(source, node.name_location, node.name_end_location).should eq(name)
      end
    end

    it "sets correct location of call name in setter with implicit object" do
      ["foo &.bar = 1", "foo &.bar=(1)"].each do |source|
        node = Parser.parse(source).as(Call).block.should_not(be_nil).body.as(Call)
        node.name.should eq("bar=")
        source_between(source, node.name_location, node.name_end_location).should eq("bar")
      end
    end

    ["a[1]", "a[1]?", "a[1] = 2", "foo &.[1] = 2", "foo &.bar[1] = 2"].each do |source|
      it "doesn't set name size of index call in #{source.inspect}" do
        node = Parser.parse(source).as(Call)
        node = node.block.should_not(be_nil).body.as(Call) if node.block
        node.name_size.should eq(0)
        node.name_end_location.should be_nil
      end
    end

    it "retains name size when cloning a call" do
      Parser.parse("a == b").clone.name_size.should eq(2)
      Parser.parse("a.foo = 1").clone.name_size.should eq(3)
      Parser.parse("a[1]").clone.name_size.should eq(0)
    end

    it "sets correct location of element in array literal" do
      source = "%i(foo bar)"
      elements = Parser.new(source).parse.as(ArrayLiteral).elements
      node_source(source, elements[0]).should eq("foo")
      node_source(source, elements[1]).should eq("bar")
    end

    it "sets correct location of implicit tuple literal of multi-return" do
      source = "def foo; return 1, 2; end"
      node = Parser.new(source).parse.as(Def).body.as(Return).exp.should_not be_nil
      node_source(source, node).should eq("1, 2")
    end

    it "sets correct location of var in type declaration" do
      source = "foo : Int32"
      node = Parser.new(source).parse.as(TypeDeclaration).var
      node_source(source, node).should eq("foo")

      source = "begin : Int32"
      node = Parser.new(source).parse.as(TypeDeclaration).var
      node_source(source, node).should eq("begin")
    end

    it "sets correct location of offset in offsetof" do
      source = "offsetof(Foo, @bar)"
      node = Parser.parse(source).as(OffsetOf)
      node_source(source, node.offset).should eq("@bar")

      source = "offsetof(Foo, 12)"
      node = Parser.parse(source).as(OffsetOf)
      node_source(source, node.offset).should eq("12")
    end

    it "sets correct location of var in proc pointer" do
      source = "foo : Foo; ->foo.bar"
      expressions = Parser.new(source).parse.as(Expressions).expressions
      node = expressions[1].as(ProcPointer).obj.should_not be_nil
      node_source(source, node).should eq("foo")
    end

    it "sets correct location of block parameters" do
      source = "foo { |a, *b, _| }"
      node = Parser.parse(source).as(Call).block.should_not be_nil
      node_source(source, node.args[0]).should eq("a")
      node_source(source, node.args[1]).should eq("b")
      node_source(source, node.args[2]).should eq("_")
    end

    it "sets correct location of unpacked block parameters" do
      source = "foo do |a, (b, *(c, _), (d, *_))| end"
      node = Parser.parse(source).as(Call).block.should_not be_nil
      node_source(source, node.args[0]).should eq("a")
      node_source(source, node.args[1]).should eq("(b, *(c, _), (d, *_))")

      unpack = node.unpacks.should_not(be_nil)[1]
      node_source(source, unpack).should eq("(b, *(c, _), (d, *_))")
      node_source(source, unpack.expressions[0]).should eq("b")

      splat = unpack.expressions[1].as(Splat)
      node_source(source, splat).should eq("*(c, _)")

      nested = splat.exp.as(Expressions)
      node_source(source, nested).should eq("(c, _)")
      node_source(source, nested.expressions[0]).should eq("c")
      node_source(source, nested.expressions[1]).should eq("_")

      nested = unpack.expressions[2].as(Expressions)
      node_source(source, nested).should eq("(d, *_)")
      node_source(source, nested.expressions[1]).should eq("*_")
      node_source(source, nested.expressions[1].as(Splat).exp).should eq("_")
    end

    it "sets correct location of var in macro for loop" do
      source = "{% for foo, bar in baz %} {% end %}"
      node = Parser.new(source).parse.as(MacroFor)
      node_source(source, node.vars[0]).should eq("foo")
      node_source(source, node.vars[1]).should eq("bar")
    end

    it "sets correct location of macro control nodes inside macro body" do
      source = <<-CRYSTAL
        macro foo
          {% for x in y %}{{ x }}{% end %}
          {% verbatim do %}{{ z }}{% end %}
          {% begin %}a{% end %}
          {% if a %}b{% end %}
        end
        CRYSTAL

      expressions = Parser.parse(source).as(Macro).body.as(Expressions).expressions
      node_source(source, expressions[1].as(MacroFor)).should eq("{% for x in y %}{{ x }}{% end %}")
      node_source(source, expressions[3].as(MacroVerbatim)).should eq("{% verbatim do %}{{ z }}{% end %}")
      node_source(source, expressions[5].as(MacroIf)).should eq("{% begin %}a{% end %}")
      node_source(source, expressions[7].as(MacroIf)).should eq("{% if a %}b{% end %}")
    end

    it "sets correct location of receiver var in method def" do
      source = "def foo.bar; end"
      node = Parser.new(source).parse.as(Def).receiver.should_not be_nil
      node_source(source, node).should eq("foo")
    end

    it "sets correct location of rescue with empty body" do
      source = "begin\n  1\nrescue Foo\nrescue e : Bar | Baz\nrescue e\nelse\n  2\nend"
      rescues = Parser.parse(source).as(ExceptionHandler).rescues.should_not be_nil
      node_source(source, rescues[0]).should eq("rescue Foo")
      node_source(source, rescues[1]).should eq("rescue e : Bar | Baz")
      node_source(source, rescues[2]).should eq("rescue e")

      source = "def foo\n  1\nrescue\nensure\n  2\nend"
      rescues = Parser.parse(source).as(Def).body.as(ExceptionHandler).rescues.should_not be_nil
      node_source(source, rescues[0]).should eq("rescue")
    end

    it "sets correct location of vars in C struct" do
      source = "lib Foo; struct Bar; fizz, buzz : Int32; end; end"
      expressions = Parser.new(source).parse.as(LibDef).body.as(CStructOrUnionDef).body.as(Expressions).expressions
      node_source(source, expressions[0].as(TypeDeclaration).var).should eq("fizz")
      node_source(source, expressions[1].as(TypeDeclaration).var).should eq("buzz")
    end

    it "sets correct location of a parenthesized union" do
      source = "foo : (String | Nil) | Foo"
      node = Parser.new(source).parse.as(TypeDeclaration)

      union = node.declared_type.should be_a Union
      node_source(source, union)
        .should eq("(String | Nil) | Foo")

      inner_union = union.types.first.should be_a Union
      node_source(source, inner_union)
        .should eq("(String | Nil)")
    end

    it "sets correct location of a parenthesized proc notation" do
      source = "foo : Foo | (A, B -> C)"
      node = Parser.new(source).parse.as(TypeDeclaration)

      union = node.declared_type.should be_a Union
      node_source(source, union)
        .should eq("Foo | (A, B -> C)")

      inner_union = union.types.last.should be_a Union
      node_source(source, inner_union)
        .should eq("(A, B -> C)")

      proc_notation = inner_union.types.first.should be_a ProcNotation
      node_source(source, proc_notation)
        .should eq("A, B -> C")
    end

    it "sets correct location of a proc notation with nested proc notation input" do
      source = "foo : (A, B -> C) -> D"
      node = Parser.new(source).parse.as(TypeDeclaration)

      proc_notation = node.declared_type.should be_a ProcNotation
      node_source(source, proc_notation)
        .should eq("(A, B -> C) -> D")

      inputs = proc_notation.inputs.should be_a(Array(ASTNode))
      input = inputs.first.should be_a ProcNotation
      node_source(source, input)
        .should eq("A, B -> C")
    end

    it "sets correct location of a proc notation with nested proc notation input in generic" do
      source = "Foo((A -> B) -> C)"
      node = Parser.new(source).parse.as(Generic)

      proc_notation = node.type_vars.first.should be_a ProcNotation
      node_source(source, proc_notation)
        .should eq("(A -> B) -> C")
    end

    it "doesn't override yield with macro yield" do
      parser = Parser.new("def foo; yield 1; {% begin %} yield 1 {% end %}; end")
      a_def = parser.parse.as(Def)
      a_def.block_arity.should eq(1)
    end

    it "correctly computes line number after `\\{%\n` (#9857)" do
      code = <<-CRYSTAL
      macro foo
        \\{%
          1
        %}
      end

      1
      CRYSTAL

      exps = Parser.parse(code).as(Expressions)
      exps.expressions[1].location.should_not(be_nil).line_number.should eq(7)
    end

    it "sets correct location for fun def" do
      source = "lib LibFoo; fun foo(x : Int32); end"
      node = Parser.new(source).parse.as(LibDef).body

      node_source(source, node).should eq("fun foo(x : Int32)")
    end

    it "sets correct location of class variable in enum" do
      source = "enum X\n  A\n  @@foo = nil.as(Int32?)\nend"
      node = Parser.parse(source).as(EnumDef).members[1].as(Assign)
      node_source(source, node).should eq("@@foo = nil.as(Int32?)")
      node_source(source, node.target).should eq("@@foo")
    end

    it "sets correct location for fun def with return type" do
      source = "lib LibFoo; fun foo(x : Int32) : Void; end"
      node = Parser.new(source).parse.as(LibDef).body

      node_source(source, node).should eq("fun foo(x : Int32) : Void")
    end

    it "sets correct location for fun def with generic return type" do
      source = "lib Foo\n  fun foo : Pointer(Int32)\n  fun bar = \"bar\" : Int32*\nend"
      body = Parser.new(source).parse.as(LibDef).body.as(Expressions)

      node_source(source, body.expressions[0]).should eq("fun foo : Pointer(Int32)")
      node_source(source, body.expressions[1]).should eq("fun bar = \"bar\" : Int32*")
    end

    it "sets correct location for fun def without parameters and return type" do
      source = "lib Foo\n  fun foo\n  fun bar = baz\n  fun qux = \"qux\"\nend"
      body = Parser.new(source).parse.as(LibDef).body.as(Expressions)

      node_source(source, body.expressions[0]).should eq("fun foo")
      node_source(source, body.expressions[1]).should eq("fun bar = baz")
      node_source(source, body.expressions[2]).should eq("fun qux = \"qux\"")
    end

    it "sets correct location of type def and external variable in lib" do
      source = "lib Foo\n  type Bar = Int32 -> Void\n  $baz = Qux : Int32*\nend"
      body = Parser.new(source).parse.as(LibDef).body.as(Expressions)

      node_source(source, body.expressions[0].as(TypeDef)).should eq("type Bar = Int32 -> Void")
      node_source(source, body.expressions[1].as(ExternalVar)).should eq("$baz = Qux : Int32*")
      node_source(source, body).should eq("type Bar = Int32 -> Void\n  $baz = Qux : Int32*")
    end

    it "sets correct location for fun def on multiple lines" do
      source = "lib LibFoo\nfun foo(\n    x : Int32\n  )\nend"
      node = Parser.new(source).parse.as(LibDef).body

      node_source(source, node).should eq("fun foo(\n    x : Int32\n  )")
    end

    it "sets correct location of macro literal with heredoc" do
      source = "x\n{% if a %}\n  foo <<-X\n    bar\n    X\n  baz\n{% end %}"
      node = Parser.parse(source).as(Expressions).expressions[1].as(MacroIf)
      node_source(source, node.then).should eq("\n  foo <<-X\n    bar\n    X\n  baz\n")

      source = "macro foo\n  {% if a %}\n    bar <<-'X'\n      baz\n      X\n  {% end %}\nend"
      node = Parser.parse(source).as(Macro).body.as(Expressions).expressions[1].as(MacroIf)
      node_source(source, node.then).should eq("\n    bar <<-'X'\n      baz\n      X\n  ")
    end

    it "sets correct location for fun def with body" do
      source = "fun foo(x : Int32) : Void\nend"
      node = Parser.new(source).parse.as(FunDef)

      node_source(source, node).should eq("fun foo(x : Int32) : Void\nend")
    end

    it "sets correct location of parameters in def" do
      source = "def foo(a, b : Int32, e f, @g, @@h, c = 1, d : Int32 = 2, j = __LINE__, *i, **k : Int32, &l : Int32 ->); end"
      a_def = Parser.parse(source).as(Def)
      args = a_def.args
      node_source(source, args[0]).should eq("a")
      node_source(source, args[1]).should eq("b : Int32")
      node_source(source, args[2]).should eq("e f")
      node_source(source, args[3]).should eq("@g")
      node_source(source, args[4]).should eq("@@h")
      node_source(source, args[5]).should eq("c = 1")
      node_source(source, args[6]).should eq("d : Int32 = 2")
      node_source(source, args[7]).should eq("j = __LINE__")
      node_source(source, args[8]).should eq("i")
      node_source(source, a_def.double_splat.should_not be_nil).should eq("k : Int32")
      node_source(source, a_def.block_arg.should_not be_nil).should eq("l : Int32 ->")
    end

    it "sets correct location of anonymous parameters in def" do
      source = "def foo(*, a, &); end"
      a_def = Parser.parse(source).as(Def)
      node_source(source, a_def.args[0]).should eq("*")
      node_source(source, a_def.args[1]).should eq("a")
      node_source(source, a_def.block_arg.should_not be_nil).should eq("&")
    end

    it "sets correct location of splat restriction of parameter in def" do
      source = "def foo(*a : *T, **b : **U); end"
      a_def = Parser.parse(source).as(Def)
      node_source(source, a_def.args[0]).should eq("a : *T")
      node_source(source, a_def.args[0].restriction.should_not be_nil).should eq("*T")
      node_source(source, a_def.double_splat.should_not be_nil).should eq("b : **U")
    end

    it "sets correct location of instance and class variable parameter assignments in def" do
      source = "def foo(@a); end"
      body = Parser.parse(source).as(Def).body.as(Expressions)
      node_source(source, body).should eq("end")

      assign = body.expressions[0].as(Assign)
      node_source(source, assign).should eq("@a")
      node_source(source, assign.target).should eq("@a")
      node_source(source, assign.value).should eq("@a")

      source = "def foo(@a, @@b); end"
      body = Parser.parse(source).as(Def).body.as(Expressions)
      node_source(source, body).should eq("end")

      assign = body.expressions[0].as(Assign)
      node_source(source, assign).should eq("@a")
      node_source(source, assign.target).should eq("@a")
      node_source(source, assign.value).should eq("@a")

      assign = body.expressions[1].as(Assign)
      node_source(source, assign).should eq("@@b")
      node_source(source, assign.target).should eq("@@b")
      node_source(source, assign.value).should eq("@@b")
    end

    it "sets correct location of instance and class variable parameter assignments with external name in def" do
      source = "def foo(x @a, y @@b)\n  1\nend"
      a_def = Parser.parse(source).as(Def)
      node_source(source, a_def.args[0]).should eq("x @a")
      node_source(source, a_def.args[1]).should eq("y @@b")

      body = a_def.body.as(Expressions)
      assign = body.expressions[0].as(Assign)
      node_source(source, assign).should eq("@a")
      node_source(source, assign.target).should eq("@a")
      node_source(source, assign.value).should eq("@a")

      assign = body.expressions[1].as(Assign)
      node_source(source, assign).should eq("@@b")
      node_source(source, assign.target).should eq("@@b")
      node_source(source, assign.value).should eq("@@b")
    end

    it "sets correct location of anonymous block parameters" do
      source = "def foo(& : Int32 ->); end"
      a_def = Parser.parse(source).as(Def)
      node_source(source, a_def.block_arg.should_not be_nil).should eq("& : Int32 ->")

      source = "macro foo(&); end"
      a_macro = Parser.parse(source).as(Macro)
      node_source(source, a_macro.block_arg.should_not be_nil).should eq("&")
    end

    it "sets correct location of parameters in macro" do
      source = "macro foo(a, b = 1, *c, &d); end"
      a_macro = Parser.parse(source).as(Macro)
      node_source(source, a_macro.args[0]).should eq("a")
      node_source(source, a_macro.args[1]).should eq("b = 1")
      node_source(source, a_macro.args[2]).should eq("c")
      node_source(source, a_macro.block_arg.should_not be_nil).should eq("d")
    end

    it "sets correct location of parameters in fun def" do
      source = "lib Foo\n  fun foo(a : Int32, b : Int32 -> Int32)\nend"
      fun_def = Parser.parse(source).as(LibDef).body.as(FunDef)
      node_source(source, fun_def.args[0]).should eq("a : Int32")
      node_source(source, fun_def.args[1]).should eq("b : Int32 -> Int32")

      source = "lib Foo\n  fun foo(Int32, Int32*)\nend"
      fun_def = Parser.parse(source).as(LibDef).body.as(FunDef)
      node_source(source, fun_def.args[0]).should eq("Int32")
      node_source(source, fun_def.args[1]).should eq("Int32*")

      source = "fun foo(a : Int32)\nend"
      fun_def = Parser.parse(source).as(FunDef)
      node_source(source, fun_def.args[0]).should eq("a : Int32")
    end

    it "sets correct location of parameter in proc literal" do
      source = "->(foo : Bar, baz) { }"
      args = Parser.parse(source).as(ProcLiteral).def.args
      node_source(source, args[0]).should eq("foo : Bar")
      node_source(source, args[1]).should eq("baz")
    end

    it "sets correct location of splat in multiple assignment" do
      source = "*foo, bar = 1, 2"
      node = Parser.parse(source).as(MultiAssign).targets[0]
      node_source(source, node).should eq("*foo")

      source = "foo, *bar = 1, 2"
      node = Parser.parse(source).as(MultiAssign).targets[1]
      node_source(source, node).should eq("*bar")
    end

    it "sets correct location of tuple type" do
      source = "x : {Foo, Bar}"
      node = Parser.parse(source).as(TypeDeclaration).declared_type
      node_source(source, node).should eq("{Foo, Bar}")
    end

    it "sets correct location of double pointer type" do
      source = "x : Foo**"
      node = Parser.parse(source).as(TypeDeclaration).declared_type.as(Generic)
      node_source(source, node).should eq("Foo**")

      node = node.type_vars.first.as(Generic)
      node_source(source, node).should eq("Foo*")

      node = node.type_vars.first
      node_source(source, node).should eq("Foo")
    end

    it "sets correct location of named tuple type" do
      source = "x : {foo: Bar}"
      node = Parser.parse(source).as(TypeDeclaration).declared_type
      node_source(source, node).should eq("{foo: Bar}")
    end

    it "sets correct location of number in type arguments" do
      source = "x : Foo(1_u8, Int32)"
      node = Parser.parse(source).as(TypeDeclaration).declared_type.as(Generic)
      node_source(source, node.type_vars[0]).should eq("1_u8")

      source = "x : Int32[16]"
      node = Parser.parse(source).as(TypeDeclaration).declared_type.as(Generic)
      node_source(source, node).should eq("Int32[16]")
      node_source(source, node.type_vars[1]).should eq("16")
    end

    it "sets correct location of argument in named tuple type" do
      source = "x : {foo: Bar}"
      node = Parser.parse(source).as(TypeDeclaration).declared_type.as(Generic).named_args.should_not(be_nil).first
      node_source(source, node).should eq("foo: Bar")
    end

    it "sets correct location of tuple in `when` of case" do
      source = "case {a, b}\nwhen {1, _}, {_, 2} then 3\nend"
      node = Parser.parse(source).as(Case)
      a_when = node.whens.first
      node_source(source, a_when).should eq("when {1, _}, {_, 2}")
      node_source(source, a_when.conds[0]).should eq("{1, _}")
      node_source(source, a_when.conds[1]).should eq("{_, 2}")
    end

    it "sets correct location of instance variable in proc pointer" do
      source = "->@foo.x"
      node = Parser.parse(source).as(ProcPointer).obj.should_not(be_nil)
      node_source(source, node).should eq("@foo")
    end

    it "sets correct location of instance variable in proc pointer" do
      source = "->@@foo.x"
      node = Parser.parse(source).as(ProcPointer).obj.should_not(be_nil)
      node_source(source, node).should eq("@@foo")
    end

    it "sets correct location of asm operands" do
      source = %(asm("nop" : "=r"(foo), "=r"( bar ) : "r"(1)))
      node = Parser.parse(source).as(Asm)
      outputs = node.outputs.should_not be_nil
      node_source(source, outputs[0]).should eq(%("=r"(foo)))
      node_source(source, outputs[1]).should eq(%("=r"( bar )))

      inputs = node.inputs.should_not be_nil
      node_source(source, inputs[0]).should eq(%("r"(1)))
    end

    it "sets correct location of annotation on method parameter" do
      source = "def x(@[Foo] y) end"
      node = Parser.parse(source).as(Def).args.first.parsed_annotations.should_not(be_nil).first
      node_source(source, node).should eq("@[Foo]")
    end

    it "sets correct location of regex match data reference" do
      source = "$12"
      node = Parser.parse(source).as(Call)
      node_source(source, node).should eq("$12")
      node_source(source, node.obj.should_not be_nil).should eq("$")
      node_source(source, node.args[0]).should eq("12")

      source = "$1?"
      node = Parser.parse(source).as(Call)
      node_source(source, node).should eq("$1?")
      node_source(source, node.obj.should_not be_nil).should eq("$")
      node_source(source, node.args[0]).should eq("1")
    end

    it "sets correct location of annotation in lib" do
      source = "lib X; @[Foo]; end"
      node = Parser.parse(source).as(LibDef).body
      node_source(source, node).should eq("@[Foo]")
    end

    it "sets correct location of implicit object in `when` of case" do
      source = "case foo\nwhen .bar?, .is_a?(Baz), .!\nend"
      conds = Parser.parse(source).as(Case).whens.first.conds

      call = conds[0].as(Call)
      node_source(source, call).should eq(".bar?")
      node_source(source, call.obj.should_not be_nil).should eq(".")

      is_a = conds[1].as(IsA)
      node_source(source, is_a).should eq(".is_a?(Baz)")
      node_source(source, is_a.obj).should eq(".")

      node = conds[2].as(Not)
      node_source(source, node.exp).should eq(".")
    end

    it "sets correct location of call chains and operators on implicit object in `when` of case" do
      source = "case foo\nwhen .bar(1).baz, .qux * 2 + 3, .x.as(T).y?, .z && w, .!.v\nend"
      conds = Parser.parse(source).as(Case).whens.first.conds

      call = conds[0].as(Call)
      node_source(source, call).should eq(".bar(1).baz")
      bar = call.obj.as(Call)
      node_source(source, bar).should eq(".bar(1)")
      node_source(source, bar.obj.should_not be_nil).should eq(".")

      add = conds[1].as(Call)
      node_source(source, add).should eq(".qux * 2 + 3")
      mul = add.obj.as(Call)
      node_source(source, mul).should eq(".qux * 2")
      qux = mul.obj.as(Call)
      node_source(source, qux).should eq(".qux")
      node_source(source, qux.obj.should_not be_nil).should eq(".")

      call = conds[2].as(Call)
      node_source(source, call).should eq(".x.as(T).y?")
      cast = call.obj.as(Cast)
      node_source(source, cast).should eq(".x.as(T)")
      x = cast.obj.as(Call)
      node_source(source, x).should eq(".x")
      node_source(source, x.obj.should_not be_nil).should eq(".")

      node = conds[3].as(And)
      node_source(source, node).should eq(".z && w")
      z = node.left.as(Call)
      node_source(source, z).should eq(".z")
      node_source(source, z.obj.should_not be_nil).should eq(".")

      call = conds[4].as(Call)
      node_source(source, call).should eq(".!.v")
      node = call.obj.as(Not)
      node_source(source, node).should eq(".!")
      node_source(source, node.exp).should eq(".")
    end

    it "sets correct location of call chains on implicit object in tuple `when` of case" do
      source = "case {foo, bar}\nwhen {.a.b, .c > 1}\nend"
      tuple = Parser.parse(source).as(Case).whens.first.conds.first.as(TupleLiteral)

      call = tuple.elements[0].as(Call)
      node_source(source, call).should eq(".a.b")
      node_source(source, call.obj.should_not be_nil).should eq(".a")

      call = tuple.elements[1].as(Call)
      node_source(source, call).should eq(".c > 1")
      c = call.obj.as(Call)
      node_source(source, c).should eq(".c")
      node_source(source, c.obj.should_not be_nil).should eq(".")
    end

    it "sets correct location of annotation in enum" do
      source = "enum X; @[Foo]; end"
      node = Parser.parse(source).as(EnumDef).members.first
      node_source(source, node).should eq("@[Foo]")
    end

    it "sets correct location of call target in operator assignment" do
      source = "foo.bar += 1"
      node = Parser.parse(source).as(OpAssign).target
      node_source(source, node).should eq("foo.bar")

      source = "@foo.bar ||= 1"
      node = Parser.parse(source).as(OpAssign).target
      node_source(source, node).should eq("@foo.bar")

      source = "foo(1).bar &&= 1"
      node = Parser.parse(source).as(OpAssign).target
      node_source(source, node).should eq("foo(1).bar")
    end

    it "sets correct location of private method in enum" do
      source = "enum X; private def foo; end; end"
      node = Parser.parse(source).as(EnumDef).members.first
      node_source(source, node).should eq("private def foo; end")
    end

    it "sets correct location of self type" do
      source = "x : self"
      node = Parser.parse(source).as(TypeDeclaration)
      node_source(source, node).should eq("x : self")
      node_source(source, node.declared_type).should eq("self")

      source = "def foo : self.class; end"
      node = Parser.parse(source).as(Def).return_type.as(Metaclass)
      node_source(source, node).should eq("self.class")
      node_source(source, node.name).should eq("self")
    end

    it "sets correct location of self superclass" do
      source = "class Foo < self; end"
      node = Parser.parse(source).as(ClassDef).superclass.should_not be_nil
      node_source(source, node).should eq("self")
    end

    it "sets correct location of nilable self type" do
      source = "x : self?"
      node = Parser.parse(source).as(TypeDeclaration)
      node_source(source, node).should eq("x : self?")

      union = node.declared_type.as(Union)
      node_source(source, union).should eq("self?")
      node_source(source, union.types[0]).should eq("self")
    end

    it "sets correct location of underscore type" do
      source = "x : _"
      node = Parser.parse(source).as(TypeDeclaration)
      node_source(source, node).should eq("x : _")
      node_source(source, node.declared_type).should eq("_")

      source = "def foo(x : _ | Int32); end"
      node = Parser.parse(source).as(Def).args[0].restriction.as(Union)
      node_source(source, node).should eq("_ | Int32")
      node_source(source, node.types[0]).should eq("_")
    end

    it "sets correct location of protected macro in enum" do
      source = "enum X; protected macro foo; end; end"
      node = Parser.parse(source).as(EnumDef).members.first
      node_source(source, node).should eq("protected macro foo; end")
    end

    it "sets correct location of `elsif` in macro if" do
      source = "{% if a %}1{% elsif b %}2{% elsif c %}3{% else %}{% if d %}4{% end %}{% end %}"
      node = Parser.parse(source).as(MacroIf)
      node_source(source, node).should eq(source)

      elsif_node = node.else.as(MacroIf)
      node_source(source, elsif_node).should eq("elsif b %}2{% elsif c %}3{% else %}{% if d %}4{% end %}{% end %}")

      elsif_node = elsif_node.else.as(MacroIf)
      node_source(source, elsif_node).should eq("elsif c %}3{% else %}{% if d %}4{% end %}{% end %}")

      node = elsif_node.else.as(MacroIf)
      node_source(source, node).should eq("{% if d %}4{% end %}")
    end

    it "sets correct location of `elsif` in macro if inside macro body" do
      source = "macro foo\n  {% if a %}1{% elsif b %}2{% end %}\nend"
      node = Parser.parse(source).as(Macro).body.as(Expressions).expressions[1].as(MacroIf)
      node_source(source, node.else).should eq("elsif b %}2{% end %}")
    end

    it "sets correct location of global path in class def" do
      source = "class ::Foo; end"
      node = Parser.parse(source).as(ClassDef).name
      node_source(source, node).should eq("::Foo")
    end

    it "sets correct location of `when` in select" do
      source = "select\nwhen foo = bar.receive\n  1\nwhen baz.receive then 2\nend"
      node = Parser.parse(source).as(Select)
      node_source(source, node.whens[0]).should eq("when foo = bar.receive")
      node_source(source, node.whens[1]).should eq("when baz.receive")
    end

    it "sets correct location of global path in annotation" do
      source = "@[::Foo]"
      node = Parser.parse(source).as(Annotation).path
      node_source(source, node).should eq("::Foo")
    end

    it "sets correct location of proc notation inputs" do
      source = "alias T = ((A), (B)) -> R"
      proc_notation = Parser.parse(source).as(Alias).value.should be_a(ProcNotation)
      inputs = proc_notation.inputs.should be_a(Array(ASTNode))
      path = inputs.first.should(be_a(Union)).types.first.should be_a(Path)
      node_source(source, path).should eq "A"
      node_source(source, inputs[1]).should eq "(B)"
    end

    it "sets correct location of proc notation inputs" do
      source = "alias T = (A) -> R"
      proc_notation = Parser.parse(source).as(Alias).value.should be_a(ProcNotation)
      inputs = proc_notation.inputs.should be_a(Array(ASTNode))
      path = inputs.first.should be_a(Path)
      node_source(source, path).should eq "A"
      node_source(source, proc_notation).should eq "(A) -> R"
    end

    it "ensure with `suffix` doesn't change the `suffix` property of the preceding exception handler" do
      parser = Parser.new("begin; 1; rescue; 2; end ensure 3")
      node = parser.parse.as(ExceptionHandler)
      node.suffix.should be_false
    end

    it "tracks columns when reparsing a signed number as a binary operation" do
      source = "1+23; 4-5"
      nodes = Parser.parse(source).as(Expressions).expressions
      node_source(source, nodes[0]).should eq("1+23")
      node_source(source, nodes[0].as(Call).args.first).should eq("23")
      node_source(source, nodes[1]).should eq("4-5")
      node_source(source, nodes[1].as(Call).args.first).should eq("5")
    end

    it "excludes whitespace before the outer call's block from its arguments" do
      source = "foo bar   do; end"
      call = Parser.parse(source).as(Call)
      node_source(source, call.args.first).should eq("bar")

      source = "x = 1; foo x do; end"
      call = Parser.parse(source).as(Expressions).expressions.last.as(Call)
      node_source(source, call.args.first).should eq("x")
    end

    it "sets correct location of short block" do
      source = "foo &.bar.baz"
      node = Parser.parse(source).as(Call).block.should_not be_nil
      node_source(source, node).should eq("&.bar.baz")

      source = "foo(&.[0] = 1)"
      node = Parser.parse(source).as(Call).block.should_not be_nil
      node_source(source, node).should eq("&.[0] = 1")

      source = "foo(&.as(Int32))"
      node = Parser.parse(source).as(Call).block.should_not be_nil
      node_source(source, node).should eq("&.as(Int32)")
    end

    it "includes the closing parenthesis and chained calls in a short block setter" do
      source = "foo &.x=(1).bar"
      call = Parser.parse(source).as(Call)
      node_source(source, call).should eq(source)
      block = call.block.should_not be_nil
      node_source(source, block).should eq("&.x=(1).bar")
      body = block.body.as(Call)
      node_source(source, body).should eq("x=(1).bar")
      node_source(source, body.obj.should_not be_nil).should eq("x=(1)")
    end

    it "sets args_in_brackets to false for `a.b`" do
      parser = Parser.new("a.b")
      node = parser.parse.as(Call)
      node.args_in_brackets?.should be_false
    end

    it "sets args_in_brackets to true for `a[b]`" do
      parser = Parser.new("a[b]")
      node = parser.parse.as(Call)
      node.args_in_brackets?.should be_true
    end
  end
end
