const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { JSDOM } = require(process.env.ACDIAN_TEST_NODE_MODULES
  ? path.join(path.resolve(process.env.ACDIAN_TEST_NODE_MODULES), 'jsdom')
  : 'jsdom');

function makeChapterPayload(index, title, bodyHtml, scopedCSS) {
  return {
    chapterIndex: index,
    href: 'OEBPS/ch' + index + '.xhtml',
    title: title || ('Chapter ' + index),
    isCover: false,
    scopedCSS: scopedCSS || '',
    html: '<div class="ac-ch-anchor" id="ac-ch-' + index + '"></div>' + bodyHtml
  };
}

function makeSpine(count) {
  const arr = [];
  for (let i = 0; i < count; i++) {
    arr.push({
      index: i,
      href: 'OEBPS/ch' + i + '.xhtml',
      title: 'Chapter ' + i,
      weight: 1 / count,
      startWeight: i / count,
      byteSize: 3600
    });
  }
  return arr;
}

function setupReader(options = {}) {
  const chapterCount = options.chapterCount || 6;
  const centerIndex = options.centerIndex ?? 0;
  const spine = options.spine || makeSpine(chapterCount);
  const chapterMap = options.chapters || {};
  for (let i = 0; i < chapterCount; i++) {
    if (!chapterMap[i]) {
      chapterMap[i] = makeChapterPayload(
        i,
        'Chapter ' + i,
        '<h2 id="ac-c' + i + '-sec1">Chapter ' + i + '</h2><p id="ac-c' + i + '-p1">Body paragraph in chapter ' + i + ' with searchable text.</p>'
      );
    }
  }

  const initialChapters = [];
  for (let i = Math.max(0, centerIndex - 1); i <= Math.min(chapterCount - 1, centerIndex + 1); i++) {
    initialChapters.push(chapterMap[i]);
  }

  const initialConfig = Object.assign({
    layout: 'spread',
    animation: 'curl',
    fontSize: 18,
    lineHeight: 1.92,
    margin: 86,
    verticalMargin: 96,
    dark: false,
    bookTitle: 'Test EPUB',
    spine: spine,
    initialWindow: {
      centerIndex: centerIndex,
      chapters: initialChapters
    },
    initialAnchor: options.initialAnchor || null,
    initialFraction: options.initialFraction || 0
  }, options.prefs || {});

  const html = '<!doctype html><html><head><meta charset="utf-8"></head><body>' +
    '<div id="ac-epub-viewport"><div id="ac-epub-frame"><div id="ac-epub-content" class="ac-flow"></div></div></div>' +
    '</body></html>';

  const dom = new JSDOM(html, {
    url: 'acdian-epub://book/__acdian_reader__.html',
    runScripts: 'outside-only',
    pretendToBeVisual: true
  });
  const w = dom.window;
  const messages = [];
  w.webkit = {
    messageHandlers: {
      acdianEpub: {
        postMessage: (m) => messages.push(m)
      }
    }
  };

  const vw = options.vw || 1280;
  const vh = options.vh || 800;
  Object.defineProperty(w, 'innerWidth', { configurable: true, get: () => vw });
  Object.defineProperty(w, 'innerHeight', { configurable: true, get: () => vh });

  const fontListeners = {};
  Object.defineProperty(w.document, 'fonts', {
    configurable: true,
    value: {
      ready: Promise.resolve(),
      addEventListener: (ev, cb) => {
        if (!fontListeners[ev]) fontListeners[ev] = [];
        fontListeners[ev].push(cb);
      },
      removeEventListener: (ev, cb) => {
        if (!fontListeners[ev]) return;
        fontListeners[ev] = fontListeners[ev].filter((fn) => fn !== cb);
      },
      dispatchEvent: (ev) => {
        const list = fontListeners[ev.type] || [];
        for (const fn of list) fn(ev);
        return true;
      }
    }
  });

  let hiddenFlag = false;
  Object.defineProperty(w.document, 'hidden', {
    configurable: true,
    get: () => hiddenFlag,
    set: (v) => { hiddenFlag = !!v; }
  });

  const cssText = fs.readFileSync(path.join(__dirname, '../Resources/epub/reader.css'), 'utf8');
  const styleEl = w.document.createElement('style');
  styleEl.textContent = cssText;
  w.document.head.appendChild(styleEl);

  let rafSeq = 1;
  w.requestAnimationFrame = (cb) => {
    const id = rafSeq++;
    setTimeout(() => cb(w.performance.now()), 0);
    return id;
  };
  w.cancelAnimationFrame = () => {};

  const fetchCalls = [];
  if (options.fetchHandler) {
    w.fetch = (url) => {
      fetchCalls.push(String(url));
      return options.fetchHandler(String(url), chapterMap);
    };
  } else {
    w.fetch = async (url) => {
      const s = String(url);
      fetchCalls.push(s);
      const m = s.match(/__acdian_chapter__\/(\d+)/);
      if (m) {
        const idx = parseInt(m[1], 10);
        if (chapterMap[idx]) {
          return { ok: true, status: 200, json: async () => chapterMap[idx] };
        }
      }
      return { ok: false, status: 404, json: async () => ({}) };
    };
  }

  let customScrollWidth = options.scrollWidth || null;
  let customLayoutHook = options.layoutHook || null;
  const contentEl = w.document.getElementById('ac-epub-content');
  const frameEl = w.document.getElementById('ac-epub-frame');

  Object.defineProperty(contentEl, 'scrollWidth', {
    configurable: true,
    get: () => {
      if (typeof customScrollWidth === 'function') return customScrollWidth(contentEl, w);
      if (typeof customScrollWidth === 'number') return customScrollWidth;
      const secs = contentEl.querySelectorAll('section.ac-chapter');
      const cols = Math.max(1, secs.length * (options.colsPerChapter || 2));
      const t = w.__ACDIAN_EPUB_TEST__;
      const st = t && t.getState ? t.getState() : { colW: 500, gap: 120, colStep: 620 };
      const colW = st.colW || 500;
      const colStep = st.colStep || 620;
      return (cols - 1) * colStep + colW;
    }
  });

  frameEl.getBoundingClientRect = () => {
    const t = w.__ACDIAN_EPUB_TEST__;
    const st = t && t.getState ? t.getState() : { padX: 86, topY: 54, frameW: 1120, frameH: 700 };
    return {
      left: st.padX || 86,
      top: st.topY || 54,
      right: (st.padX || 86) + (st.frameW || 1120),
      bottom: (st.topY || 54) + (st.frameH || 700),
      width: st.frameW || 1120,
      height: st.frameH || 700
    };
  };

  if (customLayoutHook) {
    customLayoutHook(w, contentEl, frameEl);
  }

  w.__ACDIAN_EPUB_INITIAL__ = initialConfig;
  const jsCode = fs.readFileSync(path.join(__dirname, '../Resources/epub/reader.js'), 'utf8');
  w.eval(jsCode);

  return {
    w,
    dom,
    messages,
    fetchCalls,
    chapterMap,
    setScrollWidth: (fnOrNum) => { customScrollWidth = fnOrNum; },
    setHidden: (v) => { hiddenFlag = !!v; },
    close: () => { w.close(); }
  };
}

