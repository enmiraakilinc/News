"""Botu bu Linux bilgisayara bağlar: ortak anahtar üretir, Cloudflare'e yazar, ajanı servis olarak açar."""
import json
import os
import secrets
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[1]
WORKER_URL = 'https://telegram-project-assistant.free-wakeup-worker.workers.dev'
SECRET_FILE = Path.home() / '.config/neural-bot/pc_secret'
SERVICE = Path.home() / '.config/systemd/user/neural-telegram-bot.service'


def main():
    # Anahtar ekrana basılmaz; yalnızca Cloudflare'e ve sahibinin okuyabildiği dosyaya yazılır.
    secret = secrets.token_urlsafe(48)
    subprocess.run(['npx', '--yes', 'wrangler@4', 'secret', 'put', 'PC_SECRET'], cwd=HERE,
                   input=secret, text=True, check=True)
    SECRET_FILE.parent.mkdir(parents=True, exist_ok=True)
    SECRET_FILE.touch(mode=0o600)
    SECRET_FILE.chmod(0o600)
    SECRET_FILE.write_text(secret)
    config = {'worker_url': WORKER_URL, 'secret_file': str(SECRET_FILE),
              'projects': {'uygulama': str(PROJECT)}, 'claude_projects': ['uygulama']}
    (HERE / 'pc-local.json').write_text(json.dumps(config, ensure_ascii=False, indent=1), encoding='utf-8')
    subprocess.run(['npx', '--yes', 'wrangler@4', 'deploy'], cwd=HERE, check=True)
    SERVICE.parent.mkdir(parents=True, exist_ok=True)
    SERVICE.write_text('[Unit]\nDescription=Neural Haber Telegram botu PC ajani\n[Service]\n'
                       f'Environment=PATH={os.environ["PATH"]}\n'
                       f'ExecStart={sys.executable} "{HERE / "pc_agent.py"}" --config "{HERE / "pc-local.json"}"\n'
                       'Restart=on-failure\nRestartSec=30\n[Install]\nWantedBy=default.target\n')
    subprocess.run(['systemctl', '--user', 'daemon-reload'], check=True)
    subprocess.run(['systemctl', '--user', 'enable', '--now', 'neural-telegram-bot'], check=True)
    print('Tamam. Telegram\'da /start, sonra /proje uygulama yaz.')


if __name__ == '__main__':
    main()
