# 05_object_method: object member access and method call (mirrors 05_object_method.sard)
class Counter:
    def __init__(self):
        self.value = 0

    def inc(self):
        self.value += 1
        return self.value


c = Counter()
last = 0
for _ in range(200000):
    last = c.inc()
print(c.value)
print(last)
