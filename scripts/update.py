"""Package the full lightweight app layer against a fixed major-version base."""
from pathlib import Path
import hashlib, json, plistlib, shutil, subprocess, tempfile

root = Path(__file__).resolve().parents[1]
version = (root / 'VERSION').read_text().strip()
major, minor, patch = map(int, version.split('.'))
if not (minor or patch):
    raise SystemExit('请用 scripts/package.py 构建大版本完整包')
base = json.loads((root / 'models' / f'base-{major}.json').read_text())
app = root / 'VoxCPM2.app'
contents = app / 'Contents'

def run(*args):
    subprocess.run(args, check=True)

run('codesign', '--verify', '--strict', app)
if plistlib.loads((contents / 'Info.plist').read_bytes())['CFBundleShortVersionString'] != version:
    raise SystemExit('请先运行 python3 build.py 构建当前版本')
from shared_files import fingerprint
from dialogue import verify_sense
verify_sense(contents / "Resources/SenseVoiceSmall")
if fingerprint(contents, base['shared']) != base['sha256']:
    raise SystemExit('模型或运行时与完整包不匹配，不能生成累积更新包')

out = root / 'dist'
out.mkdir(exist_ok=True)
archive = out / f'VoxCPM2-Launcher-{version}-Update-arm64.zip'
with tempfile.TemporaryDirectory(dir=root, prefix='.pack-') as tmp:
    updater = Path(tmp) / f'VoxCPM2 更新至 {version}.app'
    bundle = updater / 'Contents'
    resources = bundle / 'Resources'
    (bundle / 'MacOS').mkdir(parents=True)
    def skip(path, names):
        return base['shared'] if Path(path) == contents / 'Resources' else []
    shutil.copytree(contents, resources / 'Payload/Contents', ignore=skip, symlinks=True)
    shutil.copy2(contents / 'Resources/Icon.icns', resources / 'Icon.icns')
    info = dict(CFBundleName='VoxCPM2 更新', CFBundleExecutable='Update', CFBundleIconFile='Icon.icns',
                CFBundleIdentifier='local.voxcpm2.updater', CFBundlePackageType='APPL',
                CFBundleShortVersionString=version, CFBundleVersion=version, LSMinimumSystemVersion='14.0',
                SharedResources=base['shared'], BaseVersion=base['version'])
    (bundle / 'Info.plist').write_bytes(plistlib.dumps(info))
    run('swiftc', '-target', 'arm64-apple-macos14.0', '-O', root / 'src/updater/main.swift', '-o', bundle / 'MacOS/Update')
    run('codesign', '--force', '-s', '-', updater)
    run('codesign', '--verify', '--strict', updater)
    temp = Path(tmp) / 'update.zip'
    run('ditto', '-c', '-k', '--keepParent', updater, temp)
    if temp.stat().st_size > 240_000_000:
        raise SystemExit('更新包异常大，请检查是否误打包了完整包资源')
    temp.replace(archive)
checksum = hashlib.sha256(archive.read_bytes()).hexdigest()
archive.with_suffix('.zip.sha256').write_text(f'{checksum}  {archive.name}\n')
print(archive, archive.stat().st_size)
