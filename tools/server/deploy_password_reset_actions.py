"""Sunucuya kurulum betigi. Dosya: deploy_password_reset_actions.py.
1.18.9 sunucu parcasi: paneldeki sifre sifirlama isteklerine "Reddet" ve "Sil"
(server/src/admin_accounts.mjs, server/src/main.mjs, admin-panel/panel.js). SQL degisikligi yok.
Once veritabani ve eski dosyalar yedeklenir; servis ayaga kalkmazsa eski dosyalar geri konur."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tools.server.ssh_admin import execute

FILES={
 '/opt/neural/server/src/admin_accounts.mjs':'server/src/admin_accounts.mjs',
 '/opt/neural/server/src/main.mjs':'server/src/main.mjs',
 '/opt/neural/admin-panel/panel.js':'admin-panel/panel.js',
}
options={target:(ROOT/source).read_text(encoding='utf-8') for target,source in FILES.items()}
script='''import pathlib,subprocess,tempfile,json,time,hashlib
def deploy(options):
 def run(args,**kwargs):return subprocess.run(args,check=True,text=True,**kwargs)
 run(['sudo','-n','systemctl','start','neural-backup'])
 backup='/var/lib/neural-backups/password-reset-actions-before-'+time.strftime('%Y%m%d%H%M%S')
 run(['sudo','-n','install','-d','-m','700',backup])
 saved={}
 for target in options:
  copy=backup+'/'+target.strip('/').replace('/','__')
  run(['sudo','-n','cp','-p',target,copy]);saved[target]=copy
 with tempfile.TemporaryDirectory(prefix='neural_reset_') as temporary:
  folder=pathlib.Path(temporary);staged={}
  for i,(target,content) in enumerate(options.items()):
   path=folder/(str(i)+'_'+target.rsplit('/',1)[1]);path.write_text(content,encoding='utf-8')
   run(['node','--check',str(path)]);staged[target]=path
  for target,path in staged.items():run(['sudo','-n','install','-m','644',str(path),target])
 run(['sudo','-n','systemctl','restart','neural-api'])
 time.sleep(4)
 if subprocess.run(['sudo','-n','systemctl','is-active','--quiet','neural-api']).returncode!=0:
  for target,copy in saved.items():run(['sudo','-n','install','-m','644',copy,target])
  run(['sudo','-n','systemctl','restart','neural-api'])
  raise SystemExit('neural-api ayaga kalkmadi; eski dosyalar geri yuklendi: '+backup)
 hashes={t:hashlib.sha256(subprocess.run(['sudo','-n','cat',t],check=True,capture_output=True).stdout).hexdigest()[:16] for t in options}
 print(json.dumps({'deployed':True,'backup':backup,'hashes':hashes}))
'''
execute(script+'\ndeploy('+repr(options)+')\n',timeout=300)
