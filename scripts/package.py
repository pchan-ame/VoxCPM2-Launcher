"""Create a signed-app drag-install image and native macOS release segments."""
from pathlib import Path
import os, tempfile, subprocess as sp, hashlib, shutil
root=Path(__file__).resolve().parents[1]
app=root/'VoxCPM2.app'
out=root/'dist'
def run(*args):sp.run(args,check=True)
run('codesign','--verify','--strict',app)
out.mkdir(exist_ok=False)
with tempfile.TemporaryDirectory(dir=root,prefix='.pack-') as temp:
    folder=Path(temp)/'image';folder.mkdir()
    run('cp','-cR',app,folder/app.name)
    os.symlink('/Applications',folder/'Applications')
    shutil.copyfile(root/'LICENSE',folder/'LICENSE')
    shutil.copyfile(root/'licenses'/'NOTICES.md',folder/'NOTICES.md')
    dmg=Path(temp)/'full.dmg'
    run('hdiutil','create','-quiet','-fs','HFS+','-volname','VoxCPM2-Launcher','-srcfolder',folder,'-format','ULFO',dmg)
    run('hdiutil','segment','-quiet','-o',out/'VoxCPM2-Launcher-arm64.dmg','-segmentSize','1800m',dmg)
files=sorted(out.glob('*.dmg*'))
assert files and all(0<f.stat().st_size<2**31 for f in files)
with (out/'SHA256SUMS.txt').open('w') as hashes:
    for file in files:
        print(file.name,file.stat().st_size,flush=True)
        with file.open('rb') as f:
            h=hashlib.sha256()
            for block in iter(lambda:f.read(4*1024*1024),b''):h.update(block)
            print(h.hexdigest(),file.name,sep='  ',file=hashes)
