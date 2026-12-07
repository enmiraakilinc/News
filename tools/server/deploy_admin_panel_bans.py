"""Sunucuya kurulum betigi. Dosya: deploy_admin_panel_bans.py.
1.18.7 sunucu parcasi: panel sifre degistirme ve her giriste sifre, hesap engelleme,
telefona uyumlu panel, "Uygulamaya gec" butonu ve 1 saatlik sohbet bildirim omru.
Once veritabani yedegi alinir, eski dosyalar yedeklenir, sonra neural-api yeniden baslatilir."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tools.server.ssh_admin import execute

SERVER_FILES=['main.mjs','admin_session.mjs','admin_accounts.mjs','services.mjs']
PANEL_FILES=['index.html','panel.css','panel.js','app-link.js']
options={
 'server':{name:(ROOT/'server/src'/name).read_text(encoding='utf-8') for name in SERVER_FILES},
 'panel':{name:(ROOT/'admin-panel'/name).read_text(encoding='utf-8') for name in PANEL_FILES},
 'sql':(ROOT/'server/sql/016_admin_panel_auth_and_bans.sql').read_text(encoding='utf-8'),
}
script='''import pathlib,subprocess,tempfile,json,time
def deploy(options):
 def run(args,**kwargs):return subprocess.run(args,check=True,text=True,**kwargs)
 run(['sudo','-n','systemctl','start','neural-backup'])
 backup='/var/lib/neural-backups/admin-panel-bans-before-'+time.strftime('%Y%m%d%H%M%S')
 run(['sudo','-n','install','-d','-m','700',backup,backup+'/src',backup+'/admin-panel'])
 with tempfile.TemporaryDirectory(prefix='neural_admin_') as temporary:
  folder=pathlib.Path(temporary)
  for name,content in options['server'].items():
   path=folder/name;path.write_text(content,encoding='utf-8');run(['node','--check',str(path)])
  (folder/'panel').mkdir()
  for name,content in options['panel'].items():(folder/'panel'/name).write_text(content,encoding='utf-8')
  run(['node','--check',str(folder/'panel'/'panel.js')])
  run(['sudo','-n','-u','postgres','psql','-Xq','-v','ON_ERROR_STOP=1','-d','neural_haber'],input='BEGIN;'+options['sql']+'COMMIT;')
  for name in options['server']:
   target='/opt/neural/server/src/'+name
   if subprocess.run(['sudo','-n','test','-f',target]).returncode==0:run(['sudo','-n','cp','-p',target,backup+'/src/'+name])
   run(['sudo','-n','install','-m','644',str(folder/name),target])
  for name in options['panel']:
   target='/opt/neural/admin-panel/'+name
   if subprocess.run(['sudo','-n','test','-f',target]).returncode==0:run(['sudo','-n','cp','-p',target,backup+'/admin-panel/'+name])
   run(['sudo','-n','install','-m','644',str(folder/'panel'/name),target])
 run(['sudo','-n','systemctl','restart','neural-api'])
 time.sleep(3)
 run(['sudo','-n','systemctl','is-active','neural-api'])
 print(json.dumps({'deployed':True,'backup':backup}))
'''
execute(script+'\ndeploy('+repr(options)+')\n',timeout=300)
