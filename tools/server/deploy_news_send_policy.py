"""Sunucuya kurulum betigi. Dosya: deploy_news_send_policy.py.
1.18.8 sunucu parcasi: "Haberlere gonder" yazma kurali (server/src/write_policy.mjs).
SQL degisikligi yok. Once veritabani ve eski dosya yedeklenir; servis ayaga kalkmazsa
eski dosya geri konur."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tools.server.ssh_admin import execute

options={'write_policy.mjs':(ROOT/'server/src/write_policy.mjs').read_text(encoding='utf-8')}
script='''import pathlib,subprocess,tempfile,json,time
def deploy(options):
 def run(args,**kwargs):return subprocess.run(args,check=True,text=True,**kwargs)
 run(['sudo','-n','systemctl','start','neural-backup'])
 backup='/var/lib/neural-backups/news-send-policy-before-'+time.strftime('%Y%m%d%H%M%S')
 run(['sudo','-n','install','-d','-m','700',backup])
 target='/opt/neural/server/src/write_policy.mjs'
 run(['sudo','-n','cp','-p',target,backup+'/write_policy.mjs'])
 with tempfile.TemporaryDirectory(prefix='neural_policy_') as temporary:
  path=pathlib.Path(temporary)/'write_policy.mjs'
  path.write_text(options['write_policy.mjs'],encoding='utf-8')
  run(['node','--check',str(path)])
  run(['sudo','-n','install','-m','644',str(path),target])
 run(['sudo','-n','systemctl','restart','neural-api'])
 time.sleep(4)
 if subprocess.run(['sudo','-n','systemctl','is-active','--quiet','neural-api']).returncode!=0:
  run(['sudo','-n','install','-m','644',backup+'/write_policy.mjs',target])
  run(['sudo','-n','systemctl','restart','neural-api'])
  raise SystemExit('neural-api ayaga kalkmadi; eski dosya geri yuklendi: '+backup)
 print(json.dumps({'deployed':True,'backup':backup}))
'''
execute(script+'\ndeploy('+repr(options)+')\n',timeout=300)
