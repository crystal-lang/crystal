require "../../support/syntax"

private def t(kind : Crystal::Token::Kind)
  kind
end

# Lexes a macro body until its end, returning the macro variables
# found and the concatenated literal contents
private def lex_macro_body(source)
  lexer = Lexer.new(source)
  macro_vars = [] of String
  literal = String::Builder.new
  macro_state = Token::MacroState.default

  while true
    token = lexer.next_macro_token(macro_state, false)
    case token.type
    when .macro_literal?
      literal << token.value.to_s
    when .macro_var?
      macro_vars << token.value.to_s
    when .macro_end?
      break
    else
      fail "unexpected token: #{token.type}"
    end
    macro_state = token.macro_state
  end

  {macro_vars, literal.to_s}
end

# Asserts that *code* followed by ` end` lexes as a sequence of macro literals
# which together reproduce *code* verbatim, without leaving any open nesting.
private def assert_lexes_macro_literal(code : String, *, file = __FILE__, line = __LINE__)
  lexer = Lexer.new("#{code} end")

  literal = String.build do |io|
    macro_state = Token::MacroState.default
    loop do
      token = lexer.next_macro_token(macro_state, false)
      break if token.type.macro_end?

      token.type.should eq(t :MACRO_LITERAL), file: file, line: line
      io << token.value
      macro_state = token.macro_state
    end
    macro_state.nest.should eq(0), file: file, line: line
  end
  literal.should eq("#{code} "), file: file, line: line
end

