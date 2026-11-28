"""Every AAC save names its coder: newer ffmpeg builds default to "nmr", which hangs for good on
some sound with no error (CleanView's saves froze, 2026-11-27); CleanListen's saves use "fast"
since "twoloop" looped forever on a mono 24 kHz book (2026-11-05)."""
import re
import shutil
import subprocess
from pathlib import Path

import pytest

import readaloud as R

HERE = Path(__file__).resolve().parent.parent


def test_no_plain_aac_save_anywhere():
    for f in sorted(HERE.glob("*.py")) + sorted(HERE.glob("*.pyw")):
        src = f.read_text(encoding="utf8", errors="ignore")
        for m in re.finditer(r'"-c:a",\s*"aac"', src):
            line = src[src.rfind("\n", 0, m.start()) + 1:src.find("\n", m.end())]
            assert "-aac_coder" in line, f"{f.name}: {line.strip()}"


def test_readaloud_uses_the_fast_coder():
    assert R.AAC == ["-c:a", "aac", "-aac_coder", "fast"]
    gpu = (HERE / "readaloud_gpu.py").read_text(encoding="utf8")
    assert "R.AAC +" in gpu


def _ffmpeg():
    for p in (HERE / "bin" / "ffmpeg.exe", Path.home() / "AppData/Local/CleanListen/app/bin/ffmpeg.exe"):
        if p.exists():
            return str(p)
    return shutil.which("ffmpeg")


@pytest.mark.skipif(not _ffmpeg(), reason="no ffmpeg here")
def test_a_real_save_finishes(tmp_path):
    out = tmp_path / "ch.m4a"
    cmd = [_ffmpeg(), "-y", "-v", "error", "-f", "lavfi", "-i",
           "anoisesrc=d=3:c=pink:r=24000,aformat=channel_layouts=mono"] + R.AAC + \
        ["-b:a", R.BITRATE, "-f", "mp4", str(out)]
    subprocess.run(cmd, check=True, timeout=60)
    assert out.stat().st_size > 1000
