class Foo
  @v : Int32 | Bool | UInt8[12]

  def initialize
    @v = 1 || true

    # X64: [[DEST:%.*]] = getelementptr inbounds %Foo, ptr %self, i32 0, i32 1
    # X64: [[SRC:%.*]] = load %"(Bool | Int32)", ptr {{.*}}
    # X64-NEXT: store %"(Bool | Int32)" {{.*}}[[SRC]], ptr {{.*}}[[DEST]]
  end
end

Foo.new
