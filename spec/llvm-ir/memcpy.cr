lib LibMylib
  struct Foo
    x : Int64
    y : Int64
  end
end

a = 1
f = ->(s : LibMylib::Foo) {
  a
}

s = LibMylib::Foo.new
f.call(s)

# X64: [[SRC:%.*]] = alloca { i64, i64 }
# X64: ctx_is_null:
# X64-NEXT: [[DEST:%.*]] = getelementptr inbounds %"struct.LibMylib::Foo", ptr %s, i32 0, i32 0
# X64-NEXT: call void @llvm.memcpy.p0.p0.i64(ptr align 8 {{.*}}[[SRC]], ptr align 8 {{.*}}[[DEST]], i64 16, i1 false)
