"""Sunucuya kurulum veya canlı doğrulama betiği. Dosya: deploy_bridge.py. Deploy reviewed server files and the mirror credential using encrypted SSH."""
from pathlib import Path
import argparse,base64,io,json,sys,tarfile
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tools.server.ssh_admin import execute
from tools.runtime_config import public_url
from urllib.parse import urlparse
parser=argparse.ArgumentParser()
parser.add_argument('--api-only',action='store_true')
parser.add_argument('--read-only-credential',type=Path)
args=parser.parse_args()
if not args.api_only and not args.read_only_credential:
    parser.error('Specify --api-only or the explicitly approved read-only credential file.')
if not args.api_only:
    identity=json.loads(args.read_only_credential.read_text(encoding='utf-8'))
    if identity.get('project_id')!='star-galeri' or identity.get('client_email')!='neural-pg-reader@star-galeri.iam.gserviceaccount.com':
        parser.error('Only the explicitly approved dedicated read-only identity is accepted.')
payload=io.BytesIO()
with tarfile.open(fileobj=payload,mode='w:gz') as archive:
    for relative in ('package.json','package-lock.json'):
        archive.add(ROOT/'server'/relative,arcname=relative)
    for path in (ROOT/'server/src').glob('*.mjs'):
        archive.add(path,arcname='src/'+path.name)
    archive.add(ROOT/'server/src/pages/news.json',arcname='src/pages/news.json')
options={
 'archive':base64.b64encode(payload.getvalue()).decode(),
 'credential':None if args.api_only else args.read_only_credential.read_text(encoding='utf-8'),
 # Eski dosyalar kuralları baştan yazar; hepsi sırayla çalışmazsa sonraki düzeltmeler silinir.
 'sql':[path.read_text(encoding='utf-8') for path in sorted((ROOT/'server/sql').glob('*.sql'))],
 'nginx':(ROOT/'server/deploy/nginx.conf').read_text(encoding='utf-8').replace('__NEURAL_HOST__',urlparse(public_url()).hostname or ''),
}
# The credential is transmitted on SSH stdin, never command arguments or logs.
execute((ROOT/'tools/server/deploy_remote.py').read_text(encoding='utf-8')+'\ndeploy('+repr(options)+')\n',timeout=1200)
