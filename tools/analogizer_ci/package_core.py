#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Package the Analogizer build of Mortal Kombat II (EmDav.MK2) as a ZIP for the SD card.

Input: dist (the repository's own Cores/, Platforms/, Assets/ and Presets/ trees, ROM-free) and the
compressed bitstream. Output: a ZIP with Cores/, Platforms/, Assets/, Presets/ at its root.

The release is a separate core that installs next to the original one:

    Cores/<AUTHOR>.<shortname><SUFFIX>/       (default: RndMnkIII.MK2_Analogizer)
    Assets/<platform>/<AUTHOR>.<shortname><SUFFIX>/
    Presets/<AUTHOR>.<shortname><SUFFIX>/<kind>/<platform>/<AUTHOR>.<shortname><SUFFIX>/

core.json gets the new author, shortname and url; the version stays the original core's and
date_release is the day the build is made. icon.bin is replaced by the RndMnkIII icon. The identity
is set only here (CLI options / the constants below), so the branch keeps the upstream metadata and
merges from upstream stay clean.

Options:
  --rbf-r FILE   bitstream already bit-reversed per byte (what build.sh writes)   } one of them
  --rbf FILE     raw RBF from Quartus; the bits of every byte are reversed here   }
  --keep-id      keep the upstream author/shortname (a drop-in replacement of the original core)
