// Panele girişi, kayıtları ve sürüm listesini yönetir; her hatayı ekranda gösterir.
const $ = (selector) => document.querySelector(selector);

function showStatus(text, error = false) {
  const status = $('#status');
  status.textContent = text || '';
  status.className = error ? 'error' : '';
}

class LoginRequired extends Error {}

async function api(path, options = {}) {
  const response = await fetch(path, {
    credentials: 'same-origin',
    ...options,
    headers: {'x-neural-admin': '1', ...(options.body ? {'content-type': 'application/json'} : {}), ...(options.headers || {})},
  });
  let data = null;
  try { data = await response.json(); } catch { /* boş yanıt */ }
  if (response.status === 401) throw new LoginRequired(data?.error?.message || 'Panele giriş yap.');
  if (!response.ok) throw new Error(data?.error?.message || `Sunucu hatası (${response.status}).`);
  return data || {};
}

function cell(value) {
  const td = document.createElement('td');
  td.textContent = value == null ? '' : String(value);
  return td;
}

function showLogin(message) {
  $('#panel').hidden = true;
  $('#login').hidden = false;
  showStatus(message || '', Boolean(message));
  $('#password').focus();
}

async function loadReleases() {
  const body = $('#releases');
  body.replaceChildren();
  const data = await api('/admin/api/releases');
  for (const row of data.releases || []) {
    const tr = document.createElement('tr');
    const sha = cell(row.sha256);
    sha.className = 'sha';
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
      button.addEventListener('click', () => run(async () => {
        if (!confirm(`${row.name} sürümü etkin sürüm yapılsın mı?`)) return;
        await api('/admin/api/rollback', {method: 'POST', body: JSON.stringify({name: row.name})});
        showStatus(`${row.name} etkinleştirildi.`);
        await loadReleases();
      }));
      action.append(button);
    }
    tr.append(cell(row.name), cell(row.code), sha, linkCell, action);
    body.append(tr);
  }
}

async function loadAccounts() {
  const body = $('#accounts');
  body.replaceChildren();
  const data = await api('/admin/api/logs');
  const rows = data.rows || [];
  $('#accounts-empty').style.display = rows.length ? 'none' : 'block';
  for (const row of rows) {
    const tr = document.createElement('tr');
    for (const value of [row.username, row.uid, row.email, row.displayName, row.status, row.lastSeenAt]) tr.append(cell(value));
    const action = document.createElement('td');
    const remove = document.createElement('button');
    remove.type = 'button';
    remove.textContent = 'Hesabı sil';
    remove.addEventListener('click', () => run(async () => {
      if (prompt('Silmek için hesabın UID değerini yaz:', '') !== row.uid) return;
      if (!confirm(`${row.username || row.uid} hesabı ve hesabına bağlı kayıtlar kalıcı olarak silinsin mi?`)) return;
      await api('/admin/api/accounts/delete', {method: 'POST', body: JSON.stringify({uid: row.uid})});
      showStatus('Hesap silindi.');
      await loadAccounts();
    }));
    action.append(remove);
    tr.append(action);
    body.append(tr);
  }
}

function statusLabel(status) {
  return {pending: 'Bekliyor', sent: 'Bekliyor (eski e-posta yolu)', error: 'Bekliyor (e-posta gönderilemedi)', completed: 'Tamamlandı'}[status] || status;
}

async function loadPasswordResets() {
  const body = $('#password-resets');
  body.replaceChildren();
  const data = await api('/admin/api/password-reset-logs');
  const rows = data.rows || [];
  $('#resets-empty').style.display = rows.length ? 'none' : 'block';
  for (const row of rows) {
    const tr = document.createElement('tr');
    for (const value of [row.requested_at, row.username || row.display_name || row.uid || '(hesap e-postadan bulunur)', row.email, statusLabel(row.status), row.detail]) tr.append(cell(value));
    const action = document.createElement('td');
    if (row.actionable) {
      // Tek tikla onay: sifre 000000 olur, kullanici giriste yenisini belirler.
      const approve = document.createElement('button');
      approve.type = 'button';
      approve.className = 'approve';
      approve.textContent = 'Onayla (şifre 000000)';
      approve.addEventListener('click', () => run(async () => {
        approve.disabled = true;
        try {
          await api('/admin/api/password-reset-approve', {method: 'POST', body: JSON.stringify({id: row.id})});
          showStatus(`${row.username || row.email || 'Hesap'}: şifre 000000 yapıldı. Kullanıcı girişte yeni şifresini belirleyecek.`);
          await loadPasswordResets();
        } finally { approve.disabled = false; }
      }));
      action.append(approve);
    }
    tr.append(action);
    body.append(tr);
  }
}

async function run(task) {
  try {
    await task();
  } catch (error) {
    if (error instanceof LoginRequired) showLogin(error.message);
    else showStatus(error.message || 'İşlem tamamlanamadı.', true);
  }
}

async function loadAll() {
  // Bir bölüm hata verse bile diğerleri yüklenir.
  const results = await Promise.allSettled([loadPasswordResets(), loadAccounts(), loadReleases()]);
  const login = results.find((r) => r.status === 'rejected' && r.reason instanceof LoginRequired);
  if (login) return showLogin(login.reason.message);
  const failed = results.filter((r) => r.status === 'rejected').map((r) => r.reason?.message || 'Bilinmeyen hata');
  showStatus(failed.length ? 'Bazı bölümler yüklenemedi: ' + failed.join(' · ') : '', failed.length > 0);
}

$('#login').addEventListener('submit', (event) => {
  event.preventDefault();
  run(async () => {
    await api('/admin/login', {method: 'POST', body: JSON.stringify({password: $('#password').value})});
    $('#password').value = '';
    $('#login').hidden = true;
    $('#panel').hidden = false;
    await loadAll();
  });
});
$('#logout').addEventListener('click', () => run(async () => {
  await api('/admin/logout', {method: 'POST'});
  showLogin('Çıkış yapıldı.');
}));
$('#refresh').addEventListener('click', () => run(loadAll));

run(async () => {
  await api('/admin/api/session');
  $('#panel').hidden = false;
  await loadAll();
});
