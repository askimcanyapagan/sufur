#!/usr/bin/env python3
"""Assembles boot.s with the Command Line Tools and writes Sources/SufurCore/BootCode.swift."""
import base64, pathlib, struct, subprocess, tempfile

here = pathlib.Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as folder:
    out = pathlib.Path(folder) / "boot.o"
    subprocess.run(["clang", "-target", "i386-unknown-linux-gnu", "-c", here / "boot.s", "-o", out], check=True)
    elf = out.read_bytes()
table, = struct.unpack_from("<I", elf, 32)
size, count, names = struct.unpack_from("<HHH", elf, 46)
sections = [struct.unpack_from("<10I", elf, table + i * size) for i in range(count)]
name = lambda s: elf[sections[names][4] + s[0]:].split(b"\0")[0].decode()
assert not any(s[1] in (4, 9) for s in sections), "the code must not need linking"
text = next(elf[s[4]:s[4] + s[5]] for s in sections if name(s) == ".text")
assert len(text) == 440 + 420 + 2048
wrap = lambda data: "\n".join("        " + t for t in
                              (lambda b: [b[i:i + 100] for i in range(0, len(b), 100)])(base64.b64encode(data).decode()))
parts = [("mbr", "Sector 0 of the drive, before the disk signature.", text[:440]),
         ("vbr", "Sector 0 of the partition, from byte 0x5A.", text[440:860]),
         ("stage2", "Sectors 12-15 of the partition.", text[860:])]
body = "\n".join(f'    /// {note}\n    static let {n} = decode("""\n{wrap(d)}\n        """)' for n, note, d in parts)
(here.parent.parent / "Sources/SufurCore/BootCode.swift").write_text(f'''import Foundation

/// Generated from scripts/bootcode/boot.s by scripts/bootcode/build.py. Do not edit.
enum BootCode {{
{body}

    private static func decode(_ text: String) -> Data {{
        Data(base64Encoded: text, options: .ignoreUnknownCharacters)!
    }}
}}
''')
