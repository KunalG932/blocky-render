#!/usr/bin/env python3
import json
import sys


def main() -> int:
    total = int(sys.argv[1])
    chunks = int(sys.argv[2])
    if total <= 0 or chunks <= 0:
        print("total_frames and chunks must be positive", file=sys.stderr)
        return 1
    base, extra = divmod(total, chunks)
    include, start = [], 0
    for i in range(chunks):
        size = base + (1 if i < extra else 0)
        if size == 0:
            continue
        include.append({"chunk": i, "from": start, "to": start + size})
        start += size
    assert start == total
    print(json.dumps({"include": include}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