function flushMicrotasks() {
  return new Promise((resolve) => setTimeout(resolve, 25));
}

test('3-chapter sliding window mounts only [active-1, active, active+1] and cleans up distant chapters', async () => {
  const ctx = setupReader({ chapterCount: 6, centerIndex: 2 });
  await flushMicrotasks();
  const content = ctx.w.document.getElementById('ac-epub-content');
  const mounted = Array.from(content.querySelectorAll('section.ac-chapter')).map((el) => Number(el.getAttribute('data-chapter')));
  assert.deepEqual(mounted, [1, 2, 3]);

  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  assert.ok(hook, 'test hook exposed');
  await hook.ensureWindow(4);
  await flushMicrotasks();

  const mountedAfter = Array.from(content.querySelectorAll('section.ac-chapter')).map((el) => Number(el.getAttribute('data-chapter')));
  assert.deepEqual(mountedAfter, [3, 4, 5]);
  assert.equal(content.querySelector('#ac-ch-1'), null);
  ctx.close();
});

test('windowGeneration cancels stale chapter fetch responses after rapid jump', async () => {
  const resolvers = {};
  const ctx = setupReader({
    chapterCount: 6,
    centerIndex: 0,
    fetchHandler: (url, map) => {
      const m = url.match(/__acdian_chapter__\/(\d+)/);
      const idx = m ? Number(m[1]) : -1;
      return new Promise((resolve) => {
        if (!resolvers[idx]) resolvers[idx] = [];
        resolvers[idx].push(() => resolve({ ok: true, status: 200, json: async () => map[idx] }));
      });
    }
  });
  await flushMicrotasks();
  const hook = ctx.w.__ACDIAN_EPUB_TEST__;

  const pOld = hook.ensureWindow(2);
  const pNew = hook.ensureWindow(5);

  if (resolvers[4]) resolvers[4].forEach((fn) => fn());
  if (resolvers[5]) resolvers[5].forEach((fn) => fn());
  await pNew;
  await flushMicrotasks();

  if (resolvers[2]) resolvers[2].forEach((fn) => fn());
  if (resolvers[3]) resolvers[3].forEach((fn) => fn());
  if (resolvers[1]) resolvers[1].forEach((fn) => fn());
  await pOld;
  await flushMicrotasks();

  const content = ctx.w.document.getElementById('ac-epub-content');
  const mounted = Array.from(content.querySelectorAll('section.ac-chapter')).map((el) => Number(el.getAttribute('data-chapter')));
  assert.deepEqual(mounted, [4, 5]);
  assert.equal(hook.getState().activeChapterIndex, 5);
  ctx.close();
});

