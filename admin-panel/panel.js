// Panele girişi, kayıtları, engellemeleri, şifre değişimini ve sürüm listesini yönetir; her hatayı ekranda gösterir.
const $ = (selector) => document.querySelector(selector);
// Panel her açılışta (yeni sekme, tarayıcı yeniden açılışı) şifre ister:
// bu işaret yalnızca bu sekmenin oturum belleğinde durur.
const TAB_KEY = 'neural-admin-tab';

// Gizleme yalnızca görünüm içindir; her isteği sunucu ayrıca denetler.
let me = {founder: false, perms: []};
const may = (perm) => me.founder || me.perms.includes(perm);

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
  $('#message-confirm').close();
  $('#message-password').value = '';
  $('#login').hidden = false;
  showStatus(message || '', error);
  $('#code').focus();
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
    else if (may('founder')) {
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

// Kullanıcıdan gelen her metin yalnızca textContent ile yazılır.
function textElement(tag, text) {
  const element = document.createElement(tag);
  element.textContent = text;
  return element;
}

function messageList(messages) {
  if (!messages.length) return textElement('span', 'Mesaj yok.');
  const details = document.createElement('details');
  details.append(textElement('summary', `Son ${messages.length} mesaj`));
  for (const message of messages) details.append(textElement('p', `${message.sentAt || ''} · ${message.name}: ${message.text}`));
  return details;
}

function reportSummary(report) {
  const box = document.createElement('div');
  box.append(textElement('p', `${report.reportedAt} · ${report.reporter.name}: ${report.reason}`), messageList(report.messages));
  return box;
}

async function loadReports() {
  const body = $('#reports');
  body.replaceChildren();
  const data = await api('/admin/api/reports');
  const rows = data.rows || [];
  $('#reports-empty').style.display = rows.length ? 'none' : 'block';
  for (const row of rows) {
    const tr = document.createElement('tr');
    const messages = document.createElement('td');
    messages.append(messageList(row.messages));
    const action = document.createElement('td');
    // Grupta birden çok üye olabilir; her biri için ayrı düğme çıkar.
    for (const target of row.targets) {
      if (bannedIds.has(target.uid)) {
        const badge = textElement('span', `Engelli: ${target.name}`);
        badge.className = 'badge';
        action.append(badge);
        continue;
      }
      if (may('panel.bans.manage')) action.append(button(`Engelle: ${target.name}`, async () => {
        if (!confirm(`${target.name} hesabı engellensin mi? Uygulamaya giremez; verileri silinmez, engel sonra kaldırılabilir.`)) return;
        await api('/admin/api/accounts/ban', {method: 'POST', body: JSON.stringify({uid: target.uid, reason: `Şikâyet #${row.id}: ${row.reason.split(':')[0]}`.slice(0, 200)})});
        showStatus('Hesap engellendi.');
        await loadBans();
        await loadReports();
        await loadAccounts();
      }, 'danger'));
    }
    if (row.closedAt) action.append(textElement('span', ' Kapatıldı'));
    else if (may('panel.reports.manage')) {
      action.append(button('Kapat', async () => {
        await api('/admin/api/reports/close', {method: 'POST', body: JSON.stringify({id: row.id})});
        showStatus('Şikâyet kapatıldı.');
        await loadReports();
      }, 'secondary'));
    }
    tr.append(cell(row.reportedAt), cell(row.reporter.name), cell(row.targets.map((t) => t.name).join(', ')), cell(row.reason), messages, action);
    labelRow(tr);
    body.append(tr);
  }
}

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
    if (may('panel.bans.manage')) action.append(button('Engeli kaldır', async () => {
      if (!confirm(`${row.username || row.displayName || row.uid} hesabının engeli kaldırılsın mı?`)) return;
      await api('/admin/api/accounts/unban', {method: 'POST', body: JSON.stringify({uid: row.uid})});
      showStatus('Engel kaldırıldı.');
      await loadBans();
      await loadReports();
      await loadAccounts();
    }, 'secondary'));
    const reports = document.createElement('td');
    if (may('panel.reports.view')) reports.append(button('Mesajları göster', async () => {
      const found = (await api('/admin/api/reports?uid=' + encodeURIComponent(row.uid))).rows || [];
      reports.replaceChildren(...(found.length ? found.map(reportSummary) : [textElement('span', 'Saklanan şikâyet yok.')]));
    }, 'secondary'));
    tr.append(cell(row.username || row.displayName || row.email || '(adı yok)'), cell(row.uid), cell((row.reason || '—') + (row.until ? ` (askı bitişi: ${new Date(row.until).toLocaleString('tr-TR')})` : ' (kalıcı)')), cell(row.bannedAt), reports, action);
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
    } else if (may('panel.bans.manage')) {
      action.append(button('Engelle', async () => {
        const reason = prompt(`${row.username || row.uid} engellensin. Sebep (isteğe bağlı, yalnızca yönetim ekranında görünür, en fazla 200 karakter):`, '');
        if (reason === null) return;
        if (!confirm(`${row.username || row.uid} hesabı engellensin mi? Uygulamaya giremez; verileri silinmez, engel sonra kaldırılabilir.`)) return;
        await api('/admin/api/accounts/ban', {method: 'POST', body: JSON.stringify({uid: row.uid, reason: reason.slice(0, 200)})});
        showStatus('Hesap engellendi.');
        await loadBans();
        await loadReports();
        await loadAccounts();
      }, 'secondary'));
    }
    if (may('founder')) action.append(button('Hesabı sil', async () => {
      if (prompt('Silmek için hesabın UID değerini yaz:', '') !== row.uid) return;
      if (!confirm(`${row.username || row.uid} hesabı ve hesabına bağlı kayıtlar kalıcı olarak silinsin mi?`)) return;
      await api('/admin/api/accounts/delete', {method: 'POST', body: JSON.stringify({uid: row.uid})});
      showStatus('Hesap silindi.');
      await loadReports();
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
      // Geçici şifre yalnızca bir kez gösterilir ve 30 dakika geçerlidir.
      if (may('founder')) action.append(button('Onayla (geçici şifre üret)', async () => {
        const data = await api('/admin/api/password-reset-approve', {method: 'POST', body: JSON.stringify({id: row.id})});
        prompt(`${row.username || row.email || 'Hesap'} için geçici şifre (30 dakika geçerli, tekrar gösterilmez). Kimliğinden emin olduğun bir yoldan ilet:`, data.temporaryPassword);
        showStatus('Geçici şifre üretildi. Kullanıcı girişte yeni şifresini belirleyecek.');
        await loadPasswordResets();
      }, 'approve'));
      if (may('panel.resets.manage')) action.append(button('Reddet', async () => {
        if (!confirm('Bu şifre sıfırlama isteği reddedilsin mi? Şifre değişmez, kayıt "Reddedildi" olarak kalır.')) return;
        await api('/admin/api/password-reset-reject', {method: 'POST', body: JSON.stringify({id: row.id})});
        showStatus('İstek reddedildi.');
        await loadPasswordResets();
      }, 'secondary'));
    }
    // Kullanici sifresini hatirladiysa istek panelde gereksiz durmasin.
    if (may('panel.resets.manage')) action.append(button('Sil', async () => {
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

// Güncelleme mesajı. Hiçbir şey kendiliğinden gönderilmez.
let releaseList = [];
let textEdited = false;
let batchId = null; // Aynı metin yeniden gönderilirse sunucu ikinci kez yazmaz.
let pending = null; // Onay penceresinde gösterilen gönderim.

function mergeNotes(releases) {
  if (releases.length === 1) return releases[0].notes;
  return releases.filter((r) => r.notes).map((r) => `Sürüm ${r.name}\n${r.notes}`).join('\n\n');
}

function checkbox(value, text, checked) {
  const label = document.createElement('label');
  const input = document.createElement('input');
  input.type = 'checkbox';
  input.value = value;
  input.checked = checked;
  label.append(input, textElement('span', text));
  return label;
}

const checkedValues = (selector) => [...document.querySelectorAll(selector + ' input:checked')].map((input) => input.value);

async function loadMessage() {
  const data = await api('/admin/api/message');
  const first = !releaseList.length;
  releaseList = data.releases || [];
  const versions = new Set(first ? releaseList.slice(0, 1).map((r) => r.name) : checkedValues('#message-releases'));
  const people = new Set(checkedValues('#message-recipients'));
  $('#message-releases').replaceChildren(...releaseList.map((r) => checkbox(r.name, r.notes ? r.name : `${r.name} (not yok)`, versions.has(r.name))));
  $('#message-recipients').replaceChildren(...(data.recipients?.length
    ? data.recipients.map((p) => checkbox(p.chatId, p.name, people.has(p.chatId)))
    : [textElement('span', 'Birebir sohbet yok.')]));
  // Yenileme, elle yazılan metnin üstüne yazmaz.
  if (!textEdited) $('#message-text').value = mergeNotes(releaseList.filter((r) => versions.has(r.name)));
}

$('#message-releases').addEventListener('change', (event) => {
  if (textEdited && !confirm('Elle yaptığın değişiklikler silinip seçili sürümlerin notları yazılsın mı?')) {
    event.target.checked = !event.target.checked;
    return;
  }
  const versions = new Set(checkedValues('#message-releases'));
  $('#message-text').value = mergeNotes(releaseList.filter((r) => versions.has(r.name)));
  textEdited = false;
  batchId = null;
});
$('#message-text').addEventListener('input', () => { textEdited = true; batchId = null; });
$('#message-new').addEventListener('click', () => {
  if (textEdited && !confirm('Yazdığın metin silinsin mi?')) return;
  for (const input of document.querySelectorAll('#message-releases input')) input.checked = false;
  $('#message-text').value = '';
  textEdited = true;
  batchId = null;
  $('#message-text').focus();
});
$('#message-form').addEventListener('submit', (event) => {
  event.preventDefault();
  const chatIds = checkedValues('#message-recipients');
  const text = $('#message-text').value.trim();
  if (!chatIds.length || !text) { showStatus('En az bir alıcı seç ve mesajı yaz.', true); return; }
  batchId ??= crypto.randomUUID();
  pending = {batchId, chatIds, text};
  const names = [...document.querySelectorAll('#message-recipients input:checked')].map((input) => input.parentElement.textContent);
  $('#message-confirm-recipients').textContent = `${names.length} alıcı: ${names.join(', ')}`;
  $('#message-confirm-text').textContent = text;
  $('#message-confirm').showModal();
});
$('#message-cancel').addEventListener('click', () => $('#message-confirm').close());
$('#message-send').addEventListener('click', () => run(async () => {
  const request = pending;
  pending = null;
  $('#message-confirm').close();
  if (!request) return;
  const password = $('#message-password').value;
  $('#message-password').value = '';
  $('#message-results').replaceChildren();
  showStatus('Gönderiliyor...');
  const data = await api('/admin/api/message/send', {method: 'POST', body: JSON.stringify({...request, password})});
  const labels = {sent: 'Gönderildi', duplicate: 'Zaten gönderilmişti, yinelenmedi', failed: 'Gönderilemedi'};
  $('#message-results').replaceChildren(...data.results.map((r) => textElement('li', `${r.name}: ${labels[r.status]}${r.message ? ' (' + r.message + ')' : ''}`)));
  const failed = data.results.some((r) => r.status === 'failed');
  showStatus(failed ? 'Bazı alıcılara gönderilemedi; ayrıntı Güncelleme mesajı bölümünde.' : 'Gönderim tamamlandı.', failed);
}));

async function run(task) {
  try {
    await task();
  } catch (error) {
    if (error instanceof LoginRequired) showLogin(error.message);
    else showStatus(error.message || 'İşlem tamamlanamadı.', true);
  }
}

async function loadAll() {
  me = await api('/admin/api/session');
  for (const element of document.querySelectorAll('[data-need]')) element.hidden = !may(element.dataset.need);
  // Engel listesi hesap listesinden önce yüklenir (hesaplarda "Engelli" işareti için).
  // Bir bölüm hata verse bile diğerleri yüklenir.
  const allowed = (list) => list.filter(([perm]) => may(perm)).map(([, load]) => load());
  const bans = await Promise.allSettled(allowed([['panel.bans.view', loadBans]]));
  const results = [...bans, ...await Promise.allSettled(allowed([['panel.reports.view', loadReports], ['panel.resets.view', loadPasswordResets],
    ['panel.accounts.view', loadAccounts], ['panel.releases.view', loadReleases], ['founder', loadMessage]]))];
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

function signIn(form, input, path, key) {
  $(form).addEventListener('submit', (event) => {
    event.preventDefault();
    run(async () => {
      await api(path, {method: 'POST', body: JSON.stringify({[key]: $(input).value})});
      $(input).value = '';
      sessionStorage.setItem(TAB_KEY, '1');
      showPanel();
      await loadAll();
    });
  });
}
signIn('#code-form', '#code', '/admin/code', 'code');
signIn('#password-login', '#password', '/admin/login', 'password');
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
  // Uygulamadan gelen tek kullanımlık bilet; adres çubuğunda ve geçmişte bırakılmaz.
  const ticket = new URLSearchParams(location.hash.slice(1)).get('giris');
  if (ticket) {
    history.replaceState(null, '', location.pathname);
    try {
      await api('/admin/ticket', {method: 'POST', body: JSON.stringify({ticket})});
    } catch (error) {
      showLogin(error.message);
      return;
    }
    sessionStorage.setItem(TAB_KEY, '1');
  }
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
