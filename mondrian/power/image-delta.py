#!/usr/bin/env python3
"""Build/apply a hash-checked block delta without external dependencies."""
import hashlib, json, os, pathlib, shutil, sys, zipfile

def sha(path):
    with open(path, 'rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()

def build(old, new, archive):
    records = []
    manifest = {'old_sha256': sha(old), 'new_sha256': sha(new), 'size': os.path.getsize(new)}
    with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        with open(old, 'rb') as a, open(new, 'rb') as b, z.open('chunks.bin', 'w') as changes:
            offset = 0
            while data := b.read(4096):
                if data != a.read(4096):
                    records.append([offset, len(data)])
                    changes.write(data)
                offset += len(data)
        manifest['records'] = records
        z.writestr('manifest.json', json.dumps(manifest))
    print(json.dumps({'changed_blocks': len(records), 'delta_bytes': os.path.getsize(archive), **{k:v for k,v in manifest.items() if k != 'records'}}))

def apply(old, archive, output):
    if pathlib.Path(old).resolve() == pathlib.Path(output).resolve():
        raise ValueError('Output must differ from baseline')
    temporary = str(output) + '.staging'
    with zipfile.ZipFile(archive) as z:
        manifest = json.loads(z.read('manifest.json'))
        if sha(old) != manifest['old_sha256']:
            raise ValueError('Baseline SHA256 mismatch')
        shutil.copyfile(old, temporary)
        try:
            with open(temporary, 'r+b') as f, z.open('chunks.bin') as changes:
                f.truncate(manifest['size'])
                for offset, length in manifest['records']:
                    if not (0 <= offset < manifest['size'] and 0 < length <= 4096 and offset + length <= manifest['size']):
                        raise ValueError('Invalid block')
                    data = changes.read(length)
                    if len(data) != length:
                        raise ValueError('Truncated delta')
                    f.seek(offset); f.write(data)
                if changes.read(1):
                    raise ValueError('Unexpected trailing data')
                f.flush(); os.fsync(f.fileno())
            if sha(temporary) != manifest['new_sha256']:
                raise ValueError('Candidate SHA256 mismatch')
            os.replace(temporary, output)
        finally:
            if os.path.exists(temporary): os.unlink(temporary)
    print('CANDIDATE_RECONSTRUCTED_SHA256=' + sha(output))

if __name__ == '__main__':
    {'build': build, 'apply': apply}[sys.argv[1]](*sys.argv[2:])
