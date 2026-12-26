"""Telegram botundan gelen kod isteğini bu bilgisayardaki Claude Code ile çalıştırır."""
import os
import shutil
import subprocess
import tempfile
import time

# Komut çalıştırma ve ağ araçları yok: istek telefondan gelir, yalnızca proje dosyaları düzenlenir.
TOOLS = 'Read,Edit,Write,Glob,Grep'
# Anahtar ve imza dosyaları okunmasın; cevap Telegram'a gidiyor.
DENIED = [f'{tool}({path})' for tool in ('Read', 'Edit') for path in
          ('./.env*', './private/**', '**/*.jks', '**/*.keystore', '**/key.properties',
           '**/*adminsdk*', '**/google-services.json', './.git/**')]


def run_claude(prompt, root, executable=None, heartbeat=lambda: None):
    exe = executable or shutil.which('claude')
    if not exe:
        raise RuntimeError('Bu bilgisayarda Claude Code bulunamadı.')
    # API anahtarı ve PC_SECRET alt sürece geçmez; bilgisayardaki abonelik oturumu kullanılır.
    allowed = {'PATH', 'HOME', 'USER', 'LANG', 'SYSTEMROOT', 'WINDIR', 'TEMP', 'TMP',
               'USERPROFILE', 'HOMEDRIVE', 'HOMEPATH', 'APPDATA', 'LOCALAPPDATA'}
    env = {k: v for k, v in os.environ.items() if k.upper() in allowed}
    instruction = ('Work only in the selected project. Preserve existing changes. '
                   'You cannot run commands, so say what still needs testing. '
                   'Do not read credentials. Reply concisely in Turkish. Request:\n' + prompt)
    with tempfile.TemporaryFile('w+b') as output:
        process = subprocess.Popen(
            [exe, '-p', '--safe-mode', '--strict-mcp-config', '--no-session-persistence',
             '--tools', TOOLS, '--permission-mode', 'acceptEdits', '--disallowedTools', *DENIED],
            stdin=subprocess.PIPE, stdout=output, stderr=subprocess.DEVNULL, cwd=str(root), env=env,
            creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        process.stdin.write(instruction.encode('utf-8'))
        process.stdin.close()
        deadline = time.monotonic() + 900
        try:
            while process.poll() is None:
                if time.monotonic() > deadline:
                    raise TimeoutError('Kod görevi 15 dakika sınırını aştı; değişiklikleri kontrol et.')
                time.sleep(5)
                heartbeat()
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=15)
        if process.returncode:
            raise RuntimeError('Claude görevi tamamlanamadı. Bilgisayarda oturumu ve kullanım sınırını kontrol et; otomatik tekrar çalıştırılmadı.')
        output.seek(0)
        text = output.read().decode('utf-8', 'replace').strip()
    return {'text': text[:3500] or 'Kod görevi tamamlandı; proje dosyalarını kontrol et.'}
