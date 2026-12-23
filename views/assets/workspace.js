// Neko-Workspace – einklappbare Seitenleisten. Desktop: Zustand in localStorage; mobil: Overlay.
(function () {
  'use strict';
  var body = document.body;
  var mobile = window.matchMedia('(max-width: 991.98px)');
  var store = {
    get: function (k) { try { return window.localStorage.getItem(k); } catch (e) { return null; } },
    set: function (k, v) { try { window.localStorage.setItem(k, v); } catch (e) { /* privat */ } }
  };

  function button(side) { return document.getElementById('wk-toggle-' + side); }
  function exists(side) { return !!document.getElementById('wk-' + side); }

  function isOpen(side) {
    return mobile.matches ? body.classList.contains('wk-' + side + '-open')
                          : !body.classList.contains('wk-' + side + '-collapsed');
  }

  function sync(side) {
    var b = button(side);
    if (b) b.setAttribute('aria-expanded', isOpen(side) ? 'true' : 'false');
  }

  function set(side, open, persist) {
    if (!exists(side)) return;
    if (mobile.matches) {
      body.classList.toggle('wk-' + side + '-open', open);
      if (open) body.classList.remove('wk-' + (side === 'left' ? 'right' : 'left') + '-open');
    } else {
      body.classList.toggle('wk-' + side + '-collapsed', !open);
      if (persist) store.set('neko-workspace.' + side, open ? 'open' : 'collapsed');
    }
    sync(side);
  }

  function init(side) {
    if (!exists(side)) return;
    body.classList.remove('wk-' + side + '-open', 'wk-' + side + '-collapsed');
    if (mobile.matches) { sync(side); return; }
    // Seitenlayout ("zu Beginn eingeklappt") hat Vorrang vor der gespeicherten Vorliebe.
    var forced = body.getAttribute('data-' + side + '-default') === 'collapsed';
    var saved = store.get('neko-workspace.' + side);
    set(side, !(forced || saved === 'collapsed'), false);
  }

  ['left', 'right'].forEach(function (side) {
    init(side);
    var b = button(side);
    if (b) b.addEventListener('click', function () { set(side, !isOpen(side), true); });
  });

  var backdrop = document.getElementById('wk-backdrop');
  if (backdrop) backdrop.addEventListener('click', function () { set('left', false); set('right', false); });

  var onChange = function () { init('left'); init('right'); };
  if (mobile.addEventListener) mobile.addEventListener('change', onChange); else mobile.addListener(onChange);

  // Tastatur: [ = Navigation, ] = Seitenleiste, Esc schließt Overlays
  document.addEventListener('keydown', function (ev) {
    var t = ev.target, tag = t && t.tagName;
    if (ev.key === 'Escape' && mobile.matches) { set('left', false); set('right', false); return; }
    if (ev.ctrlKey || ev.metaKey || ev.altKey || t.isContentEditable || tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT') return;
    if (ev.key === '[') { set('left', !isOpen('left'), true); ev.preventDefault(); }
    if (ev.key === ']') { set('right', !isOpen('right'), true); ev.preventDefault(); }
  });

  // Dateiablage: Drag & Drop auf .wk-dropzone füllt das Dateifeld und sendet das Formular
  Array.prototype.forEach.call(document.querySelectorAll('.wk-dropzone'), function (zone) {
    var input = zone.querySelector('input[type=file]');
    if (!input) return;
    ['dragenter', 'dragover'].forEach(function (n) { zone.addEventListener(n, function (e) { e.preventDefault(); zone.classList.add('drag'); }); });
    ['dragleave', 'drop'].forEach(function (n) { zone.addEventListener(n, function (e) { e.preventDefault(); zone.classList.remove('drag'); }); });
    zone.addEventListener('drop', function (e) {
      if (e.dataTransfer && e.dataTransfer.files.length) { input.files = e.dataTransfer.files; zone.closest('form').submit(); }
    });
  });
})();

// ---------------------------------------------------------------------------
// Einbettungen: Mermaid, PDF (PDF.js), draw.io (diagrams.net). Bibliotheken werden nur bei Bedarf geladen.
(function () {
  'use strict';
  var CDN = {
    mermaid: 'https://cdn.jsdelivr.net/npm/mermaid@11.4.1/dist/mermaid.esm.min.mjs',
    pdf: 'https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.min.mjs',
    pdfWorker: 'https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.worker.min.mjs',
    drawioViewer: 'https://viewer.diagrams.net/js/viewer-static.min.js',
    drawioOrigin: 'https://embed.diagrams.net'
  };
  var en = document.documentElement.lang === 'en';
  var T = en
    ? { prev: 'Previous page', next: 'Next page', zoomIn: 'Zoom in', zoomOut: 'Zoom out', fit: 'Fit width', full: 'Full screen', dl: 'Download', err: 'Could not load the document', page: 'Page', notDrawio: 'Not a draw.io file', edit: 'Edit in draw.io', copied: 'Copied' }
    : { prev: 'Vorige Seite', next: 'Nächste Seite', zoomIn: 'Vergrößern', zoomOut: 'Verkleinern', fit: 'Seitenbreite', full: 'Vollbild', dl: 'Herunterladen', err: 'Dokument konnte nicht geladen werden', page: 'Seite', notDrawio: 'Keine draw.io-Datei', edit: 'In draw.io bearbeiten', copied: 'Kopiert' };
  var cache = {};
  function once(key, fn) { return cache[key] || (cache[key] = fn()); }
  function el(tag, attrs, text) {
    var e = document.createElement(tag);
    for (var k in attrs || {}) e.setAttribute(k, attrs[k]);
    if (text) e.textContent = text;
    return e;
  }
  function fail(box, msg) { box.textContent = ''; box.appendChild(el('div', { 'class': 'alert alert-danger m-0' }, msg)); }
  function fetchSame(url, kind) {
    return fetch(url, { credentials: 'same-origin' }).then(function (r) {
      if (!r.ok) throw new Error(r.status);
      return kind === 'text' ? r.text() : r.arrayBuffer();
    });
  }
  function loadScript(src) {
    return once(src, function () {
      return new Promise(function (ok, ko) { var s = el('script', { src: src }); s.onload = ok; s.onerror = ko; document.head.appendChild(s); });
    });
  }

  // ---- Mermaid ------------------------------------------------------------
  function mermaid(nodes) {
    once('mermaid', function () {
      return import(CDN.mermaid).then(function (m) {
        var dark = document.body.getAttribute('data-bs-theme') === 'dark';
        m.default.initialize({ startOnLoad: false, securityLevel: 'strict', theme: dark ? 'dark' : 'default' });
        return m.default;
      });
    }).then(function (m) { return m.run({ nodes: nodes }); })
      .catch(function (e) { nodes.forEach(function (n) { n.classList.add('wk-mermaid-error'); n.title = String(e && e.message || e); }); });
  }

  // ---- PDF ----------------------------------------------------------------
  function pdfjs() {
    return once('pdfjs', function () {
      return import(CDN.pdf).then(function (lib) {
        // Modul-Worker über eine Blob-URL (Worker von fremden Ursprüngen sind sonst nicht erlaubt)
        var blob = new Blob(['import "' + CDN.pdfWorker + '";'], { type: 'text/javascript' });
        lib.GlobalWorkerOptions.workerPort = new Worker(URL.createObjectURL(blob), { type: 'module' });
        return lib;
      });
    });
  }
  function pdfViewer(box) {
    var src = box.getAttribute('data-src');
    var bar = el('div', { 'class': 'wk-pdf-bar', role: 'toolbar', 'aria-label': 'PDF' });
    function btn(label, title) { var b = el('button', { type: 'button', 'class': 'btn btn-sm', title: title, 'aria-label': title }, label); bar.appendChild(b); return b; }
    var prev = btn('◀', T.prev), info = el('span', { 'class': 'wk-pdf-info', 'aria-live': 'polite' }), next;
    bar.appendChild(info); next = btn('▶', T.next);
    var zoomOut = btn('−', T.zoomOut), zoomIn = btn('+', T.zoomIn), fit = btn('↔', T.fit), full = btn('⛶', T.full);
    var dl = el('a', { 'class': 'btn btn-sm ms-auto', href: src, title: T.dl }, '⬇ ' + T.dl); bar.appendChild(dl);
    var stage = el('div', { 'class': 'wk-pdf-stage', tabindex: '0' }), canvas = el('canvas');
    stage.appendChild(canvas);
    box.textContent = ''; box.appendChild(bar); box.appendChild(stage);
    var doc, pageNo = 1, scale = 0, task = null;
    function render() {
      doc.getPage(pageNo).then(function (page) {
        var base = page.getViewport({ scale: 1 });
        if (!scale) scale = Math.max(0.5, (stage.clientWidth - 24) / base.width);
        var ratio = window.devicePixelRatio || 1, vp = page.getViewport({ scale: scale * ratio });
        canvas.width = vp.width; canvas.height = vp.height;
        canvas.style.width = (vp.width / ratio) + 'px'; canvas.style.height = (vp.height / ratio) + 'px';
        if (task) task.cancel();
        task = page.render({ canvasContext: canvas.getContext('2d'), viewport: vp });
        task.promise.catch(function () {});
        info.textContent = T.page + ' ' + pageNo + ' / ' + doc.numPages;
        prev.disabled = pageNo <= 1; next.disabled = pageNo >= doc.numPages;
      });
    }
    prev.onclick = function () { if (pageNo > 1) { pageNo--; render(); } };
    next.onclick = function () { if (pageNo < doc.numPages) { pageNo++; render(); } };
    zoomIn.onclick = function () { scale *= 1.2; render(); };
    zoomOut.onclick = function () { scale = Math.max(0.25, scale / 1.2); render(); };
    fit.onclick = function () { scale = 0; render(); };
    full.onclick = function () { if (box.requestFullscreen) box.requestFullscreen(); };
    document.addEventListener('fullscreenchange', function () { if (doc) { scale = 0; render(); } });
    stage.addEventListener('keydown', function (e) {
      if (e.key === 'ArrowRight' || e.key === 'PageDown') { next.onclick(); e.preventDefault(); }
      if (e.key === 'ArrowLeft' || e.key === 'PageUp') { prev.onclick(); e.preventDefault(); }
    });
    Promise.all([pdfjs(), fetchSame(src, 'bin')]).then(function (r) {
      return r[0].getDocument({ data: new Uint8Array(r[1]), isEvalSupported: false }).promise;
    }).then(function (d) { doc = d; render(); })
      .catch(function () { fail(box, T.err + ' (' + src + ')'); });
  }

  // ---- draw.io-Viewer -----------------------------------------------------
  function drawioViewer(box) {
    var src = box.getAttribute('data-src');
    Promise.all([fetchSame(src, 'text'), loadScript(CDN.drawioViewer)]).then(function (r) {
      var xml = r[0];
      if (xml.indexOf('<mxfile') < 0 && xml.indexOf('<mxGraphModel') < 0) return fail(box, T.notDrawio);
      var g = el('div', { 'class': 'mxgraph' });
      g.setAttribute('data-mxgraph', JSON.stringify({ xml: xml, toolbar: 'pages zoom layers lightbox', nav: true, resize: true, 'auto-fit': true, highlight: '#206bc4', lightbox: false }));
      box.textContent = '';
      box.appendChild(g);
      if (src.indexOf('/files/') === 0) {
        var a = el('a', { 'class': 'btn btn-sm mt-2', href: src + '/drawio' }, '✏️ ' + T.edit);
        box.appendChild(a);
      }
      window.GraphViewer.createViewerForElement(g);
    }).catch(function () { fail(box, T.err + ' (' + src + ')'); });
  }

  // ---- draw.io-Editor (embed.diagrams.net, Protokoll json) -----------------
  function drawioEditor(frame) {
    var status = document.getElementById('wk-drawio-status');
    var xmlP = fetchSame(frame.getAttribute('data-src'), 'text');
    function post(msg) { frame.contentWindow.postMessage(JSON.stringify(msg), CDN.drawioOrigin); }
    window.addEventListener('message', function (ev) {
      if (ev.origin !== CDN.drawioOrigin || ev.source !== frame.contentWindow || typeof ev.data !== 'string') return;
      var msg; try { msg = JSON.parse(ev.data); } catch (e) { return; }
      if (msg.event === 'init') xmlP.then(function (xml) { post({ action: 'load', xml: xml, autosave: 0, title: document.title }); });
      else if (msg.event === 'save') {
        var body = new URLSearchParams();
        body.set('csrf', frame.getAttribute('data-csrf'));
        body.set('xml', msg.xml);
        fetch(frame.getAttribute('data-save'), { method: 'POST', credentials: 'same-origin', body: body }).then(function (r) {
          if (!r.ok) throw new Error(r.status);
          post({ action: 'status', message: frame.getAttribute('data-saved'), modified: false });
          if (status) status.textContent = '✓ ' + frame.getAttribute('data-saved');
          if (msg.exit) window.location.href = frame.getAttribute('data-back');
        }).catch(function () {
          if (status) status.textContent = '⚠ ' + frame.getAttribute('data-error');
          post({ action: 'status', message: frame.getAttribute('data-error'), modified: true });
        });
      } else if (msg.event === 'exit') window.location.href = frame.getAttribute('data-back');
    });
  }

  // ---- Initialisierung (auch nach htmx-Austausch, z. B. Editor-Vorschau) ---
  function init(root) {
    var m = Array.prototype.slice.call(root.querySelectorAll('pre.mermaid:not([data-processed])'));
    if (m.length) mermaid(m);
    Array.prototype.forEach.call(root.querySelectorAll('.wk-pdf:not([data-ready])'), function (b) { b.setAttribute('data-ready', '1'); pdfViewer(b); });
    Array.prototype.forEach.call(root.querySelectorAll('.wk-drawio:not([data-ready])'), function (b) { b.setAttribute('data-ready', '1'); drawioViewer(b); });
    Array.prototype.forEach.call(root.querySelectorAll('.wk-copy:not([data-ready])'), function (b) {
      b.setAttribute('data-ready', '1');
      b.addEventListener('click', function () {
        var pre = b.closest('.col-lg-6').querySelector('.wk-src');
        if (navigator.clipboard) navigator.clipboard.writeText(pre.textContent).then(function () { b.textContent = '✓ ' + T.copied; });
      });
    });
  }
  init(document);
  var ed = document.getElementById('wk-drawio-editor');
  if (ed) drawioEditor(ed);
  document.body.addEventListener('htmx:afterSwap', function (e) { init(e.detail.target || document); });
})();
