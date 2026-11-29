#!/usr/bin/env python3
"""Build an original DOS test program and a ZIP containing it."""
import pathlib
import struct
import subprocess
import sys
import tempfile
import zipfile

destination = pathlib.Path(sys.argv[1]).resolve()
destination.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory() as temporary:
    obj = pathlib.Path(temporary) / "input.o"
    binary = pathlib.Path(temporary) / "input.bin"
    subprocess.run(["as", "--32", "-o", obj, pathlib.Path(__file__).with_name("dyna_input_probe.s")], check=True)
    subprocess.run(["ld", "-m", "elf_i386", "-Ttext=0", "--oformat=binary", "-o", binary, obj], check=True)
    payload = binary.read_bytes()

size = len(payload) + 32
header = struct.pack("<14H", 0x5A4D, size % 512, (size + 511) // 512, 0, 2,
                     0x100, 0x100, 0, 0x1000, 0, 0, 0, 0x1C, 0)
program = header.ljust(32, b"\0") + payload
(destination / "DYNA.EXE").write_bytes(program)
with zipfile.ZipFile(destination / "DynaInputProbe.zip", "w", compression=zipfile.ZIP_DEFLATED) as archive:
    archive.writestr("Game/DYNA.EXE", program)
