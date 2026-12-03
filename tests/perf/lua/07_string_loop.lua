-- 07_string_loop: string iteration and character assignment (mirrors 07_string_loop.sard)
local text = "abcdefghijklmnopqrstuvwxyz"
local count = 0
for _ = 1, 10000 do
    for k = 1, #text do
        local c = text:sub(k, k)
        count = count + 1
    end
end
print(count)
