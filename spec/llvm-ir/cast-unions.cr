(1 || true).as(Int32 | Bool | UInt8[12])

# X64: [[DEST:%.*]] = alloca %"(Bool | Int32 | StaticArray(UInt8, 12))"
# X64: [[SRC:%.*]] = load %"(Bool | Int32)", ptr {{.*}}
# X64-NEXT: store %"(Bool | Int32)" {{.*}}[[SRC]], ptr {{.*}}[[DEST]]
