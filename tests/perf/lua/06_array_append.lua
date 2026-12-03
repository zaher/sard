-- 06_array_append: array append with copy each step (mirrors 06_array_append.sard)
-- Sard appends with value semantics (arr = arr + [i] copies); the equivalent
-- here builds a fresh table and copies the previous elements.
local arr = {}
for i = 0, 1999 do
    local n = {}
    for k = 1, #arr do
        n[k] = arr[k]
    end
    n[#n + 1] = i
    arr = n
end
print(#arr)
print(arr[2000])