describe "Lexer macro" do
  it "lexes simple macro" do
    lexer = Lexer.new(%(hello end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("hello ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with expression" do
    lexer = Lexer.new(%(hello {{world}} end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("hello ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)

    token_before_expression = token.dup

    token = lexer.next_token
    token.type.should eq(t :IDENT)
    token.value.should eq("world")

    lexer.next_token.type.should eq(t :OP_RCURLY)
    lexer.next_token.type.should eq(t :OP_RCURLY)

    token = lexer.next_macro_token(token_before_expression.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  ["begin", "do", "if", "unless", "class", "struct", "module", "def", "while", "until", "case", "macro", "fun", "lib", "union", "annotation", "select", "enum"].each do |keyword|
    it "lexes macro with #{keyword} as named argument (#17927)" do
      assert_lexes_macro_literal %(foo(#{keyword}: 1))
    end
  end

  ["begin", "do", "if", "unless", "class", "struct", "module", "def", "while", "until", "case", "macro", "fun", "lib", "union", "annotation", "select"].each do |keyword|
    it "lexes macro with nested #{keyword}" do
      lexer = Lexer.new(%(hello\n  #{keyword} {{world}} end end))

      token = lexer.next_macro_token(Token::MacroState.default, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq("hello\n  #{keyword} ")
      token.macro_state.nest.should eq(1)

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_EXPRESSION_START)

      token_before_expression = token.dup

      token = lexer.next_token
      token.type.should eq(t :IDENT)
      token.value.should eq("world")

      lexer.next_token.type.should eq(t :OP_RCURLY)
      lexer.next_token.type.should eq(t :OP_RCURLY)

      token = lexer.next_macro_token(token_before_expression.macro_state, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq(" ")

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq("end ")

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_END)
    end
  end

  it "lexes macro with nested enum" do
    lexer = Lexer.new(%(hello enum {{world}} end end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("hello ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("enum ")
    token.macro_state.nest.should eq(1)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)

    token_before_expression = token.dup

    token = lexer.next_token
    token.type.should eq(t :IDENT)
    token.value.should eq("world")

    lexer.next_token.type.should eq(t :OP_RCURLY)
    lexer.next_token.type.should eq(t :OP_RCURLY)

    token = lexer.next_macro_token(token_before_expression.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("end ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro without nested if" do
    lexer = Lexer.new(%(helloif {{world}} end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("helloif ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)

    token_before_expression = token.dup

    token = lexer.next_token
    token.type.should eq(t :IDENT)
    token.value.should eq("world")

    lexer.next_token.type.should eq(t :OP_RCURLY)
    lexer.next_token.type.should eq(t :OP_RCURLY)

    token = lexer.next_macro_token(token_before_expression.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with nested abstract def" do
    lexer = Lexer.new(%(hello\n  abstract def {{world}} end end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("hello\n  abstract def ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)

    token_before_expression = token.dup

    token = lexer.next_token
    token.type.should eq(t :IDENT)
    token.value.should eq("world")

    lexer.next_token.type.should eq(t :OP_RCURLY)
    lexer.next_token.type.should eq(t :OP_RCURLY)

    token = lexer.next_macro_token(token_before_expression.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  {"class", "struct"}.each do |keyword|
    it "lexes macro with nested abstract #{keyword}" do
      lexer = Lexer.new(%(hello\n  abstract #{keyword} Foo; end; end))

      token = lexer.next_macro_token(Token::MacroState.default, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq("hello\n  abstract #{keyword} Foo; ")
      token.macro_state.nest.should eq(1)

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq("end; ")

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_END)
    end
  end

  ["  ", "\t", " \t ", "\n", "\n    ", " \n\t", "\r\n", "\n\n"].each do |spaces|
    it "lexes macro with nested abstract def separated by #{spaces.inspect} (#17928)" do
      lexer = Lexer.new(%(hello\n  abstract#{spaces}def foo\nend))

      token = lexer.next_macro_token(Token::MacroState.default, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq("hello\n  abstract#{spaces}def foo\n")
      token.macro_state.nest.should eq(0)

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_END)
      token.line_number.should eq(3 + spaces.count('\n'))
    end

    {"class", "struct"}.each do |keyword|
      it "lexes macro with nested abstract #{keyword} separated by #{spaces.inspect} (#17928)" do
        lexer = Lexer.new(%(hello\n  abstract#{spaces}#{keyword} Foo; end; end))

        token = lexer.next_macro_token(Token::MacroState.default, false)
        token.type.should eq(t :MACRO_LITERAL)
        token.value.should eq("hello\n  abstract#{spaces}#{keyword} Foo; ")
        token.macro_state.nest.should eq(1)

        token = lexer.next_macro_token(token.macro_state, false)
        token.type.should eq(t :MACRO_LITERAL)
        token.value.should eq("end; ")

        token = lexer.next_macro_token(token.macro_state, false)
        token.type.should eq(t :MACRO_END)
        token.line_number.should eq(2 + spaces.count('\n'))
      end
    end
  end

  [
    %(foo{begin; 1; end}),
    %(foo{case 1; when 1; 2; end}),
    %(foo{|x| begin; 1; end}),
    %("\#{begin; 1; end}"),
    %({begin: 1, end: 2}),
    %({select: 1}),
    %({struct: 1}),
    %(x={select: 1}),
    %(foo(select: 1)),
    %(%q(\#{begin})),
    %(%w(\#{begin})),
    %(<<-'EOS'\n\#{begin}\nEOS\n),
  ].each do |code|
    it "lexes macro with keyword right after curly brace: #{code} (#17929)" do
      assert_lexes_macro_literal code
    end
  end

  it "reaches end" do
    lexer = Lexer.new(%(fail))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("fail")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :EOF)
  end

  it "keeps correct column and line numbers" do
    lexer = Lexer.new("\nfoo\nbarf{{var}}\nend")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("\nfoo\nbarf")
    token.column_number.should eq(1)
    token.line_number.should eq(1)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)

    token = lexer.next_token
    token.type.should eq(t :IDENT)
    token.value.should eq("var")
    token.line_number.should eq(3)
    token.column_number.should eq(7)

    lexer.next_token.type.should eq(t :OP_RCURLY)
    lexer.next_token.type.should eq(t :OP_RCURLY)

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("\n")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with control" do
    lexer = Lexer.new("foo{% if ")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("foo")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_CONTROL_START)
  end

  it "skips whitespace" do
    lexer = Lexer.new("   \n    coco")

    token = lexer.next_macro_token(Token::MacroState.default, true)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("coco")
  end

  it "lexes macro with embedded string" do
    lexer = Lexer.new(%(good " end " day end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%(good " end " day ))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with embedded string and backslash" do
    lexer = Lexer.new("good \" end \\\" \" day end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("good \" end \\\" \" day ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with embedded string and expression" do
    lexer = Lexer.new(%(good " end {{foo}} " day end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%(good " end ))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)

    macro_state = token.macro_state

    token = lexer.next_token
    token.type.should eq(t :IDENT)
    token.value.should eq("foo")

    lexer.next_token.type.should eq(t :OP_RCURLY)
    lexer.next_token.type.should eq(t :OP_RCURLY)

    token = lexer.next_macro_token(macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%( " day ))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  [{"(", ")"}, {"[", "]"}, {"<", ">"}, {"|", "|"}].each do |(left, right)|
    it "lexes macro with embedded string with %#{left}" do
      lexer = Lexer.new("good %#{left} end #{right} day end")

      token = lexer.next_macro_token(Token::MacroState.default, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq("good %#{left} end #{right} day ")

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_END)
    end

    it "lexes macro with embedded string with %#{left} ignores begin" do
      lexer = Lexer.new("good %#{left} begin #{right} day end")

      token = lexer.next_macro_token(Token::MacroState.default, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq("good %#{left} begin #{right} day ")

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_END)
    end
  end

  [{"{", "}"}, {"<", ">"}, {"(", ")"}, {"[", "]"}].each do |(left, right)|
    it "lexes macro with nested #{left}#{right} in embedded string with %#{left} (#16159)" do
      lex_macro_body("good %#{left} %a #{left}#{right} %b #{left}x#{right} %c #{right} %d end").should eq({
        ["d"], "good %#{left} %a #{left}#{right} %b #{left}x#{right} %c #{right}  ",
      })
    end
  end

  ["q", "Q", "w"].each do |prefix|
    it "lexes macro with nested {} in embedded string with %#{prefix}{ (#16159)" do
      lex_macro_body("good %#{prefix}{ %a {} %b } %c end").should eq({["c"], "good %#{prefix}{ %a {} %b }  "})
    end
  end

  it "lexes macro with } inside string inside interpolation" do
    lex_macro_body(%(good "\#{ "}" } %a" %b end)).should eq({["b"], %(good "\#{ "}" } %a"  )})
  end

  it "lexes macro with { inside string inside interpolation" do
    lex_macro_body(%(good "\#{ "{" } %a" %b end)).should eq({["b"], %(good "\#{ "{" } %a"  )})
  end

  it "lexes macro with nested %{} inside interpolation" do
    lex_macro_body(%(good "\#{ %{x{y}z} } %a" %b end)).should eq({["b"], %(good "\#{ %{x{y}z} } %a"  )})
  end

  it "lexes macro with nested embedded string with %(" do
    lexer = Lexer.new("good %( ( ) end ) day end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("good %( ( ) end ) day ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  ["Q", "q", "w", "i", "r"].each do |prefix|
    it "lexes macro with %#{prefix}| literal" do
      lexer = Lexer.new("good %#{prefix}|begin| day end")

      token = lexer.next_macro_token(Token::MacroState.default, false)
      token.type.should eq(t :MACRO_LITERAL)
      token.value.should eq("good %#{prefix}|begin| day ")

      token = lexer.next_macro_token(token.macro_state, false)
      token.type.should eq(t :MACRO_END)
    end
  end

  it "lexes macro with comments" do
    lexer = Lexer.new("good # end\n day end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("good ")
    token.line_number.should eq(1)

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("# end\n")
    token.line_number.should eq(2)

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" day ")
    token.line_number.should eq(2)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
    token.line_number.should eq(2)
  end

  it "lexes macro with comments and expressions" do
    lexer = Lexer.new("good # {{name}} end\n day end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("good ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("# ")
    token.macro_state.comment.should be_true

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)

    token_before_expression = token.dup
    token_before_expression.macro_state.comment.should be_true

    token = lexer.next_token
    token.type.should eq(t :IDENT)
    token.value.should eq("name")

    lexer.next_token.type.should eq(t :OP_RCURLY)
    lexer.next_token.type.should eq(t :OP_RCURLY)

    token = lexer.next_macro_token(token_before_expression.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" end\n")
    token.macro_state.comment.should be_false

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" day ")
    token.line_number.should eq(2)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
    token.line_number.should eq(2)
  end

  it "lexes macro with curly escape" do
    lexer = Lexer.new("good \\{{world}}\nend")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("good ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{world}}\n")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with curly escape in comment" do
    lexer = Lexer.new("# good \\{{world}}\nend")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("# good ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{world}}\n")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with slash not followed by curly" do
    lexer = Lexer.new("# good \\a\nend")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("# good \\a\n")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with if as suffix" do
    lexer = Lexer.new("foo if bar end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("foo if bar ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with if as suffix after return" do
    lexer = Lexer.new("return if @end end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("return if @end ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with if as suffix after line continuation (#17934)" do
    lexer = Lexer.new("foo \\\n  if bar end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("foo \\\n  if bar ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with if as suffix after line continuation with CRLF (#17934)" do
    lexer = Lexer.new("foo \\\r\n  if bar end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("foo \\\r\n  if bar ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with if after assign and line continuation" do
    lexer = Lexer.new("x = \\\n  if 1; 2; end; end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("x = \\\n  if 1; 2; ")
    token.macro_state.nest.should eq(1)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("end; ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with identifier endo (#17926)" do
    lexer = Lexer.new("endo = 1 end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("endo = 1 ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with identifier encase (#17926)" do
    lexer = Lexer.new("encase = 1 end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("encase = 1 ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with identifier enumif (#17926)" do
    lexer = Lexer.new("enumif = 1 end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("enumif = 1 ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with identifier enend (#17926)" do
    lexer = Lexer.new("enend = 1 end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("enend = 1 ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with identifier endif (#17926)" do
    lexer = Lexer.new("endif = 1 end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("endif = 1 ")
    token.macro_state.nest.should eq(0)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with semicolon before end" do
    lexer = Lexer.new(";end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(";")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with if after assign" do
    lexer = Lexer.new("x = if 1; 2; else; 3; end; end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("x = if 1; 2; ")
    token.macro_state.nest.should eq(1)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("else; 3; ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("end; ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro var" do
    lexer = Lexer.new("x = if %var; 2; else; 3; end; end")

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("x = if ")
    token.macro_state.nest.should eq(1)

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_VAR)
    token.value.should eq("var")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("; 2; ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("else; 3; ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("end; ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "doesn't lex macro var if escaped" do
    lexer = Lexer.new(%(" \\%var " end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%(" ))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("%")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%(var " ))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes macro with embedded char and sharp" do
    lexer = Lexer.new(%(good '#' day end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%(good '#' day ))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "lexes bug #654" do
    lexer = Lexer.new(%(l {{op}} end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("l ")

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)

    token = lexer.next_token
    token.type.should eq(t :IDENT)
    token.value.should eq("op")
  end

  it "lexes escaped quote inside string (#895)" do
    lexer = Lexer.new(%("\\"" end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%("\\"" ))
  end

  it "lexes with if/end inside escaped macro (#1029)" do
    lexer = Lexer.new(%(\\{%    if true %} 2 \\{% end %} end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{%    if")
    token.macro_state.beginning_of_line.should be_false
    token.macro_state.nest.should eq(1)

    token = lexer.next_macro_token(token.macro_state, token.macro_state.beginning_of_line)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" true %} 2 ")
    token.macro_state.beginning_of_line.should be_false
    token.macro_state.nest.should eq(1)

    token = lexer.next_macro_token(token.macro_state, token.macro_state.beginning_of_line)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{% end")
    token.macro_state.beginning_of_line.should be_false
    token.macro_state.nest.should eq(0)
  end

  it "lexes with for inside escaped macro (#1029)" do
    lexer = Lexer.new(%(\\{%    for true %} 2 \\{% end %} end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{%    for")
    token.macro_state.beginning_of_line.should be_false
    token.macro_state.nest.should eq(1)
  end

  it "lexes with unless inside escaped macro (#5664)" do
    lexer = Lexer.new(%(\\{%    unless true %} 2 \\{% end %} end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{%    unless")
    token.macro_state.beginning_of_line.should be_false
    token.macro_state.nest.should eq(1)

    token = lexer.next_macro_token(token.macro_state, token.macro_state.beginning_of_line)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(" true %} 2 ")
    token.macro_state.beginning_of_line.should be_false
    token.macro_state.nest.should eq(1)

    token = lexer.next_macro_token(token.macro_state, token.macro_state.beginning_of_line)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("{% end")
    token.macro_state.beginning_of_line.should be_false
    token.macro_state.nest.should eq(0)
  end

  it "lexes begin end" do
    lexer = Lexer.new(%(begin\nend end))
    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("begin\n")

    token = lexer.next_macro_token(token.macro_state, token.macro_state.beginning_of_line)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("end ")
    token.line_number.should eq(2)
  end

  it "lexes macro with string interpolation and double curly brace" do
    lexer = Lexer.new(%("\#{{{1}}}"))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%("\#{))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)
  end

  it "lexes macro with escaped hash and double curly brace inside string (#17935)" do
    lexer = Lexer.new(%("\\\#{{1}}"))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%("\\\#))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_EXPRESSION_START)
  end

  it "lexes macro with escaped hash and curly brace inside string (#17932)" do
    lexer = Lexer.new(%("\\\#{" end))

    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%("\\\#))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq(%({" ))

    token = lexer.next_macro_token(token.macro_state, false)
    token.type.should eq(t :MACRO_END)
  end

  it "keeps correct line number after lexes the part of keyword and newline (#4656)" do
    lexer = Lexer.new(%(ab\ncd)) # 'ab' means the part of 'abstract'
    token = lexer.next_macro_token(Token::MacroState.default, false)
    token.type.should eq(t :MACRO_LITERAL)
    token.value.should eq("ab\ncd")
    lexer.line_number.should eq(2)
  end
end
