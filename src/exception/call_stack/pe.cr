require "crystal/system/win32/pe"

struct Exception::CallStack
  DEBUG_LINE_STR    = ".debug_line_str"
  DEBUG_STR         = ".debug_str"
  DEBUG_LINE        = ".debug_line"
  DEBUG_ABBREV      = ".debug_abbrev"
  DEBUG_INFO        = ".debug_info"
  DEBUG_ADDR        = ".debug_addr"
  DEBUG_STR_OFFSETS = ".debug_str_offsets"

  @@base_address = 0_u64
  @@coff_symbols : Hash(Int32, Array(Crystal::System::PE::COFFSymbol))?

  protected def self.load_debug_info_impl : Nil
    return unless path = Process.executable_path
    return if LibC.GetModuleHandleExW(LibC::GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, nil, out hmodule) == 0
    return unless program = Crystal::System::PE.open(path)

    @@base_address = hmodule.address - program.original_image_base
    @@coff_symbols = program.read_coff_symbols

    preload_dwarf_sections(program)
  end

  protected def self.decode_address(ip)
    ip.address &- @@base_address &- 1
  end

  {% if flag?(:gnu) %}
    protected def self.dladdr(ip, &)
      if LibC.GetModuleHandleExW(LibC::GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT | LibC::GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, ip.as(LibC::LPWSTR), out hmodule) != 0
        symbol, address = internal_symbol(hmodule, ip) || external_symbol(hmodule, ip) || return

        utf16_file = uninitialized LibC::WCHAR[LibC::MAX_PATH]
        len = LibC.GetModuleFileNameW(hmodule, utf16_file, utf16_file.size)
        if 0 < len < utf16_file.size
          utf8_file = uninitialized UInt8[sizeof(UInt8[LibC::MAX_PATH][3])]
          file = utf8_file.to_unsafe
          appender = file.appender
          String.each_utf16_char(utf16_file.to_slice[0, len + 1]) do |ch|
            ch.each_byte { |b| appender << b }
          end
        else
          file = Pointer(UInt8).null
        end

        yield file, symbol, address
      end
    end

    private def self.internal_symbol(hmodule, ip)
      if coff_symbols = @@coff_symbols
        if LibC.GetModuleHandleExW(LibC::GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, nil, out this_hmodule) != 0 && this_hmodule == hmodule
          section_base, section_index = lookup_section(hmodule, ip) || return
          offset = ip - section_base
          section_coff_symbols = coff_symbols[section_index]? || return
          next_sym = section_coff_symbols.bsearch_index { |sym| offset < sym.offset } || return
          sym = section_coff_symbols[next_sym - 1]? || return

          {sym.name.to_unsafe, section_base + sym.offset}
        end
      end
    end

    private def self.external_symbol(hmodule, ip)
      if dir = data_directory(hmodule, LibC::IMAGE_DIRECTORY_ENTRY_EXPORT)
        exports = dir.to_unsafe.as(LibC::IMAGE_EXPORT_DIRECTORY*).value

        found_address = Pointer(Void).null
        found_index = -1

        func_address_offsets = (hmodule + exports.addressOfFunctions).as(LibC::DWORD*).to_slice(exports.numberOfFunctions)
        func_address_offsets.each_with_index do |offset, i|
          address = hmodule + offset
          if found_address < address <= ip
            found_address, found_index = address, i
          end
        end

        return unless found_address

        func_name_ordinals = (hmodule + exports.addressOfNameOrdinals).as(LibC::WORD*).to_slice(exports.numberOfNames)
        if ordinal_index = func_name_ordinals.index(found_index)
          symbol = (hmodule + (hmodule + exports.addressOfNames).as(LibC::DWORD*)[ordinal_index]).as(UInt8*)
          {symbol, found_address}
        end
      end
    end

    private def self.lookup_section(hmodule, ip)
      dos_header = hmodule.as(LibC::IMAGE_DOS_HEADER*)
      return unless dos_header.value.e_magic == 0x5A4D # MZ

      nt_header = (hmodule + dos_header.value.e_lfanew).as(LibC::IMAGE_NT_HEADERS*)
      return unless nt_header.value.signature == 0x00004550 # PE\0\0

      section_headers = (nt_header + 1).as(LibC::IMAGE_SECTION_HEADER*).to_slice(nt_header.value.fileHeader.numberOfSections)
      section_headers.each_with_index do |header, i|
        base = hmodule + header.virtualAddress
        if base <= ip < base + header.virtualSize
          return base, i
        end
      end
    end

    private def self.data_directory(hmodule, index)
      dos_header = hmodule.as(LibC::IMAGE_DOS_HEADER*)
      return unless dos_header.value.e_magic == 0x5A4D # MZ

      nt_header = (hmodule + dos_header.value.e_lfanew).as(LibC::IMAGE_NT_HEADERS*)
      return unless nt_header.value.signature == 0x00004550 # PE\0\0
      return unless nt_header.value.optionalHeader.magic == {{ flag?(:bits64) ? 0x20b : 0x10b }}
      return unless index.in?(0...{16, nt_header.value.optionalHeader.numberOfRvaAndSizes}.min)

      directory = nt_header.value.optionalHeader.dataDirectory.to_unsafe[index]
      if directory.virtualAddress != 0
        Bytes.new(hmodule.as(UInt8*) + directory.virtualAddress, directory.size, read_only: true)
      end
    end
  {% end %}
end
