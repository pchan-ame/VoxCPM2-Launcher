"""Exercise a release ZIP on a temporary copy of the installed base app."""
from pathlib import Path
import subprocess as sp, tempfile, sys, plistlib, wave

def run(*cmd, ok=True):
    r = sp.run(cmd, capture_output=True, text=True, timeout=150)
    if (r.returncode == 0) != ok:
        raise RuntimeError((str(cmd[0]), r.returncode, r.stdout[-500:], r.stderr[-500:]))
    return r.stdout

with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    run('ditto', '-x', '-k', sys.argv[1], root)
    updater, = root.glob('*.app')
    run('codesign', '--verify', '--strict', updater)
    tool = updater / 'Contents/MacOS/Update'
    app = root / 'VoxCPM2.app'
    run('cp', '-cR', sys.argv[2], app)
    model = app / 'Contents/Resources/VoxCPM2-bf16/config.json'
    original = model.read_bytes()
    damaged = original + b' '
    model.write_bytes(damaged)
    before = app.stat().st_ino
    print(run(tool, '--test-copy', root, ok=False))
    assert app.stat().st_ino == before and model.read_bytes() == damaged
    model.write_bytes(original)
    run(tool, '--test-copy', root)
    run('codesign', '--verify', '--strict', app)
    version = plistlib.loads((app / 'Contents/Info.plist').read_bytes())['CFBundleShortVersionString']
    assert version == (Path(__file__).resolve().parents[1] / 'VERSION').read_text().strip()
    from sys import path
    path.insert(0,str(Path(__file__).resolve().parents[1]))
    from scripts.dialogue import verify_sense
    verify_sense(app / "Contents/Resources/SenseVoiceSmall")
    print(version, run(tool, '--test-copy', root, ok=False))
    audio = root / 'test.wav'
    run(app / 'Contents/MacOS/voxcpm2', '今天天气不错。', '温柔', '--standard', '--save', audio)
    with wave.open(str(audio)) as wav:
        print(wav.getparams())
        assert wav.getframerate() == 48000 and wav.getnframes() > 10000
