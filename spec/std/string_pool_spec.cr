require "spec"
require "string_pool"

describe StringPool do
  it "is empty" do
    pool = StringPool.new
    pool.empty?.should be_true
    pool.size.should eq(0)
  end

  it "gets string" do
    pool = StringPool.new
    s1 = pool.get "foo"
    s2 = pool.get "foo"

    s1.should eq("foo")
    s2.should eq("foo")
    s1.should be(s2)
    pool.size.should eq(1)
  end

  it "gets string IO" do
    pool = StringPool.new
    io = IO::Memory.new "foo"

    s1 = pool.get io
    s2 = pool.get "foo"

    s1.should eq("foo")
    s2.should eq("foo")
    s1.should be(s2)
    pool.size.should eq(1)
  end

  it "gets slice" do
    pool = StringPool.new
    slice = Bytes.new(3, 'a'.ord.to_u8)

    s1 = pool.get(slice)
    s2 = pool.get(slice)

    s1.should eq("aaa")
    s2.should eq("aaa")
    s1.should be(s2)
    pool.size.should eq(1)
  end

  it "gets pointer with size" do
    pool = StringPool.new
    slice = Bytes.new(3, 'a'.ord.to_u8)

    s1 = pool.get(slice.to_unsafe, slice.size)
    s2 = pool.get(slice.to_unsafe, slice.size)

    s1.should eq("aaa")
    s2.should eq("aaa")
    s1.should be(s2)
    pool.size.should eq(1)
  end

  it "#get?" do
    pool = StringPool.new
    str = "foo"

    pool.get?(str).should be_nil
    pool.get?(str.to_slice).should be_nil
    pool.get?(str.to_unsafe, str.bytesize).should be_nil
    pool.get?(IO::Memory.new(str)).should be_nil

    s = pool.get(str)

    pool.get?(str).should be(s)
    pool.get?(str.to_slice).should be(s)
    pool.get?(str.to_unsafe, str.bytesize).should be(s)
    pool.get?(IO::Memory.new(str)).should be(s)

    pool.size.should eq(1)
  end

  it "puts many" do
    pool = StringPool.new
    10_000.times do |i|
      pool.get(i.to_s)
    end
    pool.size.should eq(10_000)
  end

  it "can be created with larger initial capacity" do
    pool = StringPool.new(initial_capacity: 32)
    s1 = pool.get "foo"
    s2 = pool.get "foo"
    s1.should be(s2)
    pool.size.should eq(1)
  end

  it "doesn't fail if initial capacity is too small" do
    pool = StringPool.new(initial_capacity: 0)
    100.times do |i|
      pool.get(i.to_s)
    end
    pool.size.should eq(100)
  end

  it "doesn't fail if initial capacity is not a power of 2" do
    pool = StringPool.new(initial_capacity: 17)
    100.times do |i|
      pool.get(i.to_s)
    end
    pool.size.should eq(100)
  end

  describe "when it grows" do
    it "keeps every string reachable, unchanged and stored once, after each new string" do
      # Growing only happens while a string is added. Checking every string after
      # every addition covers the step before, at and after each growth, whatever
      # capacity, threshold or hash function the pool uses.
      string_pool = StringPool.new
      list_of_stored_strings = [] of String

      200.times do |string_number|
        string_pool.get?(string_number.to_s).should be_nil, "a string was found before it was stored"
        list_of_stored_strings << string_pool.get(string_number.to_s)

        expect_every_string_to_be_intact(string_pool, list_of_stored_strings) do |stored_string_number|
          stored_string_number.to_s
        end
      end
    end

    it "finds the new string when growing changes the slot it belongs in" do
      # Slots 0 to 5 are taken, so the next string makes the pool grow.
      # That string belongs in slot 6 of 8, and in slot 14 of 16.
      expect_strings_to_survive_growing(
        slots_filled_before_growing: [0, 1, 2, 3, 4, 5],
        free_slot_before_growing: 6,
        slot_of_new_string_after_growing: 14,
      )
    end

    it "does not overwrite the string that growing moved into the slot that was free" do
      # Two strings want slot 3. Growing moves the second one into slot 6, the
      # slot that was free for the new string before the pool grew.
      expect_strings_to_survive_growing(
        slots_filled_before_growing: [3, 3, 4, 2, 2, 2],
        free_slot_before_growing: 6,
        slot_of_new_string_after_growing: 6,
      )
    end
  end
end

# Fills a pool of 8 slots up to its limit, then adds the string that makes it grow
# to 16 slots, then one more. Every string is checked at each of the three steps.
#
# The setup is checked too: when the pool's capacity, threshold or hash function
# changes, the spec fails and asks for new slots, so it never passes without
# testing the growth.
private def expect_strings_to_survive_growing(
  *,
  slots_filled_before_growing : Array(Int32),
  free_slot_before_growing : Int32,
  slot_of_new_string_after_growing : Int32,
) : Nil
  capacity_before_growing = 8
  capacity_after_growing = 16
  string_pool = StringPool.new(initial_capacity: capacity_before_growing)
  list_of_contents = [] of String
  list_of_stored_strings = [] of String

  add_string_for_slot = ->(slot : Int32) do
    contents = find_unused_contents_for_slot(slot, capacity_after_growing, list_of_contents)
    string_pool.get?(contents).should be_nil, "a string was found before it was stored"
    list_of_contents << contents
    list_of_stored_strings << string_pool.get(contents)
    string_pool.@hashes.to_slice(string_pool.@capacity).should contain(hash_of(contents)), "the pool calculates its hashes differently: update hash_of"
    expect_every_string_to_be_intact(string_pool, list_of_stored_strings) do |stored_string_number|
      list_of_contents[stored_string_number]
    end
  end

  slots_filled_before_growing.each { |slot| add_string_for_slot.call(slot) }
  string_pool.@capacity.should eq(capacity_before_growing), "the pool grew earlier than this spec expects: choose new slots"
  string_pool.@hashes[free_slot_before_growing].should eq(0_u64), "the free slot is taken: choose new slots"

  add_string_for_slot.call(slot_of_new_string_after_growing)
  string_pool.@capacity.should eq(capacity_after_growing), "the pool did not grow where this spec expects it: choose new slots"

  add_string_for_slot.call(slot_of_new_string_after_growing)
  string_pool.@capacity.should eq(capacity_after_growing)
end

private def expect_every_string_to_be_intact(string_pool : StringPool, list_of_stored_strings : Array(String), & : Int32 -> String) : Nil
  list_of_stored_strings.each_with_index do |stored_string, stored_string_number|
    original_contents = yield stored_string_number
    stored_string.should eq(original_contents), "a stored string was changed"
    string_pool.get?(original_contents).should be(stored_string), "a stored string is hidden or was overwritten"
    string_pool.get(original_contents).should be(stored_string), "a stored string was stored twice"
  end
  string_pool.size.should eq(list_of_stored_strings.size)
end

private def find_unused_contents_for_slot(slot : Int32, capacity : Int32, list_of_used_contents : Array(String)) : String
  (0..).each do |string_number|
    contents = "string #{string_number}"
    next if list_of_used_contents.includes?(contents)

    return contents if hash_of(contents) % capacity == slot
  end
  raise "unreachable"
end

# The same calculation as `StringPool#hash`, which is private.
private def hash_of(contents : String) : UInt64
  contents.to_slice.hash(Crystal::Hasher.new).result | 0x8000000000000000_u64
end
