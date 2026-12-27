"""MLX DiT LoRA for the bundled VoxCPM2. No base weights are updated."""
import io,math
import numpy as np
import mlx.core as mx
import mlx.nn as nn
import mlx.optimizers as optim
from mlx.utils import tree_flatten

RANK=8
class LowRank(nn.Module):
    def __init__(self,base):
        super().__init__()
        self.base=base
        out_d,in_d=base.weight.shape
        self.a=mx.random.normal((RANK,in_d))*math.sqrt(1/in_d)
        self.b=mx.zeros((out_d,RANK))
    def __call__(self,x):
        return self.base(x)+((x.astype(mx.float32)@self.a.T)@self.b.T).astype(x.dtype)

def projections(model):
    for layer in model.feat_decoder.estimator.decoder.layers[-6:]:
        for name in ('q_proj','v_proj'):
            yield layer.self_attn,name

def apply(model,blob,strength):
    if not math.isfinite(strength) or not 0<=strength<=1.5: raise ValueError('无效的声线强度')
    with np.load(io.BytesIO(blob),allow_pickle=False) as values:
        for i,(attn,key) in enumerate(projections(model)):
            linear=getattr(attn,key)
            a,b=values[f'a{i}'],values[f'b{i}']
            out_d,in_d=linear.weight.shape
            if a.shape!=(RANK,in_d) or b.shape!=(out_d,RANK) or not (np.isfinite(a).all() and np.isfinite(b).all()):raise ValueError('LoRA 与此模型不兼容')
            w=linear.weight
            linear.weight=(w.astype(mx.float32)+strength*mx.array(b)@mx.array(a)).astype(w.dtype)
            mx.eval(linear.weight)

def conditioning(model,z,text):
    # Teacher-force real VAE patches and take the state *before* each target.
    ids=mx.array([model._tokenize(text)+[model.audio_start_token]],dtype=mx.int32)
    text_embed=model.base_lm.embed_tokens(ids)
    if model.args.lm_config.use_mup: text_embed*=model.args.lm_config.scale_emb
    z=z.astype(text_embed.dtype)
    features=model.enc_to_lm_proj(model.feat_encoder(z[None,:-1]))
    x=mx.concatenate([text_embed,features],axis=1)
    encoded,_=model.base_lm(x)
    cut=text_embed.shape[1]
    encoded=mx.concatenate([encoded[:,:cut],model.fsq_layer(encoded[:,cut:])],axis=1)
    feat=mx.concatenate([mx.zeros_like(text_embed),features],axis=1)
    residual,_=model.residual_lm(model.fusion_concat_proj(mx.concatenate([encoded,feat],axis=-1)))
    mu=mx.concatenate([model.lm_to_dit_proj(encoded),model.res_to_dit_proj(residual)],axis=-1)[0,cut-1:]
    prev=mx.concatenate([mx.zeros_like(z[:1]),z[:-1]])
    batch=(mu.astype(mx.float32),prev.transpose(0,2,1).astype(mx.float32),z.transpose(0,2,1).astype(mx.float32))
    mx.eval(*batch)
    return batch

def train(model,examples,rounds,say):
    if len(examples)<2: raise ValueError('训练至少需要两段有原文的录音')
    mx.random.seed(1729)
    rows=[]
    for i,(z,text) in enumerate(examples):
        if not text.strip(): raise ValueError('请先补齐训练原文')
        say(f'>> 计算训练特征 {i+1}/{len(examples)}')
        rows.append(conditioning(model,z,text))
        mx.clear_cache()
    dataset=[mx.concatenate(group,axis=0) for group in zip(*rows)]
    n=dataset[0].shape[0]
    if n<16:raise ValueError('有效录音过短')
    dit=model.feat_decoder.estimator
    dit.freeze()
    layers=[]
    for attn,key in projections(model):
        proj=LowRank(getattr(attn,key));setattr(attn,key,proj);layers.append(proj)
    trainable=tree_flatten(dit.trainable_parameters())
    assert len(trainable)==2*len(layers) and all(k.endswith(('.a','.b')) for k,_ in trainable)
    say(f'冻结基础模型 · 可训练参数 {sum(x.size for _,x in trainable):,} · {n} 帧')
    def batch(indices):
        mu,prev,real=(x[mx.array(indices.astype(np.int32))] for x in dataset)
        t=mx.random.uniform(low=0.02,high=0.98,shape=(len(indices),))
        noise=mx.random.normal(real.shape)
        target=noise-real
        xt=real+t[:,None,None]*target
        return xt,mu,t,prev,target
    def loss(d,x,mu,t,prev,target):
        velocity=d(x,mu,t,prev,mx.zeros_like(t))
        return mx.mean(mx.square(velocity-target))
    value_grad=nn.value_and_grad(dit,loss)
    rng=np.random.default_rng(1729)
    indices=rng.permutation(n)
    nv=max(3,min(128,n//10));valid=batch(indices[:nv]);ids=indices[nv:]
    mx.eval(*valid)
    initial=float(loss(dit,*valid).item());best=float('inf');saved=None
    optimizer=optim.AdamW(learning_rate=0.00015,weight_decay=0.01)
    bs=min(24,len(ids));steps=rounds*math.ceil(len(ids)/bs)
    step=0
    for epoch in range(rounds):
        rng.shuffle(ids)
        for j in range(0,len(ids),bs):
            step+=1
            value,grads=value_grad(dit,*batch(ids[j:j+bs]))
            grads,_=optim.clip_grad_norm(grads,1.0)
            optimizer.update(dit,grads)
            mx.eval(value,dit.trainable_parameters(),optimizer.state)
            if not math.isfinite(value.item()):raise ValueError('训练过程异常，未生成权重')
            if step==1 or step%5==0 or step==steps:say(f'>> LoRA 训练 {step}/{steps}')
        score=float(loss(dit,*valid).item())
        say(f'第 {epoch+1} 轮 · 留出帧损失 {score:.6f} · 初始 {initial:.6f}')
        if score<best:
            best=score
            saved={f'{k}{i}':np.array(getattr(l,k),dtype=np.float32) for i,l in enumerate(layers) for k in ('a','b')}
    if not saved or not any(np.any(v) for k,v in saved.items() if k.startswith('b')):raise ValueError('训练无有效更新')
    out=io.BytesIO();np.savez(out,**saved)
    return out.getvalue(),initial,best
