// Kayıtları ve sürüm listesini sunucudan çekip düğmeleri bağlar.
async function loadReleases() {
  const body = document.querySelector('#releases');
  body.replaceChildren();
  const response = await fetch('/admin/api/releases');
  const data = await response.json();
  const active = (data.releases || []).find((row) => row.name === data.active);
  for (const row of data.releases || []) {
    const tr = document.createElement('tr');
    const name = document.createElement('td');
    name.textContent = row.name;
    const code = document.createElement('td');
    code.textContent = String(row.code);
    const sha = document.createElement('td');
    sha.className = 'sha';
    sha.textContent = row.sha256;
    const linkCell = document.createElement('td');
    const link = document.createElement('a');
    link.href = '/updates/apk?version=' + encodeURIComponent(row.name);
    link.textContent = 'İndir';
    linkCell.append(link);
    const action = document.createElement('td');
    if (row.name === data.active) action.textContent = data.rollback ? 'Geri alınan sürüm' : 'Aktif';
    else {
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = 'Bu Sürümü Etkinleştir';
      button.addEventListener('click', async () => {
        const result = await fetch('/admin/api/rollback', {
          method: 'POST',
          headers: {'content-type': 'application/json'},
          body: JSON.stringify({name: row.name}),
        });
        if (result.ok) loadReleases();
      });
      action.append(button);
    }
    tr.append(name, code, sha, linkCell, action);
    body.append(tr);
  }
}
async function loadLogs() {
  const body = document.querySelector('#accounts');
  const empty = document.querySelector('#accounts-empty');
  body.replaceChildren();
  const response = await fetch('/admin/api/logs');
  const data = await response.json();
  const rows = data.rows || [];
  empty.style.display = rows.length ? 'none' : 'block';
  for (const row of rows) {
    const tr = document.createElement('tr');
    for (const value of [row.username, row.uid, row.email, row.displayName, row.status, row.lastSeenAt]) {
      const td = document.createElement('td');
      td.textContent = value == null ? '' : String(value);
      tr.append(td);
    }
    const action = document.createElement('td');
    const remove = document.createElement('button');
    remove.type = 'button';
    remove.textContent = 'Hesabı sil';
    remove.addEventListener('click', async () => {
      if (prompt('Silmek için hesabın UID değerini yaz:', row.uid) !== row.uid) return;
      if (!confirm(`${row.username || row.uid} hesabı ve hesabına bağlı kayıtlar kalıcı olarak silinsin mi?`)) return;
      const result = await fetch('/admin/api/accounts/delete', {
        method: 'POST', headers: {'content-type': 'application/json'},
        body: JSON.stringify({uid: row.uid}),
      });
      if (result.ok) loadLogs();
      else alert('Hesap silinemedi. Sunucu yanıtını kontrol et.');
    });
    action.append(remove);
    tr.append(action);
    body.append(tr);
  }
}
async function loadPasswordResets() {
  const body = document.querySelector('#password-resets');
  const empty = document.querySelector('#resets-empty');
  body.replaceChildren();
  const response = await fetch('/admin/api/password-reset-logs');
  const data = await response.json();
  const rows = data.rows || [];
  empty.style.display = rows.length ? 'none' : 'block';
  for (const row of rows) {
    const tr = document.createElement('tr');
    for (const value of [row.requested_at, row.username || row.display_name || row.uid, row.email, row.status, row.detail]) {
      const td = document.createElement('td');
      td.textContent = value == null ? '' : String(value);
      tr.append(td);
    }
    const action = document.createElement('td');
    if (row.status === 'pending' && row.uid) {
      const approve = document.createElement('button');
      approve.type = 'button';
      approve.textContent = '000000 ver ve tamamla';
      approve.addEventListener('click', async () => {
        if (!confirm(`${row.username || row.uid} hesabının şifresi 000000 yapılsın mı? Kullanıcı girişte yeni şifre belirleyecek.`)) return;
        approve.disabled = true;
        const result = await fetch('/admin/api/password-reset-approve', {
          method: 'POST', headers: {'content-type': 'application/json'},
          body: JSON.stringify({id: row.id}),
        });
        if (result.ok) loadPasswordResets();
        else { approve.disabled = false; alert('Şifre sıfırlanamadı. Hesap veya sunucu durumunu kontrol et.'); }
      });
      action.append(approve);
    }
    tr.append(action);
    body.append(tr);
  }
}
document.querySelector('#refresh').addEventListener('click', () => { loadReleases(); loadLogs(); loadPasswordResets(); });
loadReleases();
loadLogs();
loadPasswordResets();
