-- 08_control_flow: branches, continue, and integer operations (mirrors 08_control_flow.sard)
local sum = 0
for i = 0, 999999 do
    if i % 3 == 0 then
        goto continue
    end
    if i % 7 == 0 then
        sum = sum + 2
    else
        sum = sum + 1
    end
    ::continue::
end
print(sum)
