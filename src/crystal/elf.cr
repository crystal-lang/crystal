require "crystal/system/unix/elf"

module Crystal
  alias LibELF = System::ELF::LibELF

  # :nodoc:
  module ELF
    class Symbols
      @symbols : Slice(LibELF::Symbol)

      def initialize(symtab : Bytes, @strtab : Bytes)
        @symbols = symtab.unsafe_slice_of(LibELF::Symbol)
      end

      def resolve(address : LibELF::ULong) : {UInt8*, LibELF::ULong}
        name = Pointer(UInt8).null
        addr = LibELF::ULong.zero

        if symbol = find(LibELF::STT_FUNC, address)
          if (offset = symbol.value.st_name) < @strtab.size
            name = @strtab.to_unsafe + offset
            addr = symbol.value.st_value
          end
        end

        {name, addr}
      end

      def find(type, address)
        candidate = Pointer(LibELF::Symbol).null

        each do |symbol|
          next unless (symbol.value.st_info & 0x0f) == type
          next unless symbol.value.st_shndx != LibELF::SHN_UNDEF && symbol.value.st_name != 0
          next if address < symbol.value.st_value

          offset = address - symbol.value.st_value
          next unless offset < symbol.value.st_size || (symbol.value.st_size == 0 && offset == 0)

          if candidate.null? || symbol.value.st_value > candidate.value.st_value
            candidate = symbol
          end
        end

        candidate
      end

      def each(&)
        symbol = @symbols.to_unsafe
        limit = symbol + @symbols.size

        until symbol == limit
          yield symbol
          symbol += 1
        end
      end
    end
  end
end