test('acdianEpubJumpElement loads unmounted chapter and jumps to target element', async () => {
  const ctx = setupReader({ chapterCount: 6, centerIndex: 0 });
  await flushMicrotasks();
  assert.equal(ctx.w.document.getElementById('ac-c4-sec1'), null);

  await ctx.w.acdianEpubJumpElement('ac-c4-sec1');
  await flushMicrotasks();

  const content = ctx.w.document.getElementById('ac-epub-content');
  const mounted = Array.from(content.querySelectorAll('section.ac-chapter')).map((el) => Number(el.getAttribute('data-chapter')));
  assert.deepEqual(mounted, [3, 4, 5]);
  assert.ok(ctx.w.document.getElementById('ac-c4-sec1'));
  assert.equal(ctx.w.__ACDIAN_EPUB_TEST__.getState().activeChapterIndex, 4);
  ctx.close();
});

test('semantic anchor capture and restore preserves reading position across fontSize change and image-only pages', async () => {
  const chapters = {
    0: makeChapterPayload(0, 'Cover', '<img id="ac-c0-img" src="acdian-epub://book/cover.png" alt="Cover" />'),
    1: makeChapterPayload(1, 'Ch 1', '<p id="ac-c1-p1">Alpha first sentence.</p><p id="ac-c1-p2">Bravo target anchor sentence for reflow check.</p>')
  };
  const ctx = setupReader({ chapterCount: 2, centerIndex: 0, chapters });
  await flushMicrotasks();

  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const p2 = ctx.w.document.getElementById('ac-c1-p2');
  const p1 = ctx.w.document.getElementById('ac-c1-p1');
  const img = ctx.w.document.getElementById('ac-c0-img');

  let p2Col = 2;
  const assignRects = () => {
    const st = hook.getState();
    const baseLeft = st.padX - (st.isSpread ? st.spreadIndex * 2 : st.spreadIndex) * st.colStep;
    const ch1Offset = 1;
    p1.getBoundingClientRect = () => ({ left: baseLeft + ch1Offset * st.colStep + 10, top: st.topY + 20, right: baseLeft + ch1Offset * st.colStep + 200, bottom: st.topY + 50, width: 190, height: 30 });
    p2.getBoundingClientRect = () => ({ left: baseLeft + p2Col * st.colStep + 10, top: st.topY + 20, right: baseLeft + p2Col * st.colStep + 220, bottom: st.topY + 50, width: 210, height: 30 });
    img.getBoundingClientRect = () => ({ left: baseLeft + 10, top: st.topY + 20, right: baseLeft + 310, bottom: st.topY + 420, width: 300, height: 400 });
  };

  ctx.w.Range.prototype.getBoundingClientRect = function () {
    const el = this.startContainer.nodeType === 1 ? this.startContainer : this.startContainer.parentElement;
    if (el && el.getBoundingClientRect) return el.getBoundingClientRect();
    return { left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0 };
  };
  ctx.w.Range.prototype.getClientRects = function () {
    const r = this.getBoundingClientRect();
    return r.width > 0 ? [r] : [];
  };

  assignRects();
  const imgAnchor = hook.captureSemanticAnchor();
  assert.equal(imgAnchor.chapterIndex, 0);
  assert.ok(imgAnchor.cfi && imgAnchor.cfi.length > 0);

  ctx.w.acdianEpubTurn(1, true);
  assignRects();
  const textAnchor = hook.captureSemanticAnchor();
  assert.equal(textAnchor.chapterIndex, 1);
  assert.ok(textAnchor.quoteExact.includes('Bravo') || textAnchor.quoteExact.length > 0);

  p2Col = 3;
  ctx.setScrollWidth(() => {
    const st = hook.getState();
    return 4 * st.colStep + st.colW;
  });
  ctx.w.acdianEpubApplyPrefs({ fontSize: 26 });
  await flushMicrotasks();
  assignRects();
  hook.restoreSemanticAnchor(textAnchor);

  const stAfter = hook.getState();
  const visibleLeftCol = stAfter.isSpread ? stAfter.spreadIndex * 2 : stAfter.spreadIndex;
  assert.ok(visibleLeftCol === 2 || visibleLeftCol === 3);

  p2Col = 0;
  hook.restoreSemanticAnchor(imgAnchor);
  assert.equal(hook.getState().spreadIndex, 0);
  ctx.close();
});

