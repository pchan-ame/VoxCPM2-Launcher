"""Pin the arm64 inference libraries without changing the shared 1.x runtime."""
import hashlib, subprocess, zipfile, shutil, tarfile
from pathlib import Path

wheel = 'https://files.pythonhosted.org/packages/23/9b/28d6b76762ced68a3f90328b14117edece2e833f276526b4ef24a1d1197e/sherpa_onnx_core-2.0.4-py3-none-macosx_11_0_arm64.whl'
vad = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/silero_vad.onnx'

def get(url, name, digest):
    path = Path.home() / 'Library/Caches/VoxCPM2-build' / name
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        subprocess.run(['curl', '-fsSL', '--retry', '3', url, '-o', path], check=True)
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError('Checksum mismatch: ' + name)
    return path

sense_name = 'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2024-07-17'
sense_digest = '7d1efa2138a65b0b488df37f8b89e3d91a60676e416f515b952358d83dfd347e'
sense_files = {
    'model.int8.onnx': 'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51',
    'tokens.txt': 'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc',
    'LICENSE': '221c6df10b0931a5629adad671ea48fb7747e034c414b6d2bfa275bc3dd4ea17',
    'README.md': '763991a00edaea534ab36bf1b7cf89e61e911666dcfabbba71f91f9f7c593a63',
}

def sense_archive():
    filename = sense_name + '.tar.bz2'
    return get(vad.rsplit('/',1)[0]+'/'+filename, filename, sense_digest)

def verify_sense(folder):
    for name, digest in sense_files.items():
        file = folder / name
        if file.is_symlink() or not file.is_file() or hashlib.sha256(file.read_bytes()).hexdigest() != digest:
            raise ValueError('Invalid bundled SenseVoiceSmall file: ' + name)

def bundle_sense(contents):
    folder = contents / 'Resources/SenseVoiceSmall'
    folder.mkdir(exist_ok=True)
    with tarfile.open(sense_archive(), 'r|bz2') as archive:
        for member in archive:
            name = Path(member.name).name
            if member.name == sense_name+'/'+name and name in sense_files and member.isfile():
                with archive.extractfile(member) as src, (folder/name).open('wb') as dst:
                    shutil.copyfileobj(src,dst)
    verify_sense(folder)

def prepare(contents):
    whl = get(wheel, 'core-2.0.4.whl', 'e5ee190b0ec1ffb00b8bacb1b4b3aed1ad6ae4d4d16b9a4f245244cfe9c18e4a')
    lib = contents/'Frameworks'
    lib.mkdir(exist_ok=True)
    with zipfile.ZipFile(whl) as z:
        header = z.extract('sherpa_onnx/include/sherpa-onnx/c-api/c-api.h', whl.parent)
        for name in ('libonnxruntime.dylib','libsherpa-onnx-c-api.dylib'):
            (lib/name).write_bytes(z.read('sherpa_onnx/lib/'+name))
            subprocess.run(['codesign','--force','-s','-',lib/name],check=True)
    shutil.copyfile(get(vad,'silero_vad.onnx','9e2449e1087496d8d4caba907f23e0bd3f78d91fa552479bb9c23ac09cbb1fd6'),contents/'Resources/silero_vad.onnx')
    return ['-import-objc-header',header,'-L',lib,'-lsherpa-onnx-c-api','-Xlinker','-rpath','-Xlinker','@executable_path/../Frameworks']
