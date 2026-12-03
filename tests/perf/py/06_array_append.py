# 06_array_append: list append with copy each step (mirrors 06_array_append.sard)
# Sard appends with value semantics (arr = arr + [i] copies), mirrored here.
arr = []
for i in range(2000):
    arr = arr + [i]
print(len(arr))
print(arr[1999])