test('async image load and font loadingdone preserve anchor and defer while flipping', async () => {
  const chapters = {
    0: makeChapterPayload(0, 'Ch 0', '<p id="ac-c0-p1">Before image.</p><img id="ac-c0-img" src="acdian-epub://book/pic.png" /><p id="ac-c0-p2">Anchor paragraph after image.</p>')
  };
  const ctx = setupReader({ chapterCount: 1, centerIndex: 0, chapters, colsPerChapter: 4 });
  await flushMicrotasks();

  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const p2 = ctx.w.document.getElementById('ac-c0-p2');
  const img = ctx.w.document.getElementById('ac-c0-img');
  Object.defineProperty(img, 'complete', { configurable: true, get: () => false });

  let p2Col = 2;
  ctx.w.Range.prototype.getBoundingClientRect = function () {
    const st = hook.getState();
    const baseLeft = st.padX - (st.isSpread ? st.spreadIndex * 2 : st.spreadIndex) * st.colStep;
    const el = this.startContainer.nodeType === 1 ? this.startContainer : this.startContainer.parentElement;
    if (el === p2) {
      return { left: baseLeft + p2Col * st.colStep + 12, top: st.topY + 20, right: baseLeft + p2Col * st.colStep + 220, bottom: st.topY + 50, width: 208, height: 30 };
    }
    return { left: baseLeft + 12, top: st.topY + 20, right: baseLeft + 100, bottom: st.topY + 50, width: 88, height: 30 };
  };
  ctx.w.Range.prototype.getClientRects = function () { return [this.getBoundingClientRect()]; };

  ctx.w.acdianEpubTurn(1, true);
  assert.equal(hook.getState().spreadIndex, 1);

  hook.setFlippingForTest(true, 1);
  ctx.setScrollWidth(() => {
    const st = hook.getState();
    return 5 * st.colStep + st.colW;
  });
  p2Col = 4;

  img.dispatchEvent(new ctx.w.Event('load'));
  ctx.w.document.fonts.dispatchEvent(new ctx.w.Event('loadingdone'));
  await flushMicrotasks();

  assert.equal(hook.getState().flipping, true);
  ctx.w.acdianEpubFinishCurl(1, true, hook.getState().flipSessionId);
  await flushMicrotasks();

  assert.equal(hook.getState().flipping, false);
  assert.equal(hook.getState().spreadIndex, 2);
  ctx.close();
});

