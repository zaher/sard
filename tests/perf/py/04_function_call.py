# 04_function_call: user-defined function calls (mirrors 04_function_call.sard)
def add_one(n):
    return n + 1


total = 0
for i in range(200000):
    total = add_one(i)
print(total)
