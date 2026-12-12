"""Sunucuya kurulum betigi. Dosya: deploy_watch_tick_fix.py.
1.18.10 sunucu parcasi: canli akis (watch) tick hatasinda tanimsiz `request` yuzunden
API surecinin cokmesi duzeltildi (server/src/main.mjs). SQL degisikligi yok.
Sunucudaki dosya beklenen eski surumle ayni degilse hicbir sey degistirilmez.
Once yedek alinir; servis ayaga kalkmazsa eski dosya geri konur."""
from pathlib import Path
import hashlib, subprocess, sys
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tools.server.ssh_admin import execute

TARGET='/opt/neural/server/src/main.mjs'
BEFORE_COMMIT='ba587d8'
before=subprocess.run(['git','show',BEFORE_COMMIT+':server/src/main.mjs'],cwd=ROOT,check=True,capture_output=True).stdout
options={'target':TARGET,'content':(ROOT/'server/src/main.mjs').read_text(encoding='utf-8'),'expected':hashlib.sha256(before).hexdigest()}
script='''import pathlib,subprocess,tempfile,json,time,hashlib
def deploy(options):
 def run(args,**kwargs):return subprocess.run(args,check=True,text=True,**kwargs)
 target=options['target']
 current=hashlib.sha256(subprocess.run(['sudo','-n','cat',target],check=True,capture_output=True).stdout).hexdigest()
 new=hashlib.sha256(options['content'].encode('utf-8')).hexdigest()
 if current==new:
  print(json.dumps({'deployed':False,'reason':'already_current'}));return
 if current!=options['expected']:
  raise SystemExit('Sunucudaki main.mjs beklenen surum degil; hicbir sey degistirilmedi.')
 backup='/var/lib/neural-backups/watch-tick-fix-before-'+time.strftime('%Y%m%d%H%M%S')
 run(['sudo','-n','install','-d','-m','700',backup])
 copy=backup+'/'+target.strip('/').replace('/','__')
 run(['sudo','-n','cp','-p',target,copy])
 with tempfile.TemporaryDirectory(prefix='neural_watch_') as temporary:
  path=pathlib.Path(temporary)/'main.mjs';path.write_text(options['content'],encoding='utf-8')
  run(['node','--check',str(path)])
  run(['sudo','-n','install','-m','644',str(path),target])
 run(['sudo','-n','systemctl','restart','neural-api'])
 time.sleep(5)
 if subprocess.run(['sudo','-n','systemctl','is-active','--quiet','neural-api']).returncode!=0:
  run(['sudo','-n','install','-m','644',copy,target])
  run(['sudo','-n','systemctl','restart','neural-api'])
  raise SystemExit('neural-api ayaga kalkmadi; eski dosya geri yuklendi: '+backup)
 since=subprocess.run(['systemctl','show','neural-api','-p','ActiveEnterTimestamp','--value'],check=True,capture_output=True,text=True).stdout.strip()
 started=subprocess.run(['sudo','-n','journalctl','-u','neural-api','--since','-1min','--no-pager','-o','cat'],capture_output=True,text=True).stdout.count('api_started')
 print(json.dumps({'deployed':True,'backup':backup,'sha256':new[:16],'activeSince':since,'apiStartedLogged':started>0}))
'''
execute(script+'\ndeploy('+repr(options)+')\n',timeout=300)
