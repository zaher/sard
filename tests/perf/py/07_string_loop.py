# 07_string_loop: string iteration and character assignment (mirrors 07_string_loop.sard)
text = "abcdefghijklmnopqrstuvwxyz"
count = 0
for _ in range(10000):
    for c in text:
        count += 1
print(count)