"""
import argparse
import datetime
import hashlib
import json
import sys
import zipfile
from pathlib import Path

AUTHOR = "RndMnkIII"
SUFFIX = "_Analogizer"
URL = "https://github.com/RndMnkIII/openFPGA-MortalKombat2"
MAX_NAME = 31          # openfpga-validator 0.7.0: shortname and author at most 31 characters
ICON_SIZE = 2592       # 36 x 36 pixels, 16 bits each
RBF_MIN, RBF_MAX = 256 * 1024, 8 * 1024 * 1024
FORBIDDEN = (".rom", ".sof", ".nv", ".eep", ".zip", ".7z", ".rbf")
MAX_OTHER_ENTRY = 4 * 1024 * 1024
REV = bytes(int(f"{n:08b}"[::-1], 2) for n in range(256))


def fail(msg):
    print("::error::" + msg)
    sys.exit(1)


def sha(b):
    return hashlib.sha256(b).hexdigest()


def dump(obj):
    return (json.dumps(obj, indent=4) + "\n").encode()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dist", default="dist")
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--rbf-r")
    g.add_argument("--rbf")
    ap.add_argument("--out", required=True, help="ZIP to write (refuses to overwrite)")
    ap.add_argument("--author", default=AUTHOR)
    ap.add_argument("--name-suffix", default=SUFFIX)
    ap.add_argument("--url", default=URL)
    ap.add_argument("--icon", default=str(Path(__file__).with_name("icon_RndMnkIII.bin")))
    ap.add_argument("--keep-id", action="store_true")
    ap.add_argument("--release-date", default=datetime.datetime.now(datetime.timezone.utc).date().isoformat(),
                    help="date_release, YYYY-MM-DD (default: today, UTC)")
    ap.add_argument("--license-file", action="append", default=["LICENSE", "THIRD-PARTY.md", "Analogizer.md"],
                    help="repo files added at the ZIP root (those that exist)")
    a = ap.parse_args()

    dist, out = Path(a.dist), Path(a.out)
    if out.exists():
        fail("refusing to overwrite %s" % out)
    try:
        datetime.date.fromisoformat(a.release_date)
        assert len(a.release_date) == 10
    except (ValueError, AssertionError):
        fail("--release-date must be YYYY-MM-DD, got %r" % a.release_date)

    rbf_path = Path(a.rbf_r or a.rbf)
    if not rbf_path.is_file():
        fail("bitstream not found: %s" % rbf_path)
    bit = rbf_path.read_bytes()
    if not RBF_MIN < len(bit) < RBF_MAX:
        fail("bitstream size %d is outside %d..%d bytes" % (len(bit), RBF_MIN, RBF_MAX))
    if a.rbf:
        bit = bit.translate(REV)

    cores = sorted((dist / "Cores").glob("*/core.json"))
    if len(cores) != 1:
        fail("expected exactly one Cores/<id>/core.json under %s, found %d" % (dist, len(cores)))
    old_dir = cores[0].parent
    old_id = old_dir.name
    core = json.loads(cores[0].read_text())
    md = core["core"]["metadata"]
    hw = core["core"]["framework"].get("hardware", {})
    if "analogizer" not in md["platform_ids"]:
        fail("core.json has no 'analogizer' platform id")
    if hw.get("cartridge_adapter") != 0 or isinstance(hw.get("cartridge_adapter"), bool):
        fail("cartridge_adapter must be the integer 0 (the validator accepts only -1 or 0)")
    data = json.loads((old_dir / "data.json").read_text())
    if not any(s.get("id") == 10 and s.get("filename") == "analogizer.bin" and str(s.get("address")).lower() == "0xf7000000"
               for s in data["data"]["data_slots"]):
        fail("data.json has no analogizer.bin slot 10 at 0xF7000000")

    if a.keep_id:
        new_id = old_id
    else:
        short = md["shortname"]
        if a.name_suffix and not short.endswith(a.name_suffix):
            short += a.name_suffix
        if len(short) > MAX_NAME or len(a.author) > MAX_NAME:
            fail("author/shortname longer than %d characters" % MAX_NAME)
        if len(a.url) > 63:
            fail("url longer than 63 characters")
        md["author"], md["shortname"], md["url"] = a.author, short, a.url
        new_id = "%s.%s" % (a.author, short)
    md["date_release"] = a.release_date
    version = md["version"]

    icon = Path(a.icon).read_bytes()
    if len(icon) != ICON_SIZE:
        fail("icon is %d bytes, expected %d" % (len(icon), ICON_SIZE))

    renamed = not a.keep_id
    entries = {}   # ZIP path -> bytes
    for f in sorted(dist.rglob("*")):
        if not f.is_file():
            continue
        rel = f.relative_to(dist).as_posix()
        parts = rel.split("/")
        if parts[0] == "Cores" and parts[1] == old_id:
            parts[1] = new_id
        elif parts[0] == "Assets" and len(parts) > 2 and parts[2] == old_id:
            parts[2] = new_id
        elif parts[0] == "Presets" and len(parts) > 4 and parts[1] == old_id:
            # Presets/<core id>/<Interact|Input>/<platform>/<core id>/<instance>.json
            parts[1] = new_id
            if parts[4] == old_id:
                parts[4] = new_id
        name = "/".join(parts)
        b = f.read_bytes()
        if renamed and rel == "Assets/mk2/common/README.txt":
            # the CMOS save lives in Saves/<platform>/<core id>/, so its path follows the new id
            b = b.decode().replace(old_id, new_id).encode()
        if name.lower().endswith(FORBIDDEN):
            fail("forbidden entry (ROM/intermediate data): %s" % name)
        if len(b) > MAX_OTHER_ENTRY:
            fail("unusually large entry for a ROM-free package: %s" % name)
        entries[name] = b
    cdir = "Cores/%s/" % new_id
    entries[cdir + "core.json"] = dump(core)
    entries[cdir + "bitstream.rbf_r"] = bit
    if not a.keep_id:
        entries[cdir + "icon.bin"] = icon
        info = entries.get(cdir + "info.txt", b"").decode()
        entries[cdir + "info.txt"] = (
            "Analogizer build by RndMnkIII of EmDav's Mortal Kombat II core.\n"
            "Not made, tested or supported by the original author.\n\n" + info).encode()

    notice = [
        "Mortal Kombat II (Midway T-Unit, 1993) for Analogue Pocket - Analogizer build",
        "Core folder: Cores/%s%s" % (new_id, "  (the original core is Cores/%s)" % old_id if renamed else ""),
        "",
        "Community build with Analogizer support: analog video (RGBS, RGsB, YPbPr, Y/C and",
        "scandoubler) and SNAC controllers (DB15, NES, SNES, PC Engine, PlayStation and N64),",
        "by RndMnkIII. Not made, tested or supported by the original author.",
        "Version %s is the original core's version; release date %s is the day this build was made."
        % (version, a.release_date),
        "",
        "Remove any game cartridge from the Pocket before using this core: the Analogizer",
        "adapter uses the cartridge port.",
        "Settings: put analogizer.bin (Analogizer Toolbox) in Assets/analogizer/common/.",
        "",
        "Game data: this ZIP contains no ROMs. Build mk2.rom as Assets/mk2/common/README.txt",
        "describes and put it in Assets/mk2/common/ (shared with the original core).",
        "This core's own folder, Assets/mk2/%s, holds only the game list." % new_id,
        "The CMOS save is Saves/mk2/%s/mk2.sav (a separate file from the original core's)." % new_id,
        "",
        "Source and build record: " + (a.url if renamed else URL),
        "",
    ]
    entries["ANALOGIZER_BUILD.txt"] = "\n".join(notice).encode()
    for lf in dict.fromkeys(a.license_file):
        p = Path(lf)
        if p.is_file():
            entries[p.name] = p.read_bytes()

    sums = "".join("%s  %s\n" % (sha(b), n) for n, b in sorted(entries.items()))
    entries["SHA256SUMS.txt"] = sums.encode()

    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "x", zipfile.ZIP_DEFLATED) as z:
        for n in sorted(entries):
            zi = zipfile.ZipInfo(n, (2026, 1, 1, 0, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = 0o644 << 16
            z.writestr(zi, entries[n])
    with zipfile.ZipFile(out) as z:
        if z.testzip() is not None:
            fail("ZIP integrity check failed")
        for n, b in entries.items():
            if z.read(n) != b:
                fail("verification mismatch: " + n)
    print(json.dumps({"zip": out.name, "core_dir": cdir, "version": version, "date_release": a.release_date,
                      "bitstream_sha256": sha(bit), "zip_sha256": sha(out.read_bytes()),
                      "entries": sorted(entries)}, indent=2))


if __name__ == "__main__":
    main()
