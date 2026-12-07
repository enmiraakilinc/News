// Panele girişi, kayıtları, engellemeleri, şifre değişimini ve sürüm listesini yönetir; her hatayı ekranda gösterir.
const $ = (selector) => document.querySelector(selector);
// Panel her açılışta (yeni sekme, tarayıcı yeniden açılışı) şifre ister:
// bu işaret yalnızca bu sekmenin oturum belleğinde durur.
const TAB_KEY = 'neural-admin-tab';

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
  if (response.status === 401 && !options.keepSession) throw new LoginRequired(data?.error?.message || 'Panele giriş yap.');
  if (!response.ok) throw new Error(data?.error?.message || `Sunucu hatası (${response.status}).`);
  return data || {};
}

function cell(value) {
  const td = document.createElement('td');
  td.textContent = value == null ? '' : String(value);
  return td;
}

// Telefonda tablo kart olur; her hücre başlığını data-label'dan yazar.
function labelRow(tr) {
  const headers = tr.closest('table')?.querySelectorAll('thead th') || [];
  [...tr.children].forEach((td, index) => {
    const label = headers[index]?.textContent?.trim();
    if (label) td.dataset.label = label;
  });
}

function button(text, onClick, className = '') {
  const element = document.createElement('button');
  element.type = 'button';
  element.textContent = text;
  if (className) element.className = className;
  element.addEventListener('click', () => run(async () => {
    element.disabled = true;
    try { await onClick(); } finally { element.disabled = false; }
  }));
  return element;
}

function showLogin(message, error = Boolean(message)) {
  sessionStorage.removeItem(TAB_KEY);
  $('#panel').hidden = true;
  $('#password-form').hidden = true;
  $('#login').hidden = false;
  showStatus(message || '', error);
  $('#password').focus();
}

function showPanel() {
  $('#login').hidden = true;
  $('#panel').hidden = false;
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
      action.append(button('Bu Sürümü Etkinleştir', async () => {
        if (!confirm(`${row.name} sürümü etkin sürüm yapılsın mı?`)) return;
        await api('/admin/api/rollback', {method: 'POST', body: JSON.stringify({name: row.name})});
        showStatus(`${row.name} etkinleştirildi.`);
        await loadReleases();
      }));
    }
    tr.append(cell(row.name), cell(row.code), sha, linkCell, action);
    labelRow(tr);
    body.append(tr);
  }
}

let bannedIds = new Set();

async function loadBans() {
  const body = $('#bans');
  body.replaceChildren();
  const data = await api('/admin/api/bans');
  const rows = data.rows || [];
  bannedIds = new Set(rows.map((row) => row.uid));
  $('#bans-empty').style.display = rows.length ? 'none' : 'block';
  for (const row of rows) {
    const tr = document.createElement('tr');
    const action = document.createElement('td');
    action.append(button('Engeli kaldır', async () => {
      if (!confirm(`${row.username || row.displayName || row.uid} hesabının engeli kaldırılsın mı?`)) return;
      await api('/admin/api/accounts/unban', {method: 'POST', body: JSON.stringify({uid: row.uid})});
      showStatus('Engel kaldırıldı.');
      await loadBans();
      await loadAccounts();
    }, 'secondary'));
    tr.append(cell(row.username || row.displayName || row.email || '(adı yok)'), cell(row.uid), cell(row.reason || '—'), cell(row.bannedAt), action);
    labelRow(tr);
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
    if (bannedIds.has(row.uid)) {
      const badge = document.createElement('span');
      badge.className = 'badge';
      badge.textContent = 'Engelli';
      action.append(badge, document.createElement('br'));
    } else {
      action.append(button('Engelle', async () => {
        const reason = prompt(`${row.username || row.uid} engellensin. Sebep (isteğe bağlı, en fazla 200 karakter):`, '');
        if (reason === null) return;
        if (!confirm(`${row.username || row.uid} hesabı engellensin mi? Uygulamaya giremez; verileri silinmez, engel sonra kaldırılabilir.`)) return;
        await api('/admin/api/accounts/ban', {method: 'POST', body: JSON.stringify({uid: row.uid, reason: reason.slice(0, 200)})});
        showStatus('Hesap engellendi.');
        await loadBans();
        await loadAccounts();
      }, 'secondary'));
    }
    action.append(button('Hesabı sil', async () => {
      if (prompt('Silmek için hesabın UID değerini yaz:', '') !== row.uid) return;
      if (!confirm(`${row.username || row.uid} hesabı ve hesabına bağlı kayıtlar kalıcı olarak silinsin mi?`)) return;
      await api('/admin/api/accounts/delete', {method: 'POST', body: JSON.stringify({uid: row.uid})});
      showStatus('Hesap silindi.');
      await loadAccounts();
    }, 'danger'));
    tr.append(action);
    labelRow(tr);
    body.append(tr);
  }
}

