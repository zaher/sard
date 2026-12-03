# 08_control_flow: branches, continue, and integer operations (mirrors 08_control_flow.sard)
total = 0
for i in range(1000000):
    if i % 3 == 0:
        continue
    if i % 7 == 0:
        total += 2
    else:
        total += 1
print(total)
