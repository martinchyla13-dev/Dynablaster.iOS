from pathlib import Path
import sys
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

destination = Path(sys.argv[1])
destination.mkdir(parents=True)
with ZipFile(destination / "valid.zip", "w", ZIP_DEFLATED) as archive:
    archive.writestr("Game/DYNA.EXE", "fixture")
    archive.writestr("Game/LICENSE.TXT", "test data")
with ZipFile(destination / "traversal.zip", "w") as archive:
    archive.writestr("../escape", "rejected")
with ZipFile(destination / "ambiguous.zip", "w") as archive:
    archive.writestr("One/DYNA.EXE", "one")
    archive.writestr("Two/DYNA.EXE", "two")
with ZipFile(destination / "symlink.zip", "w") as archive:
    link = ZipInfo("DYNA.EXE")
    link.create_system = 3
    link.external_attr = 0o120777 << 16
    archive.writestr(link, "target")
with ZipFile(destination / "bad-crc.zip", "w") as archive:
    archive.writestr("DYNA.EXE", "replace-me")
path = destination / "bad-crc.zip"
path.write_bytes(path.read_bytes().replace(b"replace-me", b"broken-crc"))
