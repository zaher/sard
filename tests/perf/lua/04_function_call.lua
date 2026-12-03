-- 04_function_call: user-defined function calls (mirrors 04_function_call.sard)
local function add_one(n)
    return n + 1
end

local sum = 0
for i = 0, 199999 do
    sum = add_one(i)
end
print(sum)
