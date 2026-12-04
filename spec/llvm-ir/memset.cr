Pointer(UInt8).malloc(10)

# X32: [[PTR:%.*]] = call ptr @malloc([[SIZE:.*]])
# X32-NEXT: call void @llvm.memset.p0.i32(ptr align 4 {{.*}}[[PTR]], i8 0, {{.*}}[[SIZE]], i1 false)

# X64: [[PTR:%.*]] = call ptr @malloc([[SIZE:.*]])
# X64-NEXT: call void @llvm.memset.p0.i64(ptr align 4 {{.*}}[[PTR]], i8 0, {{.*}}[[SIZE]], i1 false)
