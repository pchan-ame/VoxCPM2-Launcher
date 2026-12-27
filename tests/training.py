import subprocess as sp,base64,json,io,wave,sys,array
from pathlib import Path
res=Path('VoxCPM2.app/Contents/Resources')
def run(**job):
    return sp.check_output([res/'runtime/bin/python','-IBu',res/'render.py'],input=json.dumps(job).encode())
with wave.open('assets/sample.wav') as w:
    data=array.array('h',w.readframes(w.getnframes()))
    pcm=array.array('f',(x/32768 for x in data))
    def clip(x):return dict(pcm=base64.b64encode(x).decode(),rate=w.getframerate())
    clips=[clip(pcm),clip(pcm[:int(4.5*48000)])]
if 'asr' in sys.argv:
    items=json.loads(run(task='analyze',clips=clips,denoise=True));print([(v['text'],len(v['words'])) for v in items]);assert len(items[0]['words'])>10
if 'train' in sys.argv:
    clips[0]['text']='清晨，第一缕阳光落在窗台上。今天，也从一个好故事开始吧。';clips[1]['text']='清晨，第一缕阳光落在窗台上。'
    result=json.loads(run(task='profile',mode='deep',rounds=4,clips=clips,denoise=False))
    print('loss',result['initial'],result['best'],len(result['adapter']),flush=True)
    audio=run(text='这是一段声音测试。',pause=.2,steps=7,cfg=2,variants=2,**result)
    n=int.from_bytes(audio[:8],'little');assert audio[8:12]==audio[16+n:20+n]==b'RIFF'
    print('two variants',n,len(audio)-n-16)
