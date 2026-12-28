"""Offline VoxCPM2 worker. stdin: one JSON job. stdout: analysis/profile JSON, framed WAV variants, or legacy raw audio data."""
import base64, io, json, math, os, re, sys, wave
from pathlib import Path
os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', HF_HUB_DISABLE_TELEMETRY='1', TOKENIZERS_PARALLELISM='false')
model_dir = Path(__file__).resolve().parent/'VoxCPM2-bf16'

def say(text): print(text,file=sys.stderr,flush=True)

def parts(text,limit=120):
    for row in text.splitlines():
        row=row.strip()
        while len(row)>limit:
            ends=list(re.finditer(r'[。！？!?；;，、,]|\s',row[:limit]))
            end=ends[-1].end() if ends and ends[-1].end()>limit//3 else limit
            yield row[:end].strip(),False
            row=row[end:].strip()
        if row: yield row,True

def learn(model,job):
    target=model._encode_sample_rate
    x=processing.waveform(job,job.get('denoise',False))
    bounds=job.get('bounds')
    if bounds:
        a,b=bounds
        if 0<=a<b<=len(x)/target and b-a>0.8:
            x=x[max(0,int((a-.18)*target)):int((b+.18)*target)]
    peak=np.max(np.abs(x))
    if peak<0.002: raise ValueError('录音太轻，请靠近麦克风重录')
    frames=np.abs(x[:len(x)//320*320]).reshape(-1,320).max(axis=1)
    active=np.flatnonzero(frames>peak*0.035)
    if len(active)<40: raise ValueError('有效语音太短，请录制一段连续的讲话')
    if not bounds:x=x[max(0,int(active[0])-6)*320:(int(active[-1])+8)*320]
    x=x*(0.82/peak)
    # Align once so right-padded reference and left-padded continuation match.
    step=model.patch_size*model.audio_vae.chunk_size
    x=np.pad(x,(0,-len(x)%step))
    z=model.audio_vae.encode(mx.array(x)[None,None,:],target)
    z=z.reshape(-1,model.patch_size,model.feat_dim).astype(mx.float32)
    features=np.asarray(z,dtype='<f4')
    if not np.isfinite(features).all(): raise ValueError('特征异常，请换一段录音重试')
    say(f'特征提取完成 · {len(x)/target:.1f} 秒 · {len(features)} 组特征')
    return features.tobytes()

def synth(model,job,version="正在合成"):
    chunks=list(parts(job['text']))
    if not chunks: raise ValueError('请先输入文本')
    kwargs=dict(inference_timesteps=int(job.get('steps',10)),cfg_value=float(job.get('cfg',2)))
    say(f"采样 {kwargs['inference_timesteps']} 步 · CFG {kwargs['cfg_value']:.1f}")
    style=job.get('style','').strip()
    if style: kwargs['instruct']=style
    if job.get('features'):
        f=np.frombuffer(base64.b64decode(job['features'],validate=True),dtype='<f4').reshape(-1,model.patch_size,model.feat_dim)
        if not 1<=len(f)<=1024 or not np.isfinite(f).all(): raise ValueError('声线档案损坏，请重新学习')
        latent=mx.array(f)
        # This pinned MLX implementation accepts waveform inputs only. Reuse
        # pre-encoded, patch-aligned features for every reference/prompt call.
        model._encode_wav=lambda audio_input,**kw: audio_input
        kwargs['ref_audio']=latent
        transcript=job.get('transcript','').strip()
        if transcript:
            prompt=latent
            if job.get('prompt'):
                prompt=mx.array(np.frombuffer(base64.b64decode(job['prompt']),dtype='<f4').reshape(-1,model.patch_size,model.feat_dim))
            kwargs.update(prompt_audio=prompt,prompt_text=transcript)
        say('声线档案已载入 · '+('参考声线 + 原文续读' if transcript else '参考声线'))
    sr=model.sample_rate
    output=io.BytesIO()
    with wave.open(output,'wb') as wav:
        wav.setparams((1,2,sr,0,'NONE','not compressed'))
        for i,(text,paragraph) in enumerate(chunks):
            say(f'>> {version} · 第 {i+1}/{len(chunks)} 段')
            count=0
            for result in model.generate(text=text,**kwargs):
                samples=np.array(result.audio.astype(mx.float32),dtype=np.float32).ravel()
                if not np.isfinite(samples).all() or np.max(np.abs(samples))<0.0001: raise ValueError('未生成有效音频，请重试')
                samples/=max(1,float(np.max(np.abs(samples)))/0.98)
                wav.writeframes((samples*32767).astype('<i2').tobytes());count+=len(samples)
            if not count: raise ValueError('模型未返回音频')
            if paragraph and i+1<len(chunks): wav.writeframes(bytes(2*int(sr*job['pause'])))
        seconds=wav.getnframes()/sr
    say(f'合成完成 · {seconds:.2f} 秒 · {sr} Hz')
    return output.getbuffer()

def b64(value):return base64.b64encode(value).decode('ascii')
def encoded(obj):return json.dumps(obj,allow_nan=False).encode()

def profile(model,job):
    clips=job['clips']; mode=job['mode']; result={}
    if not clips:raise ValueError('没有可用录音')
    align_model=None
    rows=[]
    for i,c in enumerate(clips):
        say(f'>> 提取声线 {i+1}/{len(clips)}')
        c['denoise']=job['denoise']
        text=c['text'].strip()
        if text and not c.get('bounds'):
            if align_model is None:align_model=processing.aligner()
            words=processing.align(align_model,processing.waveform(c,c['denoise']),text)
            if words:c['bounds']=[words[0]['start'],words[-1]['end']]
        f=np.frombuffer(learn(model,c),dtype='<f4').reshape(-1,model.patch_size,model.feat_dim)
        rows.append((f,text))
    # The best clip is the continuation. Bound the reference prefix so that
    # arbitrarily long datasets are never fed into the context window.
    prompt=rows[0][0]
    refs=rows[:3]
    merged=np.concatenate([f[:max(1,240//len(refs))] for f,_ in refs])
    result.update(features=b64(merged.tobytes()),prompt=b64(prompt.tobytes()),transcript=rows[0][1],used=len(refs))
    if mode=='deep':
        weights,initial,best=adapter.train(model,[(mx.array(f),t) for f,t in rows],int(job['rounds']),say)
        result.update(adapter=b64(weights),initial=initial,best=best,used=len(rows))
    return encoded(result)

def conversation(job, response):
    # One model and one voice per session. stdout carries only framed PCM WAVs.
    from mlx_audio.tts.utils import load_model
    model = load_model(str(model_dir))
    if job.get('adapter'):
        adapter.apply(model, base64.b64decode(job['adapter']), 1.0)
    for line in sys.stdin.buffer:
        job['text'] = json.loads(line)
        audio = synth(model, job)
        response.write(len(audio).to_bytes(8, 'little'))
        response.write(audio)
        response.flush()
        del audio
        mx.clear_cache()


def run(job):
    if job.get('task')=='analyze':return encoded(processing.analyze(job,say))
    from mlx_audio.tts.utils import load_model
    model=load_model(str(model_dir))
    say(f'VoxCPM2 · {model.base_lm.embed_tokens.weight.dtype} · {model.sample_rate} Hz')
    if job.get('task')=='profile':return profile(model,job)
    if 'pcm' in job:return learn(model,job)
    if job.get('adapter') and job.get('strength',1)>0:
        adapter.apply(model,base64.b64decode(job['adapter']),job.get('strength',1));say('已加载个人 LoRA')
    if 'variants' not in job:return synth(model,job)
    output=io.BytesIO()
    for n in range(job['variants']):
        say(f">> 生成版本 {n+1}/{job['variants']}")
        audio=synth(model,job,f'版本 {n+1}/{job["variants"]}' if job["variants"]>1 else "正在合成")
        output.write(len(audio).to_bytes(8,'little'));output.write(audio)
    return output.getbuffer()

if __name__=='__main__':
    with os.fdopen(os.dup(1),'wb') as response:
        os.dup2(2,1)
        try:
            live = '--conversation' in sys.argv
            job=json.loads(sys.stdin.buffer.readline()) if live else json.load(sys.stdin)
            say('>> 正在加载本地模型')
            import numpy as np
            import mlx.core as mx
            sys.path.insert(0,str(model_dir.parent))
            import processing,adapter
            if live: conversation(job, response)
            else: response.write(run(job))
        except Exception as e:
            say('ERROR: '+str(e));raise
