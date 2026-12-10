class Crystal::Program
  # A cache of compiled "macro run" files.
  # The keys are filenames that were compiled, the values are executable
  # filenames ready to be run (so they don't need to be compiled twice),
  # together with the time it took to compile them and whether a previous
  # compilation was reused.
  # The elapsed time is only needed for stats.
  record CompiledMacroRun, filename : String, elapsed : Time::Span, reused : Bool
  property compiled_macros_cache = {} of String => CompiledMacroRun

  property interpreted_node_hook : Proc(ASTNode, Bool, Bool, Location?, Nil)? = nil
  property macro_expanded_hook : Proc(Nil)? = nil
  property macro_expansion_error_hook : Proc(::Exception?, Nil)? = nil

  # How many macro expansions are currently being analyzed inside one another.
  # A macro whose expansion calls itself would otherwise recurse until the
  # compiler runs out of stack.
  property macro_expansion_depth = 0

  # The limit for `macro_expansion_depth`. Real code nests a few dozen levels at
  # most. The bound matches the one for nested generic types.
  MAX_MACRO_EXPANSION_DEPTH = 300

  # Raises on *node* if expanding it would nest deeper than
  # `MAX_MACRO_EXPANSION_DEPTH`.
  def check_macro_expansion_depth(node : ASTNode) : Nil
    if @macro_expansion_depth >= MAX_MACRO_EXPANSION_DEPTH
      node.raise "macro expansion nested more than #{MAX_MACRO_EXPANSION_DEPTH} levels deep, probably an infinitely recursive macro"
    end
  end

  # Analyzes what the block does as one more level of macro expansion.
  def nest_macro_expansion(&)
    @macro_expansion_depth += 1
    begin
      yield
    ensure
      @macro_expansion_depth -= 1
    end
  end

  def expand_macro(a_macro : Macro, call : Call, scope : Type, path_lookup : Type? = nil, a_def : Def? = nil)
    check_call_to_deprecated_macro a_macro, call

    interpreter = MacroInterpreter.new self, scope, path_lookup || scope, a_macro, call, a_def, in_macro: true
    a_macro.body.accept interpreter
    {interpreter.to_s, interpreter.macro_expansion_pragmas}
  rescue ex
    # `skip_file` isn't an error, so it's handled the same with or without macro code coverage.
    raise ex if @program.macro_expansion_error_hook.nil? || ex.is_a?(SkipMacroException)

    # See SkipMacroCodeCoverageException's definition for more information.
    raise SkipMacroCodeCoverageException.new ex
  ensure
    @program.macro_expanded_hook.try &.call
  end

  def expand_macro(node : ASTNode, scope : Type, path_lookup : Type? = nil, free_vars = nil, a_def : Def? = nil)
    interpreter = MacroInterpreter.new self, scope, path_lookup || scope, node.location, def: a_def, in_macro: false
    interpreter.free_vars = free_vars
    node.accept interpreter
    {interpreter.to_s, interpreter.macro_expansion_pragmas}
  rescue ex
    # `skip_file` isn't an error, so it's handled the same with or without macro code coverage.
    raise ex if @program.macro_expansion_error_hook.nil? || ex.is_a?(SkipMacroException)

    # See SkipMacroCodeCoverageException's definition for more information.
    raise SkipMacroCodeCoverageException.new ex
  ensure
    @program.macro_expanded_hook.try &.call
  end

  def parse_macro_source(generated_source, macro_expansion_pragmas, the_macro, node, vars, current_def = nil, inside_type = false, inside_exp = false, mode : Parser::ParseMode = :normal, visibility : Visibility = :public)
    parse_macro_source generated_source, macro_expansion_pragmas, the_macro, node, vars, current_def, inside_type, inside_exp, visibility, &.parse(mode)
  end

  def parse_macro_source(generated_source, macro_expansion_pragmas, the_macro, node, vars, current_def = nil, inside_type = false, inside_exp = false, visibility : Visibility = :public, &)
    parser = @program.new_parser(generated_source, var_scopes: [vars.dup])
    parser.filename = VirtualFile.new(the_macro, generated_source, node.location)
    parser.macro_expansion_pragmas = macro_expansion_pragmas
    parser.visibility = visibility
    parser.def_nest = 1 if current_def && !current_def.is_a?(External)
    parser.fun_nest = 1 if current_def && current_def.is_a?(External)
    parser.type_nest = 1 if inside_type
    parser.wants_doc = @program.wants_doc?
    generated_node = yield parser
    normalize(generated_node, inside_exp: inside_exp, current_def: current_def)
  end

  def macro_run(filename, args) : Process::Result
    # We store the executable relative to the cache directory for 'filename',
    # that way if it's already there from a previous compilation, and no file
    # that this program uses changes, we can simply avoid recompiling it again.
    #
    # NOTE: it could happen that a macro run program runs macros that could
    # change the program behaviour even if files don't change, but this is
    # discouraged (and we should strongly document it) because it prevents
    # incremental compiles.
    cache = CacheDir.instance
    started = Time.instant

    loop do
      cache.lock(filename, shared: true) do |dir|
        executable, recorded_requires, requires = macro_cache_paths(dir)

        if can_reuse_previous_compilation?(filename, executable, recorded_requires, requires)
          @compiled_macros_cache[filename] ||= CompiledMacroRun.new(executable, started.elapsed, true)
          return Process.capture_result([executable].concat(args))
        end
      end

      acquired = cache.try_lock?(filename) do |dir|
        executable, recorded_requires, requires = macro_cache_paths(dir)

        unless can_reuse_previous_compilation?(filename, executable, recorded_requires, requires)
          @compiled_macros_cache[filename] = macro_compile(filename, executable, recorded_requires, requires)

          # A fresh build is runnable even if its dependencies no longer match
          # (for example, when a file is added to a wildcard require mid-build).
          unless can_reuse_previous_compilation?(filename, executable, recorded_requires, requires)
            return Process.capture_result([executable].concat(args))
          end
        end
      end

      sleep 100.milliseconds unless acquired
    end
  end

  record RequireWithTimestamp, filename : String, epoch : Int64 do
    include JSON::Serializable
  end

  private def macro_cache_paths(dir)
    {File.join(dir, "macro_run"), File.join(dir, "recorded_requires"), File.join(dir, "requires")}
  end

  private def macro_compile(filename, executable_path, recorded_requires_path, requires_path)
    time = Time.instant
    # Invalidate the previous build before replacing any of its artifacts.
    File.delete?(requires_path)
    source = File.read(filename)
    result = host_compiler.compile Compiler::Source.new(filename, source), executable_path

    # Write the new files from which 'filename' depends into the cache dir
    # (here we store how to obtain these files, because a require might use
    # '/*' or '/**' and we need to recompile if a file is added or removed)
    File.open(recorded_requires_path, "w") do |file|
      result.program.recorded_requires.to_json(file)
    end

    # Together with their timestamp
    # (this is the list of all effective files that were required)
    requires_with_timestamps = result.program.requires.map do |required_file|
      epoch = File.info(required_file).modification_time.to_unix
      RequireWithTimestamp.new(required_file, epoch)
    end

    temporary_requires_path = "#{requires_path}.tmp"
    File.open(temporary_requires_path, "w") do |file|
      requires_with_timestamps.to_json(file)
    end
    File.rename(temporary_requires_path, requires_path)

    CompiledMacroRun.new(executable_path, time.elapsed, false)
  end

  @host_compiler : Compiler?

  # Creates a compiler instance with the host as target used for macro_run
  # compilation.
  def host_compiler
    @host_compiler ||= Compiler.new.tap do |host_compiler|
      if compiler = self.compiler
        # When cross-compiling, the host compiler shouldn't copy the config for
        # the target compiler and use the system defaults instead.
        # TODO: Add configuration overrides for host compiler to CLI.
        unless compiler.cross_compile?
          host_compiler.flags = compiler.flags
          host_compiler.dump_ll = compiler.dump_ll?
          host_compiler.link_flags = compiler.link_flags
          host_compiler.mcpu = compiler.mcpu
          host_compiler.mattr = compiler.mattr
          host_compiler.mcmodel = compiler.mcmodel
          host_compiler.single_module = compiler.single_module?
          host_compiler.static = compiler.static?
        end

        # Copy default settings that are not specific to host and target context:
        host_compiler.n_threads = compiler.n_threads
        host_compiler.prelude = compiler.prelude
      end

      # Although release takes longer, once the bc is cached in .crystal
      # the subsequent times will make program execution faster.
      host_compiler.release!

      # Don't cleanup old directories after compiling: it might happen
      # that in doing so we remove the directory associated with the current
      # compilation (for example if we have more than 10 macro runs, the current
      # directory will be the oldest).
      host_compiler.cleanup = false

      # No need to generate debug info for macro run programs
      host_compiler.debug = Crystal::Debug::None
    end
  end

  private def can_reuse_previous_compilation?(filename, executable_path, recorded_requires_path, requires_path)
    return false unless File.exists?(executable_path)
    return false unless File.exists?(recorded_requires_path)
    return false unless File.exists?(requires_path)

    recorded_requires =
      begin
        Array(Program::RecordedRequire).from_json(File.read(recorded_requires_path))
      rescue JSON::Error
        return false
      end

    requires_with_timestamps =
      begin
        Array(RequireWithTimestamp).from_json(File.read(requires_path))
      rescue JSON::Error
        return false
      end

    # From the recorded requires we reconstruct the effective required files.
    # We start with the target filename
    required_files = Set{filename}
    recorded_requires.map do |recorded_require|
      files = @program.find_in_path(recorded_require.filename, recorded_require.relative_to)
      required_files.concat(files) if files
    rescue Crystal::CrystalPath::NotFoundError
      # Maybe the file is gone
      next
    end

    new_requires_with_timestamps = required_files.map do |required_file|
      epoch = File.info(required_file).modification_time.to_unix
      RequireWithTimestamp.new(required_file, epoch)
    end

    # Quick check: if there are a different number of files, something changed
    if requires_with_timestamps.size != new_requires_with_timestamps.size
      return false
    end

    # Sort both requires and check if they are the same
    requires_with_timestamps.sort_by! &.filename
    new_requires_with_timestamps.sort_by! &.filename
    requires_with_timestamps == new_requires_with_timestamps
  end
end
