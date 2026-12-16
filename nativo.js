// EG Tiempo Real · puente con el teléfono cuando la app se ejecuta como app nativa (Android / iOS, Capacitor).
// En el navegador web este archivo no hace nada.
(function () {
  const C = window.Capacitor;
  if (!C || !C.isNativePlatform || !C.isNativePlatform()) { window.EGTR_NATIVE = null; return; }
  const P = C.Plugins, PLAT = C.getPlatform();   // 'android' | 'ios'
  const CFG = window.EGTR_CONFIG || {};
  document.documentElement.classList.add('nativa', 'nativa-' + PLAT);

  // ---------- GPS nativo (más preciso y con el diálogo de permiso del sistema) ----------
  const G = P.Geolocation;
  if (G && navigator.geolocation) {
    const watches = new Map(); let seq = 1;
    const perm = async () => {
      let st = await G.checkPermissions();
      if (st.location !== 'granted' && st.coarseLocation !== 'granted') st = await G.requestPermissions({ permissions: ['location', 'coarseLocation'] });
      return st.location === 'granted' || st.coarseLocation === 'granted';
    };
    const fail = (err, e) => err && err({ code: /denied|permission|disabled/i.test(String(e && e.message)) ? 1 : 2, message: String(e && e.message || e) });
    navigator.geolocation.watchPosition = function (ok, err, opt) {
      const id = seq++;
      (async () => {
        try {
          if (!(await perm())) return err && err({ code: 1, message: 'Permiso de ubicación denegado' });
          const cid = await G.watchPosition({ enableHighAccuracy: true, timeout: (opt && opt.timeout) || 20000, maximumAge: (opt && opt.maximumAge) || 10000 },
            (pos, e) => { if (e) fail(err, e); else if (pos) ok(pos); });
          if (watches.has(id)) watches.set(id, cid); else G.clearWatch({ id: cid });
        } catch (e) { fail(err, e); }
      })();
      watches.set(id, null); return id;
    };
    navigator.geolocation.clearWatch = function (id) { const cid = watches.get(id); watches.delete(id); if (cid) G.clearWatch({ id: cid }); };
    navigator.geolocation.getCurrentPosition = function (ok, err, opt) {
      (async () => {
        try {
          if (!(await perm())) return err && err({ code: 1, message: 'Permiso de ubicación denegado' });
          ok(await G.getCurrentPosition({ enableHighAccuracy: true, timeout: (opt && opt.timeout) || 20000, maximumAge: (opt && opt.maximumAge) || 10000 }));
        } catch (e) { fail(err, e); }
      })();
    };
  }

  // ---------- Vibración ----------
  if (P.Haptics) navigator.vibrate = p => {
    const ms = Array.isArray(p) ? p.filter((_, i) => i % 2 === 0).reduce((a, b) => a + b, 0) : (p | 0);
    if (ms > 0) P.Haptics.vibrate({ duration: Math.min(ms, 1000) }).catch(() => {});
    return true;
  };

  // ---------- Enlaces: WhatsApp, teléfono, SMS, Google Maps → app correspondiente; páginas propias → dentro de la app ----------
  const abrirFuera = url => (P.AppLauncher ? P.AppLauncher.openUrl({ url }) : Promise.reject()).catch(() => { window.open(url, '_system'); });
  document.addEventListener('click', e => {
    const a = e.target.closest && e.target.closest('a[href]'); if (!a) return;
    const href = a.getAttribute('href'); if (!href || href.startsWith('#') || href.startsWith('javascript:')) return;
    const u = new URL(href, location.href);
    if (u.origin === location.origin) { if (a.target === '_blank') { e.preventDefault(); location.href = u.href; } return; }
    e.preventDefault(); abrirFuera(u.href);
  }, true);
  window.open = (orig => function (url, target, feat) {
    try { const u = new URL(url, location.href); if (u.origin !== location.origin) { abrirFuera(u.href); return null; } } catch {}
    return orig.call(window, url, target, feat);
  })(window.open);

  // ---------- Botón «Atrás» de Android: cierra ventanas abiertas antes de salir ----------
  const vis = el => el && getComputedStyle(el).display !== 'none' && getComputedStyle(el).visibility !== 'hidden';
  if (P.App) P.App.addListener('backButton', ({ canGoBack }) => {
    const pop = document.querySelector('.leaflet-popup-close-button');
    if (pop) { pop.click(); return; }
    if (document.querySelector('.sheet.open')) { document.getElementById('veil').click(); if (document.querySelector('.sheet.open')) document.querySelectorAll('.sheet.open').forEach(s => s.classList.remove('open')), document.getElementById('veil').classList.remove('on'); return; }
    const auth = document.getElementById('auth');
    if (auth && auth.classList.contains('on')) { const x = document.getElementById('aClose'); if (vis(x)) { x.click(); return; } }
    const adj = document.getElementById('adj');
    if (adj && adj.classList.contains('on')) { document.getElementById('adjNo').click(); return; }
    if (canGoBack && !/index\.html$|\/$/.test(location.pathname)) { history.back(); return; }
    P.App.minimizeApp ? P.App.minimizeApp() : P.App.exitApp();
  });

  // ---------- Enlaces que abren la app: https://egtiemporeal.github.io/?rep=…  y  egtiemporeal://?aviso=… ----------
  const irA = url => {
    try {
      const u = new URL(url.replace(/^egtiemporeal:\/\/[^?]*/, 'https://app/'));
      const q = u.search || ''; const page = /datos\.html|privacidad\.html|acerca\.html/.exec(u.pathname);
      location.href = (page ? page[0] : 'index.html') + q;
    } catch {}
  };
  if (P.App) P.App.addListener('appUrlOpen', ({ url }) => irA(url));

  // ---------- Notificaciones push nativas (Firebase Cloud Messaging, Android) ----------
  const PN = P.PushNotifications;
  const ls = { get: k => { try { return localStorage.getItem(k); } catch { return null; } }, set: (k, v) => { try { v == null ? localStorage.removeItem(k) : localStorage.setItem(k, v); } catch {} } };
  let registro = null;
  if (PN && PLAT === 'android' && CFG.PUSH_NATIVO) {
    PN.addListener('registration', t => { ls.set('egtr_fcm', t.value); registro && registro('ok'); registro = null; });
    PN.addListener('registrationError', () => { registro && registro('error'); registro = null; });
    PN.addListener('pushNotificationActionPerformed', a => { const u = a && a.notification && a.notification.data && a.notification.data.url; if (u) irA(new URL(u, (CFG.APP_URL || 'https://app/')).href); });
    // Si ya estaban activadas, se renueva el registro (el identificador puede cambiar)
    if (ls.get('egtr_fcm') && ls.get('egtr_fcm_on') === '1') PN.register().catch(() => {});
  }
  const push = {
    soportado: !!(PN && PLAT === 'android' && CFG.PUSH_NATIVO),
    estado: () => ls.get('egtr_fcm_on') === '1' && ls.get('egtr_fcm') ? 'on' : 'off',
    endpoint: () => ls.get('egtr_fcm_on') === '1' && ls.get('egtr_fcm') ? 'fcm:' + ls.get('egtr_fcm') : null,
    async activar() {
      if (!push.soportado) return 'local';
      try {
        let p = await PN.checkPermissions();
        if (p.receive !== 'granted') p = await PN.requestPermissions();
        if (p.receive !== 'granted') return 'denied';
        try { await PN.createChannel({ id: 'avisos', name: 'Avisos de EG Tiempo Real', description: 'Sucesos cerca de sus lugares y avisos oficiales', importance: 5, visibility: 1, vibration: true }); } catch {}
        const r = await new Promise(res => { registro = res; setTimeout(() => { if (registro) { registro = null; res('error'); } }, 20000); PN.register().catch(() => res('error')); });
        if (r === 'ok') ls.set('egtr_fcm_on', '1');
        return r;
      } catch { return 'error'; }
    },
    async desactivar() { const ep = push.endpoint(); ls.set('egtr_fcm_on', null); try { await PN.unregister(); } catch {} return ep; }
  };

  window.EGTR_NATIVE = { plataforma: PLAT, push };

  // ---------- Barra de estado y pantalla de arranque ----------
  const listo = () => {
    try { P.StatusBar && P.StatusBar.setStyle({ style: 'DARK' }).catch(() => {}); P.StatusBar && P.StatusBar.setBackgroundColor({ color: '#24543a' }).catch(() => {}); } catch {}
    setTimeout(() => P.SplashScreen && P.SplashScreen.hide({ fadeOutDuration: 250 }).catch(() => {}), 300);
  };
  document.readyState === 'complete' ? listo() : window.addEventListener('load', listo);
  setTimeout(() => P.SplashScreen && P.SplashScreen.hide().catch(() => {}), 6000);   // por si alguna biblioteca tarda
})();
