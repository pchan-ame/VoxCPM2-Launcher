"""Identify the model and runtime files sealed by the full release signature."""
import hashlib
import plistlib


def fingerprint(contents, directories):
    sealed = plistlib.loads((contents / '_CodeSignature/CodeResources').read_bytes())['files2']
    shared = {}
    for name in directories:
        entries = {k: v for k, v in sealed.items() if k.startswith('Resources/' + name + '/')}
        if not entries:
            raise SystemExit(f'签名中缺少 {name}')
        shared.update(entries)
    return hashlib.sha256(plistlib.dumps(shared, fmt=plistlib.FMT_BINARY)).hexdigest()
