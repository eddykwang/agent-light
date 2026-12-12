"""Check release resources before upload and after final extraction."""
from hashlib import sha256
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
for path in root.rglob('*'):
    if not path.is_file():
        continue
    if path.suffix.lower() in {'.p12', '.pfx', '.p8', '.pem', '.key', '.keychain', '.keychain-db'}:
        sys.exit(f"Unexpected signing material in app: {path.relative_to(root)}")
    data = path.read_bytes()
    if any(marker in data for marker in (
        b'-----BEGIN PRIVATE KEY-----', b'-----BEGIN ENCRYPTED PRIVATE KEY-----',
        b'-----BEGIN RSA PRIVATE KEY-----', b'-----BEGIN EC PRIVATE KEY-----',
        b'-----BEGIN OPENSSH PRIVATE KEY-----',
    )):
        sys.exit(f"Private key found in app: {path.relative_to(root)}")

firmware = root / 'Contents' / 'Resources' / 'MiniSignal'
try:
    manifest = json.loads((firmware / 'manifest.json').read_text())
    image = (firmware / 'mini-signal.uf2').read_bytes()
    if sha256(image).hexdigest() != manifest['sha256']:
        sys.exit('Bundled Mini Signal firmware checksum mismatch')
except (OSError, KeyError, TypeError, ValueError):
    sys.exit('Missing or invalid bundled Mini Signal firmware')