function statusLabel(status) {
  return {pending: 'Bekliyor', sent: 'Bekliyor (eski e-posta yolu)', error: 'Bekliyor (e-posta gönderilemedi)', completed: 'Tamamlandı', rejected: 'Reddedildi'}[status] || status;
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
      action.append(button('Onayla (şifre 000000)', async () => {
        await api('/admin/api/password-reset-approve', {method: 'POST', body: JSON.stringify({id: row.id})});
        showStatus(`${row.username || row.email || 'Hesap'}: şifre 000000 yapıldı. Kullanıcı girişte yeni şifresini belirleyecek.`);
        await loadPasswordResets();
      }, 'approve'));
      action.append(button('Reddet', async () => {
        if (!confirm('Bu şifre sıfırlama isteği reddedilsin mi? Şifre değişmez, kayıt "Reddedildi" olarak kalır.')) return;
        await api('/admin/api/password-reset-reject', {method: 'POST', body: JSON.stringify({id: row.id})});
        showStatus('İstek reddedildi.');
        await loadPasswordResets();
      }, 'secondary'));
    }
    // Kullanici sifresini hatirladiysa istek panelde gereksiz durmasin.
    action.append(button('Sil', async () => {
      if (!confirm('Bu istek panelden tamamen silinsin mi? Şifre değişmez.')) return;
      await api('/admin/api/password-reset-delete', {method: 'POST', body: JSON.stringify({id: row.id})});
      showStatus('İstek silindi.');
      await loadPasswordResets();
    }, 'danger'));
    tr.append(action);
    labelRow(tr);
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
  // Engel listesi hesap listesinden önce yüklenir (hesaplarda "Engelli" işareti için).
  // Bir bölüm hata verse bile diğerleri yüklenir.
  const bans = await Promise.allSettled([loadBans()]);
  const results = [...bans, ...await Promise.allSettled([loadPasswordResets(), loadAccounts(), loadReleases()])];
  const login = results.find((r) => r.status === 'rejected' && r.reason instanceof LoginRequired);
  if (login) return showLogin(login.reason.message);
  const failed = results.filter((r) => r.status === 'rejected').map((r) => r.reason?.message || 'Bilinmeyen hata');
  showStatus(failed.length ? 'Bazı bölümler yüklenemedi: ' + failed.join(' · ') : '', failed.length > 0);
}

function hidePasswordForm() {
  $('#password-form').reset();
  $('#password-form').hidden = true;
  $('#show-password').setAttribute('aria-expanded', 'false');
}

$('#login').addEventListener('submit', (event) => {
  event.preventDefault();
  run(async () => {
    await api('/admin/login', {method: 'POST', body: JSON.stringify({password: $('#password').value})});
    $('#password').value = '';
    sessionStorage.setItem(TAB_KEY, '1');
    showPanel();
    await loadAll();
  });
});
$('#logout').addEventListener('click', () => run(async () => {
  await api('/admin/logout', {method: 'POST'});
  showLogin('Çıkış yapıldı.', false);
}));
$('#refresh').addEventListener('click', () => run(loadAll));
$('#show-password').addEventListener('click', () => {
  const form = $('#password-form');
  form.hidden = !form.hidden;
  $('#show-password').setAttribute('aria-expanded', String(!form.hidden));
  if (!form.hidden) $('#current-password').focus();
});
$('#cancel-password').addEventListener('click', hidePasswordForm);
$('#password-form').addEventListener('submit', (event) => {
  event.preventDefault();
  run(async () => {
    const current = $('#current-password').value;
    const next = $('#new-password').value;
    if (next !== $('#new-password-again').value) { showStatus('Yeni şifreler aynı değil.', true); return; }
    if (next.length < 10) { showStatus('Yeni şifre en az 10 karakter olmalı.', true); return; }
    // 401 burada "mevcut şifre yanlış" demektir; panelden atmaz.
    await api('/admin/api/password', {method: 'POST', keepSession: true, body: JSON.stringify({current, next})});
    hidePasswordForm();
    showLogin('Şifre değişti. Bütün panel oturumları kapandı; yeni şifrenle giriş yap.', false);
  });
});

run(async () => {
  if (!sessionStorage.getItem(TAB_KEY)) {
    // Yeni açılış: kalan çerez olsa bile kapatılır ve şifre istenir.
    try { await api('/admin/logout', {method: 'POST'}); } catch { /* çevrimdışı: yine de giriş göster */ }
    showLogin('');
    return;
  }
  await api('/admin/api/session');
  showPanel();
  await loadAll();
});
