-- 01_while_counter: while loop with local integer assignment (mirrors 01_while_counter.sard)
local sum = 0
local i = 0
while i < 1000000 do
    i = i + 1
    sum = sum + i
end
print(sum)
