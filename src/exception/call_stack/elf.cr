require "crystal/elf"

{% unless flag?(:wasm32) %}
  require "c/link"
{% end %}

{% if flag?(:musl) %}
  lib LibC
    $__ehdr_start : Char
  end
{% end %}

struct Exception::CallStack
  DEBUG_LINE_STR    = ".debug_line_str"
  DEBUG_STR         = ".debug_str"
  DEBUG_LINE        = ".debug_line"
  DEBUG_ABBREV      = ".debug_abbrev"
  DEBUG_INFO        = ".debug_info"
  DEBUG_ADDR        = ".debug_addr"
  DEBUG_STR_OFFSETS = ".debug_str_offsets"

  @@program : Crystal::System::ELF?
  @@base_address = LibC::Elf_Addr.zero
  @@executable_object_base = Pointer(Void).null
  @@symbols : Crystal::ELF::Symbols?

  private struct DlPhdrData
    getter program : String
    property base_address : LibC::Elf_Addr = 0

    def initialize(@program : String)
    end
  end

  def self.setup : Nil
    return unless path = Process.executable_path
    return unless program = Crystal::System::ELF.open(path)

    @@program = program
    load_base_address(path, program)
    preload_symbols(program)
  end

  protected def self.load_debug_info_impl : Nil
    if program = @@program
      preload_dwarf_sections(program)
    end
  end

  # Determine the address offset at which the program was loaded at.
  private def self.load_base_address(path, program)
    data = DlPhdrData.new(path)

    phdr_callback = LibC::DlPhdrCallback.new do |info, size, data|
      # `dl_iterate_phdr` does not always visit the current program first; on
      # Android the first object is `/system/bin/linker64`, the second is the
      # full program path (not the empty string), so we check both here
      name_c_str = info.value.name
      if name_c_str && (name_c_str.value == 0 || LibC.strcmp(name_c_str, data.as(DlPhdrData*).value.program) == 0)
        # The first entry is the header for the current program.
        data.as(DlPhdrData*).value.base_address = info.value.addr
        1
      else
        0
      end
    end

    LibC.dl_iterate_phdr(phdr_callback, pointerof(data))

    {% if flag?(:musl) %}
      # musl-libc when linked with -static-pie correctly loads the program at
      # a random address, but dl_iterate_phdr reports the base address as
      # zero; musl-libc doesn't implement dladdr1 (RTLD_DL_LINKMAP) or
      # populate the _r_debug symbol either, so we fallback to use the address
      # at which the ELF file has been loaded
      if data.base_address == 0 && program.pie?
        data.base_address = LibC::Elf_Addr.new(pointerof(LibC.__ehdr_start).address)
      end
    {% end %}

    @@base_address = data.base_address

    # Ask libc for the memory address containing a function in this executable.
    # Its mapping base can differ from the relocation offset for non-PIE programs.
    if LibC.dladdr(phdr_callback.pointer, out info) != 0
      @@executable_object_base = info.dli_fbase
    end
  end

  private def self.preload_symbols(program)
    program.symbol_tables? do |symtab, strtab|
      @@symbols = Crystal::ELF::Symbols.new(symtab, strtab)
    end
  end

  protected def self.decode_address(ip)
    ip.address &- @@base_address &- 1
  end

  # Unlike dladdr(2) that only searches the dynamic symbol table (.dynsym), this
  # version also searches the symbol table (.symtab).
  protected def self.dladdr(ip, &)
    found_object = LibC.dladdr(ip, out info) != 0

    if !found_object || (info.dli_sname.null? && info.dli_fbase == @@executable_object_base)
      # no dynamic symbol found, or no symbol name and the symbol refers
      # to the main executable: search the symbol table
      if (symbols = @@symbols) && ip.address >= @@base_address
        sname, addr = symbols.resolve(Crystal::LibELF::ULong.new!(ip.address - @@base_address))
        unless sname.null?
          fname = found_object ? info.dli_fname : PROGRAM_NAME.to_unsafe
          saddr = Pointer(Void).new(addr.to_u64! + @@base_address)
          return yield fname, sname, saddr
        end
      end
    end

    if found_object
      yield info.dli_fname, info.dli_sname, info.dli_saddr
    end
  end
end
