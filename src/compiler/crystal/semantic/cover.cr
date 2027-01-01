require "bit_array"
require "../types"

module Crystal
  struct Cover
    getter signature : CallSignature
    getter matches : Array(Match)

    def self.create(signature, matches)
      if matches
        matches.empty? ? false : Cover.new(signature, matches)
      else
        false
      end
    end

    def initialize(@signature, @matches)
    end

    def all?
      compute_fast_cover.all?
    end

    def missing
      cover, cover_arg_types = compute_cover

      missing = [] of Array(Type)
      add_missing missing, cover, cover_arg_types
      missing
    end

    # Returns the types in *types* covered for every combination of the
    # other arguments in this signature.
    def fully_covered_types(arg_index : Int32, types : Array(Type)) : Array(Type)
      cover, cover_arg_types, indices = compute_fast_cover_data

      dimension = cover_arg_types[arg_index]
      dimension_types = [] of Type
      if dimension
        if dimension.is_a?(Array)
          dimension_types.concat dimension
        else
          dimension_types << dimension
        end
      end

      exactly_representable_types = types.select do |type|
        # Only narrow union members that can be represented exactly in the
        # coverage lattice. For example, a module's cover expands to its
        # including types, but the module type itself is not necessarily
        # accepted by an overload that accepts all of those types.
        !type.cover.is_a?(Array)
      end

      # If no previous match restricts this argument, the coverage lattice
      # doesn't depend on it. Full coverage therefore applies to every member.
      return exactly_representable_types if dimension_types.empty? && cover.all?
      return [] of Type if dimension_types.empty?

      dimension_sizes = [] of Int32
      target_dimension_index = 0
      cover_arg_types.each_with_index do |arg_dimension, index|
        next unless indices[index]

        dimension_size = arg_dimension.is_a?(Array) ? arg_dimension.size : 1
        target_dimension_index = dimension_sizes.size if index == arg_index
        dimension_sizes << dimension_size.not_nil!
      end

      target_stride = dimension_sizes[0...target_dimension_index].product(1)
      positions_per_target_type = cover.size // dimension_types.size
      covered_positions = Array(Int32).new(dimension_types.size, 0)

      cover.size.times do |position|
        next unless cover[position]

        target_offset = (position // target_stride) % dimension_types.size
        covered_positions[target_offset] += 1
      end

      exactly_representable_types.select do |type|
        if offset = dimension_types.index(type.cover)
          covered_positions[offset] == positions_per_target_type
        else
          false
        end
      end
    end

    private def compute_cover
      args_size = signature.arg_types.size
      named_args_size = signature.named_args.try(&.size) || 0
      all_args_size = args_size + named_args_size

      cover = BitArray.new(cover_size)
      cover_arg_types = Array(Type | Array(Type) | Nil).new(all_args_size)

      signature.arg_types.each do |arg_type|
        cover_arg_types.push(arg_type.cover)
      end
      signature.named_args.try &.each do |named_arg|
        cover_arg_types.push(named_arg.type.cover)
      end

      matches.each { |match| mark_cover(match, cover, cover_arg_types) }

      {cover, cover_arg_types}
    end

    private def compute_fast_cover
      compute_fast_cover_data[0]
    end

    private def compute_fast_cover_data
      args_size = signature.arg_types.size
      named_args_size = signature.named_args.try(&.size) || 0
      all_args_size = args_size + named_args_size

      # Check which arg indices of the matches have types or type restrictions
      indices = BitArray.new(all_args_size)

      matches.each do |match|
        match.def.match(signature.arg_types) do |arg, arg_index, arg_type, arg_type_index|
          indices[arg_type_index] = true if arg.type? || arg.restriction
        end

        signature.named_args.try &.each_with_index do |named_arg, i|
          arg = match.def.args.find(&.external_name.==(named_arg.name))
          if arg && (arg.type? || arg.restriction)
            indices[args_size + i] = true
          end
        end
      end

      cover = BitArray.new(cover_size(indices))
      cover_arg_types = Array(Type | Array(Type) | Nil).new(all_args_size)

      i = 0
      signature.arg_types.each do |arg_type|
        cover_arg_types.push(indices[i] ? arg_type.cover : nil)
        i += 1
      end
      signature.named_args.try &.each do |named_arg|
        cover_arg_types.push(indices[i] ? named_arg.type.cover : nil)
        i += 1
      end

      matches.each { |match| mark_cover(match, cover, cover_arg_types, indices) }

      {cover, cover_arg_types, indices}
    end

    private def cover_size
      size = 1
      signature.arg_types.each do |type|
        size *= type.cover_size
      end
      signature.named_args.try &.each do |named_arg|
        size *= named_arg.type.cover_size
      end
      size
    end

    private def cover_size(indices)
      size = 1
      i = 0
      signature.arg_types.each do |type|
        size *= type.cover_size if indices[i]
        i += 1
      end
      signature.named_args.try &.each do |named_arg|
        size *= named_arg.type.cover_size if indices[i]
        i += 1
      end
      size
    end

    private def mark_cover(match, cover, cover_arg_types, indices = nil, index = 0, position = 0, multiplier = 1)
      if index == cover_arg_types.size
        cover[position] = true
        return
      end

      if indices && !indices[index]
        mark_cover match, cover, cover_arg_types, indices, index + 1, position, multiplier
        return
      end

      arg_type = cover_arg_types[index]

      if index < signature.arg_types.size
        match_arg_type = match.arg_types[index]
      else
        match_arg_type = match.named_arg_types.not_nil![index - signature.arg_types.size].type
      end

      match_arg_type.each_cover do |match_arg_type2|
        match_arg_type2_cover = match_arg_type2.cover
        if match_arg_type2_cover.is_a?(Array)
          match_arg_type2_cover.each do |sub_match_arg_type|
            mark_cover_item arg_type, match, cover, cover_arg_types, indices, index, position, multiplier, sub_match_arg_type
          end
        else
          mark_cover_item arg_type, match, cover, cover_arg_types, indices, index, position, multiplier, match_arg_type2_cover
        end
      end
    end

    private def mark_cover_item(arg_type, match, cover, cover_arg_types, indices, index, position, multiplier, sub_match_arg_type)
      if arg_type.is_a?(Array)
        offset = arg_type.index(sub_match_arg_type)
        if offset
          new_multiplier = multiplier * arg_type.size
          mark_cover match, cover, cover_arg_types, indices, index + 1, position + offset * multiplier, new_multiplier
        end
      elsif arg_type == sub_match_arg_type
        offset = 0
        new_multiplier = multiplier
        mark_cover match, cover, cover_arg_types, indices, index + 1, position + offset * multiplier, new_multiplier
      end
    end

    private def add_missing(missing, cover, cover_arg_types, types = [] of Type, index = 0, position = 0, multiplier = 1)
      if index == cover_arg_types.size
        unless cover[position]
          missing.push types.dup
        end
        return
      end

      arg_types = cover_arg_types[index]
      arg_types = [arg_types] unless arg_types.is_a?(Array)
      arg_types.each_with_index do |arg_type, offset|
        types.push arg_type.not_nil!
        new_multiplier = multiplier * arg_types.size
        add_missing missing, cover, cover_arg_types, types, index + 1, position + offset * multiplier, new_multiplier
        types.pop
      end
    end
  end

  class Type
    def each_cover(&)
      yield self
    end

    def cover
      self
    end

    def append_cover(array)
      array << self
    end

    def cover_size
      1
    end
  end

  class NonGenericModuleType
    def cover
      including_types.try(&.cover) || self
    end

    def append_cover(array)
      if including_types = including_types()
        including_types.append_cover(array)
      else
        array << self
      end
    end

    def cover_size
      including_types.try(&.cover_size) || 1
    end
  end

  class UnionType
    def each_cover(&)
      @union_types.each do |union_type|
        yield union_type
      end
    end

    def cover
      cover = [] of Type
      append_cover(cover)
      cover
    end

    def append_cover(array)
      union_types.each &.append_cover(array)
    end

    def cover_size
      union_types.sum &.cover_size
    end
  end

  class VirtualType
    def each_cover(&)
      subtypes.each do |subtype|
        yield subtype
      end
    end

    def cover
      if base_type.abstract?
        cover = [] of Type
        append_cover(cover)
        cover
      else
        base_type
      end
    end

    def append_cover(array)
      if base_type.abstract?
        base_type.subclasses.each &.virtual_type.append_cover(array)
      else
        array << base_type
      end
    end

    def cover_size
      if base_type.abstract?
        base_type.subclasses.sum &.virtual_type.cover_size
      else
        1
      end
    end
  end

  class VirtualMetaclassType
    delegate cover, cover_size, to: instance_type
  end

  class AliasType
    delegate cover, cover_size, to: aliased_type
  end

  class AutocastType
    delegate cover, cover_size, to: (@match || literal.type)
  end
end
