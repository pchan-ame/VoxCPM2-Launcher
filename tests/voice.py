import subprocess as sp,base64,json,io,wave,sys,math,array
from pathlib import Path
res=Path(sys.argv[1])/'Contents/Resources'
def run(job):
    return sp.check_output([res/'runtime/bin/python','-IBu',res/'render.py'],input=json.dumps(job).encode())
with wave.open('assets/sample.wav') as w:
    data=array.array('h',w.readframes(w.getnframes()))
    pcm=array.array('f',(x/32768 for x in data))
    features=run(dict(pcm=base64.b64encode(pcm).decode(),rate=w.getframerate()))
result=run(dict(features=base64.b64encode(features).decode(),style='轻松自然地说',text='我们一起去公园散步吧。',pause=0.4))
with wave.open(io.BytesIO(result)) as w:
    samples=array.array('h',w.readframes(w.getnframes()))
    assert w.getframerate()==48000 and w.getnframes()>24000 and max(samples)>200
    print('Mono 48k voice reference:',len(samples)/48000,'s; peak:',max(samples),'rms:',math.sqrt(sum(x*x for x in samples)/len(samples)))