test('wide element containment, column rounding, and trailing-column emptiness guard prevent trailing blank pages', async () => {
  const cssText = fs.readFileSync(path.join(__dirname, '../Resources/epub/reader.css'), 'utf8');
  assert.match(cssText, /\.ac-flow\s*\*\s*\{[^}]*max-width:\s*100%/);
  assert.match(cssText, /\.ac-flow\s+img,\s*\.ac-flow\s+svg\s*\{[^}]*max-height:\s*var\(--ac-col-max-h/);
  assert.match(cssText, /\.ac-flow\s+table\s*\{[^}]*max-width:\s*100%/);

  const chapters = {
    0: makeChapterPayload(
      0,
      'Wide',
      '<div id="wide-vw" style="width: 100vw; min-width: 100vw;">Wide block</div>' +
      '<table id="wide-tbl" style="width: 1800px;"><tr><td>Cell</td></tr></table>' +
      '<p id="real-text">Visible paragraph in column 0 and 1.</p>'
    )
  };
  const ctx = setupReader({ chapterCount: 1, centerIndex: 0, chapters });
  await flushMicrotasks();

  const vwEl = ctx.w.document.getElementById('wide-vw');
  const tblEl = ctx.w.document.getElementById('wide-tbl');
  assert.equal(vwEl.style.maxWidth, '100%');
  assert.notEqual(vwEl.style.width, '100vw');
  assert.equal(tblEl.style.maxWidth, '100%');

  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const st = hook.getState();

  ctx.setScrollWidth(st.colStep + st.colW + 2);
  hook.relayoutForTest();
  assert.equal(hook.getState().totalCols, 2);

  const realText = ctx.w.document.getElementById('real-text');
  ctx.w.Range.prototype.getBoundingClientRect = function () {
    const cur = hook.getState();
    const baseLeft = cur.padX - (cur.isSpread ? cur.spreadIndex * 2 : cur.spreadIndex) * cur.colStep;
    const el = this.startContainer.nodeType === 1 ? this.startContainer : this.startContainer.parentElement;
    if (el === realText) {
      return { left: baseLeft + cur.colStep + 10, top: cur.topY + 10, right: baseLeft + cur.colStep + 200, bottom: cur.topY + 40, width: 190, height: 30 };
    }
    return { left: baseLeft + 10, top: cur.topY + 10, right: baseLeft + 100, bottom: cur.topY + 40, width: 90, height: 30 };
  };
  ctx.w.Range.prototype.getClientRects = function () { return [this.getBoundingClientRect()]; };

  ctx.setScrollWidth(2 * st.colStep + st.colW);
  hook.relayoutForTest();
  assert.equal(hook.getState().totalCols, 2);
  ctx.close();
});

test('rapid flip state machine avoids swallowed gestures, ignores stale session callbacks, and resets on lifecycle interrupts', async () => {
  const ctx = setupReader({ chapterCount: 4, centerIndex: 1, colsPerChapter: 2 });
  await flushMicrotasks();
  const hook = ctx.w.__ACDIAN_EPUB_TEST__;

  ctx.w.acdianEpubTurn(1);
  assert.equal(hook.getState().flipping, true);
  assert.equal(hook.getState().flipTargetSpread, 1);
  const firstSession = hook.getState().flipSessionId;

  ctx.w.acdianEpubTurn(1);
  assert.equal(hook.getState().flipping, false);
  assert.equal(hook.getState().spreadIndex, 2);
  assert.ok(ctx.messages.some((m) => m.type === 'curlCancel'));

  ctx.w.acdianEpubFinishCurl(0, true, firstSession);
  assert.equal(hook.getState().spreadIndex, 2);

  const pan1 = ctx.w.acdianEpubBeginPan(true);
  assert.ok(pan1 && typeof pan1.sessionId === 'number');
  assert.equal(hook.getState().flipping, true);

  const pan2 = ctx.w.acdianEpubBeginPan(true);
  assert.ok(pan2 && pan2.interrupted === true);
  assert.equal(pan2.originSpread, pan1.targetSpread);

  for (const evName of ['blur', 'pagehide', 'orientationchange', 'touchcancel', 'pointercancel']) {
    ctx.w.acdianEpubBeginPan(false);
    assert.equal(hook.getState().flipping, true);
    ctx.w.dispatchEvent(new ctx.w.Event(evName));
    assert.equal(hook.getState().flipping, false);
  }

  ctx.w.acdianEpubBeginPan(false);
  assert.equal(hook.getState().flipping, true);
  ctx.setHidden(true);
  ctx.w.document.dispatchEvent(new ctx.w.Event('visibilitychange'));
  assert.equal(hook.getState().flipping, false);

  ctx.w.acdianEpubBeginPan(false);
  assert.equal(hook.getState().flipping, true);
  ctx.w.dispatchEvent(new ctx.w.Event('resize'));
  await new Promise((resolve) => setTimeout(resolve, 130));
  assert.equal(hook.getState().flipping, false);
  ctx.close();
});

test('boundary chapter turn does not leave stale pendingWindowTarget that hijacks subsequent chapter jumps', async () => {
  const ctx = setupReader({ chapterCount: 8, centerIndex: 2, colsPerChapter: 2 });
  await flushMicrotasks();
  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const st = hook.getState();

  st.spreadIndex = st.spreadCount - 1;
  st.activeChapterIndex = 3;
  ctx.w.acdianEpubTurn(1, true);
  await flushMicrotasks();
  assert.equal(st.activeChapterIndex, 4);
  assert.equal(st.pendingWindowTarget, null);

  await ctx.w.acdianEpubJumpElement('ac-ch-6');
  await flushMicrotasks();
  const mounted = Array.from(ctx.w.document.querySelectorAll('section.ac-chapter')).map((el) => Number(el.getAttribute('data-chapter')));
  assert.equal(st.activeChapterIndex, 6);
  assert.deepEqual(mounted, [5, 6, 7]);
  ctx.close();
});

test('font reflow captured during active curl turn does not snap finished curl back to origin spread', async () => {
  const chapters = {
    0: makeChapterPayload(0, 'Ch 0', '<p id="ac-c0-p1">Origin spread text.</p><p id="ac-c0-p2">Target spread text.</p>')
  };
  const ctx = setupReader({ chapterCount: 1, centerIndex: 0, chapters, colsPerChapter: 4 });
  await flushMicrotasks();
  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const st = hook.getState();
  const p2 = ctx.w.document.getElementById('ac-c0-p2');

  ctx.w.Range.prototype.getBoundingClientRect = function () {
    const cur = hook.getState();
    const baseLeft = cur.padX - cur.renderedLeftCol * cur.colStep;
    const el = this.startContainer.nodeType === 1 ? this.startContainer : this.startContainer.parentElement;
    if (el === p2) {
      return { left: baseLeft + 2 * cur.colStep + 10, top: cur.topY + 20, right: baseLeft + 2 * cur.colStep + 200, bottom: cur.topY + 50, width: 190, height: 30 };
    }
    return { left: baseLeft + 10, top: cur.topY + 20, right: baseLeft + 200, bottom: cur.topY + 50, width: 190, height: 30 };
  };
  ctx.w.Range.prototype.getClientRects = function () { return [this.getBoundingClientRect()]; };

  assert.equal(st.spreadIndex, 0);
  ctx.w.acdianEpubTurn(1, false);
  assert.equal(st.flipping, true);
  assert.equal(st.flipTargetSpread, 1);
  const sid = st.flipSessionId;

  ctx.w.document.fonts.dispatchEvent(new ctx.w.Event('loadingdone'));
  ctx.w.acdianEpubFinishCurl(1, true, sid);
  await flushMicrotasks();
  assert.equal(st.flipping, false);
  assert.equal(st.spreadIndex, 1);
  ctx.close();
});

test('acdianEpubJumpSearchHit renders visible search highlight rect after column sync on non-zero column', async () => {
  const ctx = setupReader({ chapterCount: 8, centerIndex: 0, colsPerChapter: 2 });
  await flushMicrotasks();
  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const targetP = 'ac-c5-p1';

  ctx.w.Range.prototype.getBoundingClientRect = function () {
    const st = hook.getState();
    const baseLeft = st.padX - st.renderedLeftCol * st.colStep;
    const el = this.startContainer.nodeType === 1 ? this.startContainer : this.startContainer.parentElement;
    if (el && el.id === targetP) {
      return { left: baseLeft + 3 * st.colStep + 10, top: st.topY + 20, right: baseLeft + 3 * st.colStep + 120, bottom: st.topY + 40, width: 110, height: 20 };
    }
    return { left: baseLeft + 10, top: st.topY + 10, right: baseLeft + 100, bottom: st.topY + 30, width: 90, height: 20 };
  };
  ctx.w.Range.prototype.getClientRects = function () { return [this.getBoundingClientRect()]; };

  ctx.w.acdianEpubJumpSearchHit(5, 'searchable text', 'chapter 5 with ', 10);
  await flushMicrotasks();
  assert.equal(hook.getState().spreadIndex, 1);
  assert.ok(ctx.w.document.querySelectorAll('#ac-sel-layer .ac-search-rect').length > 0);
  ctx.close();
});

test('findQuoteRangeInSection matches across paragraph newlines and disambiguates by hintOffset', async () => {
  const chapters = {
    0: makeChapterPayload(0, 'Ch 0', '<p id="p1">Repeated phrase here.\n   Second line.</p><p id="p2">Middle filler content.</p><p id="p3">Repeated phrase here.\n\tSecond line.</p>')
  };
  const ctx = setupReader({ chapterCount: 1, centerIndex: 0, chapters, colsPerChapter: 2 });
  await flushMicrotasks();
  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const sec = ctx.w.document.getElementById('ac-ch-0');
  const full = sec.textContent || '';
  const secondIdx = full.lastIndexOf('Repeated phrase here.');
  const range = hook.findQuoteRangeInSection(sec, 'filler content. ', 'Repeated phrase here. Second line.', secondIdx);
  assert.ok(range);
  assert.equal(range.startContainer.parentElement.id, 'p3');
  ctx.close();
});

test('startup reflows preserve pinnedRestoreTarget with isInitial=true until user navigates', async () => {
  const chapters = {
    0: makeChapterPayload(0, 'Ch 0', '<p id="ac-c0-p1">Start paragraph.</p><p id="ac-c0-p2">Saved anchor paragraph.</p>')
  };
  const ctx = setupReader({
    chapterCount: 1,
    centerIndex: 0,
    chapters,
    colsPerChapter: 4,
    initialAnchor: {
      chapterHref: 'ch0.xhtml',
      chapterIndex: 0,
      cfi: '',
      textOffset: 17,
      quotePrefix: 'Start paragraph.',
      quoteExact: 'Saved anchor paragraph.',
      chapterFraction: 0.5
    }
  });
  await flushMicrotasks();
  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const p2 = ctx.w.document.getElementById('ac-c0-p2');
  ctx.w.Range.prototype.getBoundingClientRect = function () {
    const cur = hook.getState();
    const baseLeft = cur.padX - cur.renderedLeftCol * cur.colStep;
    const el = this.startContainer.nodeType === 1 ? this.startContainer : this.startContainer.parentElement;
    if (el === p2) {
      return { left: baseLeft + 2 * cur.colStep + 10, top: cur.topY + 20, right: baseLeft + 2 * cur.colStep + 200, bottom: cur.topY + 50, width: 190, height: 30 };
    }
    return { left: baseLeft + 10, top: cur.topY + 20, right: baseLeft + 200, bottom: cur.topY + 50, width: 190, height: 30 };
  };
  ctx.w.Range.prototype.getClientRects = function () { return [this.getBoundingClientRect()]; };

  ctx.w.acdianEpubRefreshFonts('');
  await flushMicrotasks();
  const beforeTurnMetrics = ctx.messages.filter((m) => m.type === 'metrics');
  assert.ok(beforeTurnMetrics.length > 0);
  assert.equal(beforeTurnMetrics[beforeTurnMetrics.length - 1].isInitial, true);
  assert.equal(hook.getState().spreadIndex, 1);

  ctx.w.acdianEpubTurn(-1, true);
  await flushMicrotasks();
  const afterTurnMetrics = ctx.messages.filter((m) => m.type === 'metrics');
  assert.equal(afterTurnMetrics[afterTurnMetrics.length - 1].isInitial, false);
  assert.equal(hook.getState().spreadIndex, 0);

  const countBeforeFlush = ctx.messages.filter((m) => m.type === 'metrics').length;
  ctx.w.acdianEpubFlushMetrics();
  assert.equal(ctx.messages.filter((m) => m.type === 'metrics').length, countBeforeFlush + 1);
  ctx.close();
});

test('macOS mouse drag inside text frame never triggers curl page turn and active selection blocks wheel/key turns', async () => {
  const ctx = setupReader({ chapterCount: 1, centerIndex: 0, colsPerChapter: 4 });
  await flushMicrotasks();
  const hook = ctx.w.__ACDIAN_EPUB_TEST__;
  const st = hook.getState();
  assert.equal(st.spreadIndex, 0);

  const insideRightTextX = st.padX + st.frameW - 40;
  ctx.w.document.dispatchEvent(new ctx.w.MouseEvent('mousedown', { button: 0, clientX: insideRightTextX, clientY: 200, detail: 1, bubbles: true }));
  ctx.w.dispatchEvent(new ctx.w.MouseEvent('mousemove', { clientX: insideRightTextX - 40, clientY: 200, bubbles: true }));
  ctx.w.dispatchEvent(new ctx.w.MouseEvent('mouseup', { clientX: insideRightTextX - 40, clientY: 200, bubbles: true }));
  assert.equal(ctx.messages.filter((m) => m.type === 'curlDragStart').length, 0);
  assert.equal(st.spreadIndex, 0);

  const p1 = ctx.w.document.querySelector('#ac-ch-0 p');
  const range = ctx.w.document.createRange();
  range.selectNodeContents(p1);
  const sel = ctx.w.getSelection();
  sel.removeAllRanges();
  sel.addRange(range);
  ctx.w.document.dispatchEvent(new ctx.w.Event('selectionchange'));

  ctx.w.dispatchEvent(new ctx.w.WheelEvent('wheel', { deltaX: 80, bubbles: true, cancelable: true }));
  ctx.w.acdianEpubTurn(1, true, true);
  assert.equal(st.spreadIndex, 0);

  const outerRightMarginX = st.padX + st.frameW + 20;
  ctx.w.document.dispatchEvent(new ctx.w.MouseEvent('mousedown', { button: 0, clientX: outerRightMarginX, clientY: 200, detail: 1, bubbles: true }));
  ctx.w.dispatchEvent(new ctx.w.MouseEvent('mouseup', { clientX: outerRightMarginX, clientY: 200, bubbles: true }));
  assert.equal(st.spreadIndex, 0);

  sel.removeAllRanges();
  ctx.w.document.dispatchEvent(new ctx.w.Event('selectionchange'));
  ctx.w.document.dispatchEvent(new ctx.w.MouseEvent('mousedown', { button: 0, clientX: outerRightMarginX, clientY: 200, detail: 1, bubbles: true }));
  ctx.w.dispatchEvent(new ctx.w.MouseEvent('mouseup', { clientX: outerRightMarginX, clientY: 200, bubbles: true }));
  assert.equal(ctx.messages.filter((m) => m.type === 'curlTurn').length, 0);

  await new Promise((resolve) => setTimeout(resolve, 380));
  ctx.w.document.dispatchEvent(new ctx.w.MouseEvent('mousedown', { button: 0, clientX: outerRightMarginX, clientY: 200, detail: 1, bubbles: true }));
  ctx.w.dispatchEvent(new ctx.w.MouseEvent('mouseup', { clientX: outerRightMarginX, clientY: 200, bubbles: true }));
  assert.equal(ctx.messages.filter((m) => m.type === 'curlTurn').length, 1);
  ctx.close();
});
