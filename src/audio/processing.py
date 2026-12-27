"""In-memory speech preparation and alignment, local models only."""
import base64,math,re
from pathlib import Path
import numpy as np
from scipy import signal,ndimage
from mlx_audio.stt.utils import load_model
root=Path(__file__).resolve().parent

def waveform(clip,denoise=False):
    sr=int(clip['rate']); raw=np.frombuffer(base64.b64decode(clip['pcm'],validate=True),dtype='<f4')
    if not 8000<=sr<=384000 or not 2*sr<=len(raw)<=31*sr: raise ValueError('单段录音需为 2 至 30 秒')
    if not np.isfinite(raw).all():raise ValueError('录音数据异常')
    g=math.gcd(sr,16000)
    x=signal.resample_poly(raw-raw.mean(),16000//g,sr//g).astype('f')
    if denoise:
        # Reduce stationary noise with a smoothed Wiener mask; avoid deep spectral holes.
        x=signal.sosfiltfilt(signal.butter(2,65,'highpass',fs=16000,output='sos'),x)
        _,_,z=signal.stft(x,fs=16000,nperseg=512,noverlap=384)
        power=np.abs(z)**2
        quiet=np.mean(power,axis=0)
        noise=np.median(power[:,quiet<=np.percentile(quiet,12)],axis=1,keepdims=True)
        mask=ndimage.gaussian_filter(np.clip(1-1.4*noise/(power+1e-12),.32,1),(1,1.4))
        x=signal.istft(z*mask,fs=16000,nperseg=512,noverlap=384)[1][:len(x)].astype('f')
    return x

def aligner():return load_model(str(root/'Qwen3-ForcedAligner-0.6B-bf16'))

def align(model,x,text,language=None):
    if not text.strip():return []
    if not language:language='Chinese' if re.search(r'[\u3400-\u9fff]',text) else 'English'
    words=model.generate(audio=x,text=text,language=language).items
    return [dict(text=w.text,start=max(0,w.start_time),end=min(len(x)/16000,w.end_time)) for w in words if 0<=w.start_time<w.end_time and w.start_time<len(x)/16000]

def analyze(job,say):
    asr=None
    align_model=aligner()
    results=[]
    for i,clip in enumerate(job['clips']):
        say(f'>> 本地转录和对齐 {i+1}/{len(job["clips"])}')
        x=waveform(clip,job.get('denoise',False))
        text=clip.get('text','').strip()
        language=None
        if not text:
            if asr is None:asr=load_model(str(root/'Qwen3-ASR-0.6B-bf16'))
            output=asr.generate(audio=x,max_tokens=320,verbose=False)
            text=output.text.strip()
            language=output.language
        if isinstance(language,list):language=language[0] if language else None
        words=align(align_model,x,text,language)
        results.append(dict(text=text,words=words))
    return results
