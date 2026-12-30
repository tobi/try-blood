"""Check ld64.lld's Mach-O layout and ad hoc signature without a macOS SDK."""
import hashlib
from pathlib import Path
import struct
import sys

binary = Path(sys.argv[1]).read_bytes()
magic, cpu, _, kind, count = struct.unpack_from('<5I', binary)
assert magic == 0xfeedfacf and kind == 2  # MH_MAGIC_64 and MH_EXECUTE
assert cpu == {'arm64': 0x100000c, 'x86_64': 0x1000007}[sys.argv[2]]
commands = {}
pos = 32
for _ in range(count):
    command, length = struct.unpack_from('<II', binary, pos)
    commands[command] = pos
    pos += length
assert 0x80000028 in commands  # LC_MAIN
assert struct.unpack_from('<II', binary, commands[0x32] + 8) == (1, 15 << 16)
start, size = struct.unpack_from('<II', binary, commands[0x1d] + 8)
assert start + size == len(binary)
magic, _, count, slot, index = struct.unpack_from('>5I', binary, start)
assert magic == 0xfade0cc0 and count == 1 and slot == 0

# A single CodeDirectory with SHA-256 hashes of every signed page.
cd = binary[start + index:]
magic, _, _, flags, offset, _, _, pages, limit, width, algorithm, _, shift = struct.unpack_from('>9I4B', cd)
assert magic == 0xfade0c02 and flags & 2 and width == 32 and algorithm == 2 and limit == start
step = 1 << shift
assert pages == (limit + step - 1) // step
for i in range(pages):
    digest = hashlib.sha256(binary[i * step:min((i + 1) * step, limit)]).digest()
    assert digest == cd[offset + i * width:offset + (i + 1) * width]
print(f'macOS 15.0, ad hoc signature: {pages} page hashes verified')
