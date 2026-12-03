-- 03_nested_loops: nested loops (mirrors 03_nested_loops.sard)
local sum = 0
for i = 0, 999 do
    for j = 0, 999 do
        sum = sum + j
    end
end
print(sum)
