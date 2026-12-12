"""Build the public Mini Signal v6.7 download from an explicit list of files."""

from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "hardware" / "mini-signal"
OUTPUT = ROOT / "dist" / "mini-signal-print-kit-v6.7.zip"
FILES = (
    "README.md",
    "README.zh-CN.md",
    "BOM.md",
    "assembly.md",
    "3d-print/LICENSE.md",
    "3d-print/front-v6.1.stl",
    "3d-print/back-v6.0.stl",
    "3d-print/diffuser-v6.4-1mm.stl",
    "3d-print/mount-v6.7-4mm.stl",
    "3d-print/mount-v6.7-5mm.stl",
    "3d-print/mount-v6.7-6mm.stl",
)


if __name__ == "__main__":
    OUTPUT.parent.mkdir(exist_ok=True)
    with ZipFile(OUTPUT, "w") as archive:
        for name in FILES:
            # Fixed timestamps and permissions. Exclude local filesystem metadata.
            entry = ZipInfo(name)
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, (SOURCE / name).read_bytes(), ZIP_DEFLATED, 9)
    print(OUTPUT)
