"""Run with python3 tests/dialogue.py after build.py."""
import http.server, json, subprocess, tempfile, threading, sys, tarfile, shutil
from pathlib import Path

root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root))
from scripts.dialogue import prepare, sense_archive, sense_name, verify_sense

class Handler(http.server.BaseHTTPRequestHandler):
    calls = 0
    def do_GET(self):
        assert self.path == '/v1/models' and self.headers.get('Authorization') == 'Bearer catalog-test'
        self.send_response(200); self.end_headers()
        self.wfile.write(json.dumps({'data':[{'id':'b','reasoning':{'thinks':False}},
            {'id':'a','reasoning':{'efforts':['low','xhigh'],'default':'low'}},{'id':'a'}]}).encode())
    def do_POST(self):
        assert self.client_address[0] == '127.0.0.1'
        if self.path != '/v1/chat/completions':
            data = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
            assert data['reasoning_effort'] == 'xhigh' and data['model'] == 'different'
            if self.path == '/limit/chat/completions':
                self.send_response(200); self.end_headers()
                self.wfile.write(b'{"choices":[{"message":{"content":""},"finish_reason":"length"}]}');return
            assert data['messages'][-1]['content'] == 'test'
            if self.path == '/bad/chat/completions': self.send_error(401); return
            if self.path == '/abort/chat/completions':
                self.send_response(200); self.end_headers()
                self.wfile.write(b'data: {"choices":[{"delta":{"content":"partial"}}]}\n\n');return
            assert self.path == '/plain/chat/completions' and not data['stream']
            self.send_response(200); self.end_headers()
            self.wfile.write(b'{"choices":[{"message":{"content":"plain"}}]}');return
        assert self.headers.get('Authorization') == 'Bearer integration-test'
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        assert set(body) == {'stream','model','messages','temperature','max_tokens'}
        assert body['messages'][-1]['role'] == 'user' and '开放时间' in body['messages'][-1]['content']
        Handler.calls += 1
        assert len(body['messages']) == 2 * Handler.calls
        self.send_response(200)
        self.send_header('Content-Type','text/event-stream')
        self.end_headers()
        for part in ('早上','九点开门。','下午五点关门。'):
            chunk = json.dumps({'choices':[{'delta':{'content':part}}]})
            self.wfile.write(('data: '+chunk+'\n\n').encode())
        self.wfile.write(b'data: [DONE]\n\n')

archive = sense_archive()  # Only for the five test WAVs.
with tempfile.TemporaryDirectory() as tmp, http.server.ThreadingHTTPServer(('127.0.0.1',0),Handler) as server:
    threading.Thread(target=server.serve_forever,daemon=True).start()
    contents = Path(tmp)/'Test.app/Contents'
    exe = contents/'MacOS/Test'
    exe.parent.mkdir(parents=True)
    resources = contents/'Resources'; resources.mkdir()
    flags = prepare(contents)
    for p in (root/'VoxCPM2.app/Contents/Resources').iterdir():
        if p.name == 'SenseVoiceSmall':
            shutil.copytree(p,resources/p.name)
        elif not (resources/p.name).exists(): (resources/p.name).symlink_to(p)
    verify_sense(resources/'SenseVoiceSmall')
    (contents/'Info.plist').write_bytes((root/'VoxCPM2.app/Contents/Info.plist').read_bytes())
    samples = Path(tmp)/sense_name/"test_wavs"
    with tarfile.open(archive) as z:
        z.extractall(tmp,members=[x for x in z if x.name.endswith('.wav')],filter='data')
    files = [p for p in (root/'src/macOS').glob('*.swift') if p.stem not in ['App','Content','Learn','Design','DialogueView']]
    subprocess.run(['swiftc','-target','arm64-apple-macos14.0','-D','DIALOGUE_TEST',*flags,*files,root/'tests/Dialogue.swift','-o',exe],check=True)
    subprocess.run([exe,samples,'http://127.0.0.1:%d/v1'%server.server_port],check=True,timeout=150)
    server.shutdown()
