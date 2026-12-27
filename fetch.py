from pathlib import Path
import subprocess as sp,json,hashlib,concurrent.futures
root=Path(__file__).resolve().parent
import sys
model=sys.argv[1] if len(sys.argv)>1 else 'VoxCPM2-bf16'
repo='mlx-community/'+model
out=root/'VoxCPM2.app/Contents/Resources'/model
out.mkdir(parents=True,exist_ok=True)
manifest=root/('model-files.json' if model=='VoxCPM2-bf16' else model+'.json')
if not manifest.exists():
    resp=sp.check_output(['curl','-fsSL','--retry','3','https://modelscope.cn/api/v1/models/'+repo+'/repo/files?Recursive=true'])
    files=json.loads(resp)['Data']['Files']
    manifest.write_text(json.dumps({x['Name']:[x['Size'],x['Sha256']] for x in files if not x['Name'].endswith('.wav') and not x['Name'].startswith('.')},indent=2))
def download(entry):
    name,(size,digest)=entry
    assert Path(name).name==name
    target=out/name
    temp=root/(model+'-'+name+'.part')
    if not target.exists():
        sp.run(['curl','-fsSL','-C','-','--retry','5','--speed-limit','1024','--speed-time','35','--connect-timeout','15','-o',temp,'https://modelscope.cn/models/'+repo+'/resolve/master/'+name],check=True)
        assert temp.stat().st_size==size,name
    with (target if target.exists() else temp).open('rb') as f:
        h=hashlib.sha256()
        for block in iter(lambda:f.read(4*1024*1024),b''):h.update(block)
        if h.hexdigest()!=digest:raise ValueError('SHA-256 mismatch: '+name)
    if not target.exists():temp.rename(target)
    print('Verified',name,size,flush=True)
with concurrent.futures.ThreadPoolExecutor(5) as pool:list(pool.map(download,json.loads(manifest.read_text()).items()))
