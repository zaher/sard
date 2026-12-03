# 01_while_counter: while loop with local integer assignment (mirrors 01_while_counter.sard)
sum_ = 0
i = 0
while i < 1000000:
    i += 1
    sum_ += i
print(sum_)
