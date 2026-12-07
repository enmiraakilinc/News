// "Uygulamaya geç" butonu: tarayıcıdan Android uygulamasını açmayı dener.
// Uygulama `neuralscope://open` bağlantısını dinler (AndroidManifest intent-filter).
// Android'de Chrome için intent:// adresi kullanılır; uygulama yoksa tarayıcı
// browser_fallback_url ile bu sayfaya #uygulama-acilamadi ekiyle döner ve bilgi gösterilir.
// Diğer tarayıcılarda sayfa 1,6 sn sonra hâlâ görünürse bilgi gösterilir; kullanıcı
// hiçbir durumda boş ekranda kalmaz. Masaüstü/iPhone'da açma denenmez, bilgi verilir.

export const APP_SCHEME = 'neuralscope';
export const APP_HOST = 'open';
export const APP_PACKAGE = 'com.melek.stargaleri';
export const RELEASES_URL = 'https://github.com/enmiraakilinc/News/releases/latest';
export const FAILED_HASH = '#uygulama-acilamadi';

export function platformOf(userAgent = '') {
  if (/Android/i.test(userAgent)) return 'android';
  if (/iPhone|iPad|iPod/i.test(userAgent)) return 'ios';
  return 'desktop';
}

/** Açma adresi; Android dışında null (açılacak uygulama yok). */
export function appOpenUrl(userAgent, currentUrl) {
  if (platformOf(userAgent) !== 'android') return null;
  const fallback = String(currentUrl).split('#')[0] + FAILED_HASH;
  return `intent://${APP_HOST}#Intent;scheme=${APP_SCHEME};package=${APP_PACKAGE};` +
    `S.browser_fallback_url=${encodeURIComponent(fallback)};end`;
}

export function unavailableMessage(platform) {
  if (platform === 'android') {
    return 'Uygulama açılamadı. Telefonda yüklü değilse veya eski bir sürümse en son sürümü yükle.';
  }
  return 'Uygulama yalnızca Android telefonda açılabilir. Bu sayfayı telefondan açıp tekrar dene.';
}

function showInfo(text) {
  const box = document.getElementById('app-link-info');
  if (!box) return;
  box.replaceChildren(document.createTextNode(text + ' '));
  const link = document.createElement('a');
  link.href = RELEASES_URL;
  link.target = '_blank';
  link.rel = 'noopener';
  link.textContent = 'Son sürüm';
  box.append(link);
  box.hidden = false;
}

export function attachAppButtons(doc = document, win = window) {
  // Yedek adres ayni sayfaya yalnizca # ekiyle doner; sayfa yeniden yuklenmez,
  // bu yuzden hem acilista hem hashchange'de bakilir.
  const checkFallback = () => {
    if (win.location.hash !== FAILED_HASH) return;
    showInfo(unavailableMessage('android'));
    win.history.replaceState(null, '', win.location.pathname + win.location.search);
  };
  checkFallback();
  win.addEventListener('hashchange', checkFallback);
  for (const button of doc.querySelectorAll('[data-open-app]')) {
    button.addEventListener('click', () => {
      const platform = platformOf(win.navigator.userAgent);
      const url = appOpenUrl(win.navigator.userAgent, win.location.href);
      if (!url) { showInfo(unavailableMessage(platform)); return; }
      let left = false;
      const onHide = () => { if (doc.visibilityState === 'hidden') left = true; };
      doc.addEventListener('visibilitychange', onHide);
      win.setTimeout(() => {
        doc.removeEventListener('visibilitychange', onHide);
        if (!left && doc.visibilityState === 'visible') showInfo(unavailableMessage('android'));
      }, 1600);
      win.location.href = url;
    });
  }
}

if (typeof document !== 'undefined') attachAppButtons();
