-- 05_object_method: object member access and method call (mirrors 05_object_method.sard)
local counter = { value = 0 }

function counter.inc(self)
    self.value = self.value + 1
    return self.value
end

local last = 0
for _ = 1, 200000 do
    last = counter:inc()
end
print(counter.value)
print(last)
