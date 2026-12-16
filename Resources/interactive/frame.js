(() => {
  'use strict';
  document.addEventListener('contextmenu', event => event.preventDefault());
  let started = false, paused = false, theme = 'dark', language = 'en', lastHeight = 0, nextPausedRAF = 1;
  const themeListeners = new Set(), pausedRAF = new Map();
  const rawRAF = window.requestAnimationFrame.bind(window), rawCAF = window.cancelAnimationFrame.bind(window);
  const showError = message => {
    let box = document.getElementById('acdian-error');
    if (!box) { box = document.createElement('pre'); box.id = 'acdian-error'; document.body.append(box); }
    box.textContent += (box.textContent ? '\n' : '') + message;
  };
  window.addEventListener('error', event => {
    if (event.message === 'Script error.' || /ResizeObserver loop/.test(event.message)) return;
    showError(event.message + (event.lineno ? ` (line ${event.lineno})` : ''));
  });
  window.addEventListener('unhandledrejection', event => showError(String(event.reason?.message || event.reason)));
  const report = error => showError(error instanceof Error ? `${error.name}: ${error.message}${error.line ? ` (line ${error.line})` : ''}` : String(error));
  const guarded = new WeakMap();
  const guard = callback => {
    if (typeof callback !== 'function') return callback;
    if (!guarded.has(callback)) guarded.set(callback, function (...args) { try { return callback.apply(this, args); } catch (error) { report(error); } });
    return guarded.get(callback);
  };
  for (const name of ['setTimeout', 'queueMicrotask']) {
    const original = window[name];
    window[name] = function (callback, ...rest) { return original.call(window, guard(callback), ...rest); };
  }
  const rawSetInterval = window.setInterval.bind(window);
  window.setInterval = function (callback, ...rest) {
    const wrapped = guard(callback);
    return rawSetInterval((...args) => { if (!paused && typeof wrapped === 'function') wrapped(...args); }, ...rest);
  };
  window.requestAnimationFrame = function (callback) {
    const wrapped = guard(callback);
    if (paused) {
      const id = -nextPausedRAF++;
      pausedRAF.set(id, wrapped);
      return id;
    }
    return rawRAF(wrapped);
  };
  window.cancelAnimationFrame = function (id) {
    if (pausedRAF.has(id)) { pausedRAF.delete(id); return; }
    rawCAF(id);
  };
  function setPaused(value) {
    const next = !!value;
    if (next === paused) return;
    paused = next;
    if (!paused && pausedRAF.size) {
      const queued = [...pausedRAF.values()];
      pausedRAF.clear();
      for (const callback of queued) rawRAF(callback);
    }
  }
  const addListener = EventTarget.prototype.addEventListener, removeListener = EventTarget.prototype.removeEventListener;
  EventTarget.prototype.addEventListener = function (type, listener, options) { return addListener.call(this, type, guard(listener), options); };
  EventTarget.prototype.removeEventListener = function (type, listener, options) { return removeListener.call(this, type, guarded.get(listener) || listener, options); };
  for (const proto of [HTMLElement.prototype, SVGElement.prototype, Document.prototype, Window.prototype]) {
    for (const name of Object.getOwnPropertyNames(proto).filter(name => name.startsWith('on'))) {
      const descriptor = Object.getOwnPropertyDescriptor(proto, name);
      if (!descriptor?.set || !descriptor.configurable) continue;
      Object.defineProperty(proto, name, { ...descriptor, set(value) { descriptor.set.call(this, guard(value)); } });
    }
  }
  for (const name of ['ResizeObserver', 'MutationObserver', 'IntersectionObserver']) {
    const Original = window[name];
    if (Original) window[name] = class extends Original { constructor(callback, options) { super(guard(callback), options); } };
  }
  function applyTheme(value) {
    theme = value === 'light' ? 'light' : 'dark';
    document.documentElement.dataset.theme = theme;
    themeListeners.forEach(listener => { try { listener(theme); } catch (error) { showError(error.message); } });
    window.dispatchEvent(new CustomEvent('acdian:theme', { detail: { theme } }));
  }
  window.acdian = Object.freeze({
    get theme() { return theme; },
    get language() { return language; },
    color: name => getComputedStyle(document.documentElement).getPropertyValue('--acd-' + name).trim(),
    onTheme(listener) { themeListeners.add(listener); return () => themeListeners.delete(listener); }
  });
  function reportSize() {
    if (!document.body) return;
    const height = Math.ceil(document.body.scrollHeight);
    if (height !== lastHeight) { lastHeight = height; parent.postMessage({ type: 'acdian-interactive:size', height }, '*'); }
  }
  async function run(source) {
    const parsed = new DOMParser().parseFromString(String(source), 'text/html');
    for (const node of [...parsed.head.childNodes]) document.head.append(document.adoptNode(node));
    for (const node of [...parsed.body.childNodes]) document.body.append(document.adoptNode(node));
    let sizeTimer = 0;
    const schedule = () => {
      if (paused || sizeTimer) return;
      sizeTimer = setTimeout(() => { sizeTimer = 0; if (!paused) reportSize(); }, 120);
    };
    if (typeof ResizeObserver === 'function') {
      new ResizeObserver(schedule).observe(document.body);
    }
    window.addEventListener('load', schedule); document.fonts?.ready.then(schedule);
    for (const old of [...document.querySelectorAll('script')]) {
      if (old.src && /\/frame\.js$/.test(old.src)) continue;
      const script = document.createElement('script');
      for (const { name, value } of old.attributes) script.setAttribute(name, value);
      if (old.src && !script.hasAttribute('crossorigin')) script.crossOrigin = 'anonymous';
      if (old.src) {
        await new Promise(resolve => {
          script.onload = resolve;
          script.onerror = () => { showError('Could not load ' + old.getAttribute('src')); resolve(); };
          old.replaceWith(script);
        });
      } else if (!old.type || /^(?:text|application)\/(?:javascript|ecmascript)$/i.test(old.type)) {
        old.remove();
        try { (0, eval)(old.textContent); } catch (error) { report(error); }
      } else { script.textContent = old.textContent; old.replaceWith(script); }
    }
    window.dispatchEvent(new Event('acdian:ready'));
    reportSize();
  }
  window.addEventListener('message', event => {
    if (event.source !== parent || !event.data || typeof event.data !== 'object') return;
    if (event.data.type === 'acdian-interactive:theme') applyTheme(event.data.theme);
    if (event.data.type === 'acdian-interactive:pause') { setPaused(event.data.paused); if (!paused) reportSize(); }
    if (event.data.type === 'acdian-interactive:run' && !started) {
      started = true; language = String(event.data.language || 'en');
      document.documentElement.lang = language;
      applyTheme(event.data.theme);
      run(event.data.source).catch(error => showError(error.message));
    }
  });
})();
