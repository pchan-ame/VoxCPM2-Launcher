from pathlib import Path
from scripts.dialogue import prepare, bundle_sense
import subprocess as sp,sys,plistlib,shutil,os
base=Path(__file__).resolve().parent
app=base/'VoxCPM2.app'
contents=app/'Contents';res=contents/'Resources';res.mkdir(parents=True,exist_ok=True)
exe=contents/'MacOS/VoxStudio';exe.parent.mkdir(parents=True,exist_ok=True)
def run(*args):sp.run(args,check=True,cwd=base)
# Reuse the self-contained runtime from a release, not a system Python venv.
seed=Path(os.environ.get('VOX_APP','/Applications/VoxCPM2.app')).resolve()
if seed==app.resolve():raise SystemExit('请把 VOX_APP 指向构建目录之外的正式版')
resources=seed/'Contents/Resources'
if not (res/'runtime').exists():
    if not (resources/'runtime/bin/python').is_file():raise SystemExit('需要正式版运行时，请先安装 Release 或设置 VOX_APP')
    run('cp','-R',resources/'runtime',res/'runtime')
# Exclude local Python caches from the signed, shared runtime.
for cache in (res/'runtime').rglob('__pycache__'):
    if cache.is_dir() and not cache.is_symlink():shutil.rmtree(cache)
for model in ('VoxCPM2-bf16','Qwen3-ASR-0.6B-bf16','Qwen3-ForcedAligner-0.6B-bf16'):
    if not (res/model).exists() and (resources/model).is_dir():run('cp','-R',resources/model,res/model)
    run(sys.executable,'scripts/fetch.py',model)
if not (res/'Icon.icns').exists():
    run('swift','scripts/icon.swift');run('iconutil','-c','icns','Icon.iconset','-o',res/'Icon.icns')
for f in (base/'src/audio').glob('*.py'):shutil.copyfile(f,res/f.name)
shutil.copyfile(base/'assets/sample.wav',res/'Sample.wav')
shutil.copyfile(base/'LICENSE',res/'LICENSE')
shutil.copyfile(base/'licenses'/'NOTICES.md',res/'NOTICES.md')
for notice in ('SileroVAD.txt','ONNXRuntime.txt','SherpaONNX.txt'):
    shutil.copyfile(base/'licenses'/notice,res/notice)
bundle_sense(contents)
version=(base/'VERSION').read_text().strip()
debug='--dialogue' in sys.argv or '--test' in sys.argv or '--preview' in sys.argv
with (contents/'Info.plist').open('wb') as file:
    plistlib.dump(dict(CFBundleName='VoxCPM2',CFBundleDisplayName='VoxCPM2',CFBundleExecutable=exe.name,
        CFBundleIdentifier='local.voxcpm2.studio'+('.test' if debug else ''),CFBundleShortVersionString=version,CFBundleVersion=str(sum(int(n)*m for n,m in zip(version.split('.'),(10000,100,1)))),CFBundlePackageType='APPL',
        CFBundleIconFile='Icon.icns',NSHighResolutionCapable=True,NSPrincipalClass='NSApplication',
        NSMicrophoneUsageDescription='录制声音用于本地声线学习和语音识别。语音对话只将转写文字及所选上下文发送给你配置的 AI。',
        CFBundleDevelopmentRegion='zh_CN',CFBundleLocalizations=['zh-Hans'],LSMinimumSystemVersion='14.0'),file)
flags=['-D','DEBUG'] if debug else ['-O']
# The standalone 27.3 SDK lacks SwiftUIMacros; use the installed 26 SDK when available.
sdk=Path('/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk')
if sdk.is_dir(): flags+=['-sdk',sdk]
run('swiftc','-target','arm64-apple-macos14.0',*flags,*prepare(contents),*(base/'src/macOS').glob('*.swift'),'-o',exe)
run('swiftc','-O','-target','arm64-apple-macos14.0',base/'src/macOS/VoiceProfile.swift',base/'src/macOS/SpeechQuality.swift',base/'src/cli/main.swift','-o',exe.parent/'voxcpm2')
run('codesign','--force','-s','-',app)
if debug:run(exe,*sys.argv[1:])
