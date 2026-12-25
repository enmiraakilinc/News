"""Cloudflare TURN anahtarlarını sunucunun ayar dosyasına yazar. Gizli değerler ekrana ve komut satırına düşmez."""
from getpass import getpass
from pathlib import Path
import re,sys
sys.path.insert(0,str(Path(__file__).resolve().parents[2]))
from tools.server.ssh_admin import execute

ACCOUNT='c654864e65ab5b813fdc7f37f9b1924a'
SECRETS=(('TURN_KEY_ID','TURN Token ID'),('TURN_KEY_API_TOKEN','TURN API Token'),
         ('CLOUDFLARE_ANALYTICS_TOKEN','Okuma anahtarı (neural-haber-turn-kullanim)'))

def main():
    values={'CLOUDFLARE_ACCOUNT_ID':ACCOUNT}
    for name,label in SECRETS:
        value=getpass(f'{label} yapıştır ve Enter: ').strip()
        if not re.fullmatch(r'[A-Za-z0-9_-]{20,200}',value):
            sys.exit(f'{label} eksik ya da hatalı görünüyor ({len(value)} karakter). Hiçbir şey değişmedi.')
        values[name]=value
    if len(set(values.values()))!=len(values):
        sys.exit('Aynı değer iki kez yapıştırılmış. Hiçbir şey değişmedi.')
    # Değerler yalnızca SSH'ın standart girdisiyle gider. tee var olan dosyanın sahibini ve iznini korur.
    execute(f'''import subprocess
def run(*a,**k): return subprocess.run(['sudo','-n',*a],check=True,capture_output=True,text=True,**k).stdout
values={values!r}
old=run('cat','/etc/neural-api.env')
keep=[l for l in old.splitlines() if l.split('=',1)[0].strip() not in values]
run('tee','/etc/neural-api.env',input='\\n'.join(keep+[k+'='+v for k,v in values.items()])+'\\n')
names=[l.split('=',1)[0] for l in run('cat','/etc/neural-api.env').splitlines() if '=' in l]
print('Yazildi. Ayar dosyasindaki adlar:',', '.join(names))
''')

if __name__=='__main__':
    main()
