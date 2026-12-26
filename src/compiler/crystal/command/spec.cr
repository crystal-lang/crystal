# Implementation of the `crystal spec` command
#
# This ends up compiling and running some or all files
# inside the `spec` directory of the current project, passing
# `--location file:line` if line numbers were specified.
#
# The spec framework is chosen by the files inside the `spec`
# directory, which usually is just `require "spec"` but could
# be anything else (for example the `minitest` shard).

# Gain access to OptionParser for spec runner to include it in the usage
# instructions.
require "spec/cli"

class Crystal::Command
  private def spec
    compiler = new_compiler
    link_flags = [] of String
    before_dash = [] of String
    after_dash = [] of String
    parse_with_crystal_opts do |opts|
      opts.banner = "Usage: crystal spec [options] [files] [-- runtime_options]\n\nOptions:"
      setup_simple_compiler_options compiler, opts

      opts.on("-h", "--help", "Show this message") do
        puts opts
        puts

        # Short flag `-p` might collied with the same parser flag (short for `--progress`),
        # so we don't show it here. It still works when passed as an explicit argument to the
        # runner process (e.g. `crystal spec -- -p`).
        runtime_options = Spec::CLI.new.build_option_parser(without_p: true)
        runtime_options.banner = "Runtime options (passed to spec runner):"
        puts runtime_options
        exit
      end

      opts.on("--link-flags FLAGS", "Additional flags to pass to the linker") do |some_link_flags|
        link_flags << some_link_flags
      end

      opts.unknown_args do |before, after|
        before_dash = before
        after_dash = after
      end
    end

    compiler.link_flags = link_flags.join(' ') unless link_flags.empty?

    # Assume spec files end with ".cr" and optionally with a colon and a number
    # (for the target line number), or is a directory. Forward runner options and
    # their values unchanged, and keep everything after `--` as runtime options.
    runtime_handlers = Spec::CLI.new.build_option_parser(without_p: true).@handlers
    filenames = [] of String
    runtime_options = [] of String
    index = 0
    while index < before_dash.size
      option = before_dash[index]
      if spec_option_requires_value?(option, runtime_handlers)
        runtime_options << option
        if value = before_dash[index + 1]?
          runtime_options << value
          index += 1
        end
      elsif !option.starts_with?('-') && (option.matches?(/\.cr(\:\d+)?\Z/) || Dir.exists?(option))
        filenames << option
      else
        runtime_options << option
      end
      index += 1
    end

    locations = [] of {String, String}

    if filenames.empty?
      target_filenames = Dir["spec/**/*_spec.cr"]
    else
      target_filenames = [] of String
      filenames.each do |filename|
        if filename =~ /\A(.+?)\:(\d+)\Z/
          file, line = $1, $2
          unless File.file?(file)
            abort! "'#{file}' is not a file", :USAGE_ERROR
          end
          target_filenames << file
          locations << {file, line}
        else
          if Dir.exists?(filename)
            dir_filenames = Dir["#{::Path[filename].to_posix}/**/*_spec.cr"]
            if dir_filenames.empty?
              abort! "'#{filename}' contains no spec files", :USAGE_ERROR
            end
            target_filenames.concat dir_filenames
          elsif File.file?(filename)
            target_filenames << filename
          else
            abort! "'#{filename}' is not a file", :USAGE_ERROR
          end
        end
      end
    end

    if target_filenames.size == 1
      if locations.size == 1
        # This is in case other spec runners use `-l`, we keep compatibility
        runtime_options << "-l" << locations.first[1]
      end
    else
      locations.each do |(file, line)|
        runtime_options << "--location" << "#{file}:#{line}"
      end
    end

    unless @color
      runtime_options << "--no-color"
    end

    runtime_options.concat(after_dash)

    source_filename = File.expand_path("spec")

    source = target_filenames.join('\n') do |filename|
      %(require "./#{::Path[filename].relative_to(Dir.current).to_posix.to_s.inspect_unquoted}")
    end
    sources = [Compiler::Source.new(source_filename, source)]

    output_filename = Crystal.temp_executable "spec"

    ENV["CRYSTAL_SPEC_COMPILER_BIN"] ||= if crystal_exec_path = ENV["CRYSTAL_EXEC_PATH"]?
                                           File.join(crystal_exec_path, "crystal")
                                         else
                                           Process.executable_path
                                         end

    compiler.compile sources, output_filename
    report_warnings
    execute output_filename, runtime_options, compiler, error_on_exit: warnings_fail_on_exit?
  end

  private def spec_option_requires_value?(option : String, handlers : Hash(String, OptionParser::Handler)) : Bool
    return false unless option.starts_with?('-')
    if handler = handlers[option]?
      return handler.value_type.required?
    end

    if !option.starts_with?("--") && option.size > 2
      option.each_char_with_index do |char, i|
        next if i == 0
        handler = handlers["-#{char}"]?
        return false unless handler
        if handler.value_type.required? || handler.value_type.optional?
          return handler.value_type.required? && i == option.size - 1
        end
      end
    end

    false
  end
end
