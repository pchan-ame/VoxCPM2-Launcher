from pathlib import Path
import subprocess as sp, json,shutil
res=Path('VoxCPM2.app/Contents/Resources')
shutil.copyfile('src/audio/render.py',res/'render.py')
job={'text':'清晨，第一缕阳光落在窗台上。今天，也从一个好故事开始吧。','style':'温柔清晰的年轻女声，用普通话自然地讲故事','pause':0.4}
data=sp.check_output([res/'runtime/bin/python','-IBu',res/'render.py'],input=json.dumps(job).encode())
assert data.startswith(b'RIFF')
Path('assets/sample.wav').write_bytes(data)
