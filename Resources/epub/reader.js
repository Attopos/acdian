(function(){
  var MAX_CHAPTER_CACHE = 9;
  var initialData = window.__ACDIAN_EPUB_INITIAL__ || {};

  var state = {
    prefs: initialData,
    bookID: initialData.bookID || '',
    bookLang: initialData.bookLang || '',
    bookIsLatin: null,
    spine: Array.isArray(initialData.spine) ? initialData.spine.slice() : [],
    mountedChapters: new Map(),
    chapterCache: new Map(),
    inflightFetches: new Map(),
    chapterColEstimates: [],
    activeChapterIndex: 0,
    windowRange: [0, 0],
    windowGeneration: 0,
    windowLoading: false,
    pendingWindowTarget: null,
    windowSlideTimer: null,
    spreadIndex: 0,
    spreadCount: 1,
    totalCols: 1,
    isSpread: true,
    padX: 86,
    topY: 54,
    botY: 50,
    gap: 120,
    colW: 500,
    colStep: 620,
    frameW: 1120,
    frameH: 700,
    vw: 1280,
    vh: 800,
    chapters: [],
    mountedMeta: [],
    chStartCol: [],
    renderedLeftCol: 0,
    lastAnchor: null,
    userHasNavigated: false,
    pinnedRestoreTarget: null,
    animFrame: 0,
    flipping: false,
    flipSessionId: 0,
    flipTargetSpread: null,
    flipStartedAt: 0,
    flipWatchdog: null,
    flipOriginSpread: null,
    lastTurnAt: -10000,
    pendingRelayoutAnchor: null,
    pendingReflowAnchor: null,
    pendingPrefsAnchor: null,
    pendingResizeAnchor: null,
    pendingSearchFlashRange: null,
    reflowTimer: null,
    slideTimer: null,
    slideEndHandler: null,
    wheelLockUntil: 0,
    wheelAccum: 0,
    chromeShown: false,
    chromeVisible: false,
    initialReadyPosted: false,
    safeTop: 0,
    safeBot: 0,
    safeLeft: 0,
    safeRight: 0,
    slideDragging: false,
    prefsRaf: 0,
    lastScrollY: 0,
    ignoreScrollUntil: 0,
    highlights: [],
    pendingSel: null,
    activeHlId: null,
    flashHlId: null,
    searchRects: []
  };

  var customChapterFetcher = null;

  var post = function(msg){
    window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.acdianEpub && window.webkit.messageHandlers.acdianEpub.postMessage(msg);
  };

  var els = {};
  var resizeTimer = null;
  var scrollTimer = null;

  function markUserNavigated() {
    state.userHasNavigated = true;
    state.pinnedRestoreTarget = null;
  }

  function stableAnchorForRelayout() {
    if (!state.userHasNavigated && state.pinnedRestoreTarget) {
      return state.pinnedRestoreTarget;
    }
    if (state.lastAnchor && (state.lastAnchor.cfi || state.lastAnchor.quoteExact || state.lastAnchor.textOffset > 0 || state.lastAnchor.chapterFraction > 0 || state.lastAnchor.chapterIndex > 0)) {
      return state.lastAnchor;
    }
    return captureSemanticAnchor();
  }

  function scrollTopReadOffset() {
    return Math.max(24, (state.safeTop || 0) + 48);
  }

  function firstVisibleRectForRange(range) {
    if (!range) return null;
    var rects = range.getClientRects ? range.getClientRects() : [];
    for (var i = 0; i < rects.length; i++) {
      var r = rects[i];
      if (r && r.width > 0.5 && r.height > 0.5) return r;
    }
    for (var j = 0; j < rects.length; j++) {
      var r2 = rects[j];
      if (r2 && (r2.width > 0 || r2.height > 0)) return r2;
    }
    var br = range.getBoundingClientRect ? range.getBoundingClientRect() : null;
    if (br && (br.width > 0 || br.height > 0)) return br;
    return null;
  }

  function nonWhitespaceRangeFromNodeOffset(sec, node, offset) {
    if (!node || node.nodeType !== 3) return null;
    var val = node.nodeValue || '';
    var clamped = Math.max(0, Math.min(val.length, typeof offset === 'number' ? offset : 0));
    var targetNode = null;
    var targetOff = 0;
    var tail = val.slice(clamped);
    var m = /\S/.exec(tail);
    if (m) {
      targetNode = node;
      targetOff = clamped + m.index;
    } else if (sec && sec.contains(node)) {
      var walker = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT, null);
      walker.currentNode = node;
      var nxt;
      while ((nxt = walker.nextNode())) {
        var nVal = nxt.nodeValue || '';
        var nm = /\S/.exec(nVal);
        if (nm) {
          targetNode = nxt;
          targetOff = nm.index;
          break;
        }
      }
    }
    try {
      var r = document.createRange();
      if (targetNode) {
        var tLen = (targetNode.nodeValue || '').length;
        r.setStart(targetNode, targetOff);
        r.setEnd(targetNode, Math.min(tLen, targetOff + 6));
        return r;
      }
      if (val.length === 0) {
        r.setStart(node, 0);
        r.setEnd(node, 0);
        return r;
      }
      var fbStart = Math.min(val.length - 1, clamped);
      r.setStart(node, fbStart);
      r.setEnd(node, Math.min(val.length, fbStart + 1));
      return r;
    } catch (e) {
      return null;
    }
  }

  function cacheSetChapter(payload) {
    if (!payload || typeof payload.chapterIndex !== 'number') return;
    var idx = payload.chapterIndex;
    if (state.chapterCache.has(idx)) state.chapterCache.delete(idx);
    state.chapterCache.set(idx, payload);
    while (state.chapterCache.size > MAX_CHAPTER_CACHE) {
      var oldest = state.chapterCache.keys().next().value;
      if (oldest === undefined) break;
      state.chapterCache.delete(oldest);
    }
  }

  function cacheGetChapter(idx) {
    if (!state.chapterCache.has(idx)) return null;
    var val = state.chapterCache.get(idx);
    state.chapterCache.delete(idx);
    state.chapterCache.set(idx, val);
    return val;
  }

  function initEstimatesFromSpine() {
    state.chapterColEstimates = state.spine.map(function(ch){
      var bytes = typeof ch.byteSize === 'number' ? ch.byteSize : 1800;
      return Math.max(1, Math.round(bytes / 1800));
    });
  }

  function resetUnmountedEstimates() {
    for (var i = 0; i < state.spine.length; i++) {
      if (!state.mountedChapters.has(i)) {
        var bytes = typeof state.spine[i].byteSize === 'number' ? state.spine[i].byteSize : 1800;
        state.chapterColEstimates[i] = Math.max(1, Math.round(bytes / 1800));
      }
    }
  }

  function ensureShell() {
    if (els.content) return;
    var body = document.body;
    if (!body) return;
    var viewport = document.getElementById('ac-epub-viewport');
    var frame = document.getElementById('ac-epub-frame');
    var content = document.getElementById('ac-epub-content');
    if (!viewport || !frame || !content) {
      content = document.createElement('div');
      content.id = 'ac-epub-content';
      content.className = 'ac-flow';
      while (body.firstChild) content.appendChild(body.firstChild);

      frame = document.createElement('div');
      frame.id = 'ac-epub-frame';
      frame.appendChild(content);

      viewport = document.createElement('div');
      viewport.id = 'ac-epub-viewport';
      viewport.appendChild(frame);
      body.appendChild(viewport);
    }

    var topTitle = document.getElementById('ac-top-title');
    if (!topTitle) {
      topTitle = document.createElement('div');
      topTitle.id = 'ac-top-title';
      body.appendChild(topTitle);
    }

    var numLeft = document.getElementById('ac-num-left');
    if (!numLeft) {
      numLeft = document.createElement('div');
      numLeft.id = 'ac-num-left';
      numLeft.className = 'ac-page-num';
      body.appendChild(numLeft);
    }

    var numRight = document.getElementById('ac-num-right');
    if (!numRight) {
      numRight = document.createElement('div');
      numRight.id = 'ac-num-right';
      numRight.className = 'ac-page-num';
      body.appendChild(numRight);
    }

    var hlLayer = document.getElementById('ac-hl-layer');
    if (!hlLayer) {
      hlLayer = document.createElement('div');
      hlLayer.id = 'ac-hl-layer';
      body.appendChild(hlLayer);
    }

    var selLayer = document.getElementById('ac-sel-layer');
    if (!selLayer) {
      selLayer = document.createElement('div');
      selLayer.id = 'ac-sel-layer';
      body.appendChild(selLayer);
    }

    var rig = document.getElementById('ac-flip-rig');
    if (!rig) {
      rig = document.createElement('div');
      rig.id = 'ac-flip-rig';
      rig.innerHTML =
        '<div id="ac-under-left" class="ac-rig-under"><div class="ac-face-body"></div><div class="ac-rig-shadow" id="ac-sh-left"></div></div>' +
        '<div id="ac-under-right" class="ac-rig-under"><div class="ac-face-body"></div><div class="ac-rig-shadow" id="ac-sh-right"></div></div>' +
        '<div id="ac-rig-leaf">' +
          '<div id="ac-leaf-front" class="ac-leaf-face"><div class="ac-face-body"></div><div class="ac-face-shade" id="ac-sh-front"></div></div>' +
          '<div id="ac-leaf-back" class="ac-leaf-face"><div class="ac-face-body"></div><div class="ac-face-shade" id="ac-sh-back"></div></div>' +
        '</div>';
      body.appendChild(rig);
    }

    var hlPop = document.getElementById('ac-hl-pop');
    if (!hlPop) {
      hlPop = document.createElement('div');
      hlPop.id = 'ac-hl-pop';
      body.appendChild(hlPop);
    }

    els = {
      viewport: viewport,
      frame: frame,
      content: content,
      topTitle: topTitle,
      numLeft: numLeft,
      numRight: numRight,
      hlLayer: hlLayer,
      selLayer: selLayer,
      rig: rig,
      hlPop: hlPop,
      underLeft: document.getElementById('ac-under-left'),
      underRight: document.getElementById('ac-under-right'),
      shLeft: document.getElementById('ac-sh-left'),
      shRight: document.getElementById('ac-sh-right'),
      leaf: document.getElementById('ac-rig-leaf'),
      leafFront: document.getElementById('ac-leaf-front'),
      leafBack: document.getElementById('ac-leaf-back'),
      shFront: document.getElementById('ac-sh-front'),
      shBack: document.getElementById('ac-sh-back')
    };
    refreshMountedChaptersList();
  }

  function refreshMountedChaptersList() {
    if (!els.content) {
      state.chapters = [];
      return;
    }
    state.chapters = Array.prototype.slice.call(els.content.querySelectorAll('section.ac-chapter'));
    state.chapters.sort(function(a, b){
      var ia = parseInt(a.getAttribute('data-chapter') || '0', 10);
      var ib = parseInt(b.getAttribute('data-chapter') || '0', 10);
      return ia - ib;
    });
  }

  function applyCSSVars() {
    var p = state.prefs;
    var r = document.documentElement.style;
    r.setProperty('--ac-bg', p.bg || '#faf8f4');
    r.setProperty('--ac-ink', p.ink || '#242021');
    r.setProperty('--ac-heading', p.heading || '#1b1718');
    r.setProperty('--ac-muted', p.muted || '#6f6768');
    r.setProperty('--ac-faint', p.faint || 'rgba(27,23,24,0.10)');
    r.setProperty('--ac-accent', p.accent || '#c6496d');
    r.setProperty('--ac-font', p.font || '"Songti SC", Georgia, serif');
    r.setProperty('--ac-latin-font', p.latinFont || p.font || '"Songti SC", Georgia, serif');
    r.setProperty('--ac-font-size', (p.fontSize || 18) + 'px');
    var baseLH = (typeof p.lineHeight === 'number' && !isNaN(p.lineHeight)) ? p.lineHeight : 1.92;
    r.setProperty('--ac-line-height', String(baseLH));
    var latinLH = Math.max(1.2, Math.min(2.4, Number((baseLH - 0.22).toFixed(2))));
    r.setProperty('--ac-latin-line-height', String(latinLH));
    var ls = (typeof p.letterSpacing === 'number' && !isNaN(p.letterSpacing)) ? p.letterSpacing : 0;
    r.setProperty('--ac-letter-spacing', ls + 'em');
    var latinLS = (ls && Math.abs(ls - 0.02) > 0.001) ? (ls + 'em') : '0';
    r.setProperty('--ac-latin-letter-spacing', latinLS);
    r.setProperty('--ac-para-gap', (p.paragraphSpacing || 1.02) + 'em');
    r.setProperty('--ac-margin-x', (p.margin || 86) + 'px');
    r.setProperty('--ac-indent', p.indent ? '2em' : '0');
    r.setProperty('--ac-latin-indent', p.indent ? '1.25em' : '0');
    r.setProperty('--ac-align', p.justify ? 'justify' : 'left');
    r.setProperty('--ac-latin-align', p.latinJustify ? 'justify' : 'left');
    var isPingFang = p.fontKey === 'pingfang' || (typeof p.font === 'string' && p.font.indexOf('-apple-system') === 0);
    document.documentElement.classList.toggle('ac-font-pingfang', isPingFang);
    document.documentElement.classList.toggle('ac-dark', !!p.dark);
    document.documentElement.classList.toggle('ac-bold', !!p.bold);
    document.documentElement.classList.toggle('ac-touch', 'ontouchstart' in window || !!(navigator.maxTouchPoints && navigator.maxTouchPoints > 0));
    if (els.topTitle) els.topTitle.textContent = p.bookTitle || '';
    detectBookLanguage();
  }

  function detectBookLanguage() {
    if (state.bookIsLatin !== null) {
      document.documentElement.classList.toggle('ac-lang-latin', state.bookIsLatin);
      document.documentElement.lang = state.bookIsLatin ? 'en' : 'zh-Hans';
      return;
    }
    var langMeta = String(state.bookLang || (state.prefs && state.prefs.bookLang) || '').trim().toLowerCase();
    if (/^(zh|ja|ko)([-_]|$)/.test(langMeta)) {
      state.bookIsLatin = false;
    } else if (/^(en|fr|de|es|it|pt|nl|sv|ru)([-_]|$)/.test(langMeta)) {
      state.bookIsLatin = true;
    }
    if (state.bookIsLatin !== null) {
      document.documentElement.classList.toggle('ac-lang-latin', state.bookIsLatin);
      document.documentElement.lang = state.bookIsLatin ? 'en' : 'zh-Hans';
      return;
    }
    var raw = (els.content && els.content.textContent) ? els.content.textContent.slice(0, 3200) : '';
    var trimmed = raw.trim();
    if (trimmed.length > 60) {
      var cjk = (trimmed.match(/[\u4E00-\u9FFF\u3040-\u30FF\uAC00-\uD7AF]/g) || []).length;
      var latin = (trimmed.match(/[A-Za-z]/g) || []).length;
      state.bookIsLatin = (latin > 40 && latin > cjk * 3);
      document.documentElement.classList.toggle('ac-lang-latin', state.bookIsLatin);
      document.documentElement.lang = state.bookIsLatin ? 'en' : 'zh-Hans';
      return;
    }
    var titleSample = (state.prefs && state.prefs.bookTitle) || '';
    if (!titleSample) return;
    var titleCjk = (titleSample.match(/[\u4E00-\u9FFF\u3040-\u30FF\uAC00-\uD7AF]/g) || []).length;
    var titleLatin = (titleSample.match(/[A-Za-z]/g) || []).length;
    var provisionalLatin = (titleCjk === 0 && titleLatin >= 6);
    document.documentElement.classList.toggle('ac-lang-latin', provisionalLatin);
    document.documentElement.lang = provisionalLatin ? 'en' : 'zh-Hans';
  }

  function clampWideElements(container, colW) {
    if (!container || !colW || colW <= 0) return;
    var all = container.querySelectorAll('*');
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      if (!el || !el.style) continue;
      var st = el.style;
      if (st.width && /vw/i.test(st.width)) {
        st.width = '100%';
        st.maxWidth = '100%';
      } else if (st.width && /px$/i.test(st.width)) {
        var pw = parseFloat(st.width);
        if (pw > colW) {
          st.maxWidth = '100%';
          st.width = '100%';
        }
      }
      if (st.minWidth && (/vw/i.test(st.minWidth) || parseFloat(st.minWidth) > colW)) {
        st.minWidth = '0px';
        st.maxWidth = '100%';
      }
      if (el.hasAttribute && el.hasAttribute('width')) {
        var attrW = el.getAttribute('width') || '';
        var numW = parseFloat(attrW);
        if (/vw/i.test(attrW) || (!isNaN(numW) && numW > colW)) {
          st.maxWidth = '100%';
          if (el.tagName !== 'IMG' && el.tagName !== 'SVG') {
            st.width = '100%';
          }
        }
      }
    }
  }

  function hasAnyLayoutRects(root) {
    if (!root) return false;
    var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null);
    var node;
    var checked = 0;
    while ((node = walker.nextNode()) && checked < 24) {
      if (!node.nodeValue || !node.nodeValue.trim()) continue;
      checked += 1;
      var range = document.createRange();
      range.selectNodeContents(node);
      var rects = range.getClientRects ? range.getClientRects() : [];
      for (var i = 0; i < rects.length; i++) {
        if (rects[i].width > 0.5 || rects[i].height > 0.5) return true;
      }
    }
    var media = root.querySelectorAll('section.ac-chapter, img, svg, video, canvas, table');
    for (var m = 0; m < media.length && m < 16; m++) {
      var r = media[m].getBoundingClientRect ? media[m].getBoundingClientRect() : null;
      if (r && (r.width > 0.5 || r.height > 0.5)) return true;
    }
    return false;
  }

  function detectMockColShift(frameLeft) {
    if (!els.content) return 0;
    var minLeft = Infinity;
    var secs = els.content.querySelectorAll('section.ac-chapter');
    for (var s = 0; s < secs.length && s < 2; s++) {
      var children = secs[s].querySelectorAll('*');
      for (var c = 0; c < children.length && c < 8; c++) {
        var r = children[c].getBoundingClientRect ? children[c].getBoundingClientRect() : null;
        if (r && (r.width > 0.5 || r.height > 0.5 || r.left !== 0)) {
          if (r.left < minLeft) minLeft = r.left;
        }
      }
    }
    if (minLeft !== Infinity && minLeft < frameLeft - state.colStep * 0.5) {
      return Math.max(0, Math.round((frameLeft - minLeft) / state.colStep));
    }
    return 0;
  }

  function isColumnOccupied(colIndex, frameLeft, colShift) {
    if (!els.content) return true;
    var colStart = frameLeft + (colIndex - (colShift || 0)) * state.colStep + 2;
    var colEnd = colStart + state.colW;
    var doc = document;
    var lastDesc = els.content;
    while (lastDesc.lastChild) lastDesc = lastDesc.lastChild;
    var walker = doc.createTreeWalker(els.content, NodeFilter.SHOW_TEXT, null);
    walker.currentNode = lastDesc;
    var node = lastDesc.nodeType === 3 ? lastDesc : walker.previousNode();
    var behindCount = 0;
    while (node) {
      if (node.nodeValue && node.nodeValue.trim()) {
        var range = doc.createRange();
        range.selectNodeContents(node);
        var rects = range.getClientRects ? range.getClientRects() : [];
        var maxRight = -Infinity;
        for (var i = 0; i < rects.length; i++) {
          var r = rects[i];
          if (r.width > 0.5 && r.height > 0.5) {
            if (r.right > colStart && r.left < colEnd) {
              return true;
            }
            if (r.right > maxRight) maxRight = r.right;
          }
        }
        if (maxRight !== -Infinity && maxRight < colStart - 4) {
          behindCount += 1;
          if (behindCount >= 3) break;
        }
      }
      node = walker.previousNode();
    }
    var media = els.content.querySelectorAll('img, svg, video, canvas, table, hr');
    for (var m = media.length - 1; m >= 0; m--) {
      var mr = media[m].getBoundingClientRect ? media[m].getBoundingClientRect() : null;
      if (mr && mr.width > 0.5 && mr.height > 0.5) {
        if (mr.right > colStart && mr.left < colEnd) {
          return true;
        }
        if (mr.right < colStart - 4) {
          break;
        }
      }
    }
    return false;
  }

  function computeTotalCols() {
    if (!els.content) return 1;
    var scrollW = els.content.scrollWidth || state.frameW;
    state.lastScrollW = scrollW;
    var totalCols = Math.max(1, Math.floor((scrollW - 4) / state.colStep) + 1);
    if (totalCols > 1 && els.frame && hasAnyLayoutRects(els.content)) {
      var frameLeft = els.frame.getBoundingClientRect().left;
      var colShift = detectMockColShift(frameLeft);
      while (totalCols > 1 && !isColumnOccupied(totalCols - 1, frameLeft, colShift)) {
        totalCols -= 1;
      }
    }
    return totalCols;
  }

  function chapterIndexForSection(sec) {
    if (!sec) return 0;
    return parseInt(sec.getAttribute('data-chapter') || '0', 10) || 0;
  }

  function mountedSection(chIdx) {
    var entry = state.mountedChapters.get(chIdx);
    if (entry && entry.sectionEl) return entry.sectionEl;
    return document.getElementById('ac-ch-' + chIdx);
  }

  function mountedStartCol(chIdx) {
    var entry = state.mountedChapters.get(chIdx);
    if (entry && typeof entry.startCol === 'number') return entry.startCol;
    return 0;
  }

  function mountedColCount(chIdx) {
    var entry = state.mountedChapters.get(chIdx);
    if (entry && typeof entry.colCount === 'number') return Math.max(1, entry.colCount);
    return 1;
  }

  function chapterForCol(col) {
    var arr = state.mountedMeta;
    if (!arr.length) return state.activeChapterIndex || 0;
    var lo = 0, hi = arr.length - 1, ans = arr[0].chapterIndex;
    while (lo <= hi) {
      var mid = (lo + hi) >> 1;
      if (arr[mid].startCol <= col) {
        ans = arr[mid].chapterIndex;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }

  function spineEntryForChapter(chIdx) {
    if (chIdx >= 0 && chIdx < state.spine.length) return state.spine[chIdx];
    return null;
  }

  function chapterIndexForHref(href) {
    if (!href) return null;
    var clean = String(href).split('#')[0].toLowerCase();
    for (var i = 0; i < state.spine.length; i++) {
      if ((state.spine[i].href || '').toLowerCase() === clean) return i;
    }
    return null;
  }

  function bookMetrics() {
    if (state.prefs.layout === 'scroll') {
      var activeChScroll = currentChapterIndex();
      var spS = spineEntryForChapter(activeChScroll);
      var secS = mountedSection(activeChScroll);
      var localFracS = 0;
      if (secS && secS.offsetHeight > 0) {
        localFracS = Math.min(1, Math.max(0, (window.scrollY - secS.offsetTop) / Math.max(1, secS.offsetHeight)));
      }
      var fracS = spS ? Math.min(1, Math.max(0, spS.startWeight + spS.weight * localFracS)) : currentFraction();
      return {
        pageIndex: activeChScroll,
        pageCount: Math.max(1, state.spine.length),
        chapterIndex: activeChScroll,
        overallFraction: fracS
      };
    }

    var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
    var activeCh = chapterForCol(leftCol);
    var chStart = mountedStartCol(activeCh);
    var localCol = Math.max(0, leftCol - chStart);
    var chCols = mountedColCount(activeCh);
    var prefixCols = 0;
    for (var i = 0; i < activeCh && i < state.chapterColEstimates.length; i++) {
      prefixCols += Math.max(1, state.chapterColEstimates[i] || 1);
    }
    var totalEst = 0;
    for (var j = 0; j < state.chapterColEstimates.length; j++) {
      totalEst += Math.max(1, state.chapterColEstimates[j] || 1);
    }
    var pageIndex = prefixCols + localCol;
    var pageCount = Math.max(pageIndex + 1, totalEst, state.totalCols);
    var sp = spineEntryForChapter(activeCh);
    var overallFraction = 0;
    if (state.spine.length <= 1 && state.totalCols <= 1) {
      overallFraction = 0;
    } else if (activeCh === 0 && localCol === 0) {
      overallFraction = 0;
    } else if (activeCh >= state.spine.length - 1 && leftCol + (state.isSpread ? 2 : 1) >= state.totalCols) {
      overallFraction = 1;
    } else if (sp) {
      overallFraction = Math.min(1, Math.max(0, sp.startWeight + sp.weight * (localCol / chCols)));
    } else {
      overallFraction = Math.min(1, Math.max(0, leftCol / Math.max(1, state.totalCols - 1)));
    }
    return {
      pageIndex: pageIndex,
      pageCount: pageCount,
      chapterIndex: activeCh,
      overallFraction: overallFraction
    };
  }

  function cfiPathForNode(root, targetNode, offset) {
    if (!root || !targetNode) return '';
    var parts = [];
    var cur = targetNode;
    while (cur && cur !== root) {
      var parent = cur.parentNode;
      if (!parent) break;
      var idx = 0;
      var siblings = parent.childNodes;
      for (var i = 0; i < siblings.length; i++) {
        if (siblings[i] === cur) { idx = i; break; }
      }
      parts.unshift(String(idx));
      cur = parent;
    }
    var path = '/' + parts.join('/');
    if (typeof offset === 'number') path += ':' + offset;
    return path;
  }

  function resolveCfiPath(root, cfi) {
    if (!root || !cfi) return null;
    var colonIdx = cfi.indexOf(':');
    var pathPart = colonIdx >= 0 ? cfi.slice(0, colonIdx) : cfi;
    var off = colonIdx >= 0 ? parseInt(cfi.slice(colonIdx + 1), 10) : 0;
    var segs = pathPart.split('/').filter(function(s){ return s.length > 0; });
    var cur = root;
    for (var i = 0; i < segs.length; i++) {
      var idx = parseInt(segs[i], 10);
      if (isNaN(idx) || !cur.childNodes || idx < 0 || idx >= cur.childNodes.length) return null;
      cur = cur.childNodes[idx];
    }
    return { node: cur, offset: isNaN(off) ? 0 : off };
  }

  function textOffsetInSection(sec, node, offset) {
    if (!sec || !node) return 0;
    try {
      var range = document.createRange();
      range.selectNodeContents(sec);
      range.setEnd(node, offset);
      return range.toString().length;
    } catch (e) {
      return 0;
    }
  }

  function rangeFromTextOffsetInSection(sec, targetOffset, quoteLen) {
    if (!sec) return null;
    var walker = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT, null);
    var pos = 0;
    var node;
    var startNode = null;
    var startOff = 0;
    var endNode = null;
    var endOff = 0;
    var endTarget = targetOffset + Math.max(1, quoteLen || 1);
    while ((node = walker.nextNode())) {
      var len = node.nodeValue ? node.nodeValue.length : 0;
      if (!startNode && pos + len >= targetOffset) {
        startNode = node;
        startOff = Math.max(0, Math.min(len, targetOffset - pos));
      }
      if (startNode && pos + len >= endTarget) {
        endNode = node;
        endOff = Math.max(0, Math.min(len, endTarget - pos));
        break;
      }
      pos += len;
    }
    if (!startNode) return null;
    if (!endNode) {
      endNode = startNode;
      endOff = startNode.nodeValue ? startNode.nodeValue.length : 0;
    }
    try {
      var r = document.createRange();
      r.setStart(startNode, startOff);
      r.setEnd(endNode, endOff);
      return r;
    } catch (e) {
      return null;
    }
  }

  function findQuoteRangeInSection(sec, quotePrefix, quoteExact, hintOffset) {
    if (!sec || !quoteExact) return null;
    var walker = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT, null);
    var chunks = [];
    var full = '';
    var node;
    while ((node = walker.nextNode())) {
      var txt = node.nodeValue || '';
      if (!txt) continue;
      chunks.push({ node: node, start: full.length, len: txt.length });
      full += txt;
    }
    if (!full) return null;

    var norm = '';
    var normToRawStart = [];
    var normToRawEnd = [];
    var ri = 0;
    while (ri < full.length) {
      var ch = full.charAt(ri);
      if (/\s/.test(ch)) {
        var runEnd = ri + 1;
        while (runEnd < full.length && /\s/.test(full.charAt(runEnd))) {
          runEnd += 1;
        }
        norm += ' ';
        normToRawStart.push(ri);
        normToRawEnd.push(runEnd);
        ri = runEnd;
      } else {
        norm += ch;
        normToRawStart.push(ri);
        normToRawEnd.push(ri + 1);
        ri += 1;
      }
    }

    var rawExactNorm = String(quoteExact || '').replace(/\s+/g, ' ');
    var hadLeadingSpace = /^\s/.test(rawExactNorm);
    var normExact = rawExactNorm.trim();
    var normPrefix = String(quotePrefix || '').replace(/\s+/g, ' ');
    var candidates = [];

    if (normExact.length > 0 && norm.length >= normExact.length) {
      if (normPrefix.length > 0) {
        var prefixCore = normPrefix.replace(/\s+$/, '');
        var sep = (/\s$/.test(normPrefix) || hadLeadingSpace) ? ' ' : '';
        var combinedNorm = prefixCore + sep + normExact;
        var exactShift = prefixCore.length + sep.length;
        var posC = 0;
        while (combinedNorm.length > 0 && posC <= norm.length - combinedNorm.length) {
          var idxC = norm.indexOf(combinedNorm, posC);
          if (idxC < 0) break;
          var eStartC = idxC + exactShift;
          var eEndC = eStartC + normExact.length;
          candidates.push({
            start: normToRawStart[eStartC],
            end: normToRawEnd[eEndC - 1]
          });
          posC = idxC + 1;
        }
      }
      if (!candidates.length) {
        var posE = 0;
        while (posE <= norm.length - normExact.length) {
          var idxE = norm.indexOf(normExact, posE);
          if (idxE < 0) break;
          candidates.push({
            start: normToRawStart[idxE],
            end: normToRawEnd[idxE + normExact.length - 1]
          });
          posE = idxE + 1;
        }
      }
    }

    if (!candidates.length) {
      var rawExact = String(quoteExact || '');
      if (rawExact.length > 0) {
        var rawPre = String(quotePrefix || '');
        if (rawPre.length > 0) {
          var rawComb = rawPre + rawExact;
          var rPosC = 0;
          while (rPosC <= full.length - rawComb.length) {
            var rIdxC = full.indexOf(rawComb, rPosC);
            if (rIdxC < 0) break;
            var rs = rIdxC + rawPre.length;
            candidates.push({ start: rs, end: Math.min(full.length, rs + rawExact.length) });
            rPosC = rIdxC + 1;
          }
        }
        if (!candidates.length) {
          var rPosE = 0;
          while (rPosE <= full.length - rawExact.length) {
            var rIdxE = full.indexOf(rawExact, rPosE);
            if (rIdxE < 0) break;
            candidates.push({ start: rIdxE, end: Math.min(full.length, rIdxE + rawExact.length) });
            rPosE = rIdxE + 1;
          }
        }
      }
    }

    if (!candidates.length) return null;

    var targetHint = (typeof hintOffset === 'number' && !isNaN(hintOffset) && hintOffset >= 0) ? hintOffset : 0;
    var best = candidates[0];
    var bestDist = Math.abs(best.start - targetHint);
    for (var ci = 1; ci < candidates.length; ci++) {
      var dist = Math.abs(candidates[ci].start - targetHint);
      if (dist < bestDist) {
        bestDist = dist;
        best = candidates[ci];
      }
    }

    var hitIdx = best.start;
    var endIdx = Math.max(hitIdx + 1, Math.min(full.length, best.end));
    var sNode = null, sOff = 0, eNode = null, eOff = 0;
    for (var i = 0; i < chunks.length; i++) {
      var c = chunks[i];
      if (!sNode && c.start + c.len > hitIdx) {
        sNode = c.node;
        sOff = hitIdx - c.start;
      }
      if (sNode && c.start + c.len >= endIdx) {
        eNode = c.node;
        eOff = endIdx - c.start;
        break;
      }
    }
    if (!sNode || !eNode) return null;
    try {
      var r = document.createRange();
      r.setStart(sNode, sOff);
      r.setEnd(eNode, eOff);
      return r;
    } catch (e) {
      return null;
    }
  }

  function captureSemanticAnchor() {
    ensureShell();
    if (state.prefs.layout === 'scroll') {
      var chScroll = currentChapterIndex();
      var secScroll = mountedSection(chScroll);
      var spScroll = spineEntryForChapter(chScroll);
      var hrefScroll = spScroll ? spScroll.href : (secScroll ? (secScroll.getAttribute('data-href') || '') : '');
      var readY = scrollTopReadOffset();
      var chFracScroll = 0;
      if (secScroll && secScroll.offsetHeight > 0) {
        var denomS = Math.max(1, secScroll.offsetHeight - state.vh * 0.5);
        chFracScroll = Math.min(1, Math.max(0, ((window.scrollY || 0) - secScroll.offsetTop) / denomS));
      }
      if (secScroll) {
        var sFoundNode = null;
        var sFoundOff = 0;
        if (document.caretRangeFromPoint) {
          var sProbeYs = [readY, readY + 28, readY + 64];
          var sProbeX = Math.max(32, state.vw * 0.25);
          for (var spy = 0; spy < sProbeYs.length; spy++) {
            var sCaret = document.caretRangeFromPoint(sProbeX, sProbeYs[spy]);
            if (sCaret && sCaret.startContainer && sCaret.startContainer.nodeType === 3 && secScroll.contains(sCaret.startContainer)) {
              if ((sCaret.startContainer.nodeValue || '').trim().length > 0) {
                sFoundNode = sCaret.startContainer;
                sFoundOff = sCaret.startOffset;
                break;
              }
            }
          }
        }
        if (!sFoundNode) {
          var sWalker = document.createTreeWalker(secScroll, NodeFilter.SHOW_TEXT, null);
          var stNode;
          while ((stNode = sWalker.nextNode())) {
            var sVal = stNode.nodeValue || '';
            if (!sVal.trim()) continue;
            var sr = document.createRange();
            sr.selectNodeContents(stNode);
            var sRect = firstVisibleRectForRange(sr);
            if (sRect && sRect.bottom > readY && sRect.top < state.vh) {
              sFoundNode = stNode;
              sFoundOff = 0;
              break;
            }
          }
        }
        if (sFoundNode) {
          var sLead = /\S/.exec((sFoundNode.nodeValue || '').slice(sFoundOff));
          if (sLead) sFoundOff += sLead.index;
          var sOff = textOffsetInSection(secScroll, sFoundNode, sFoundOff);
          var sFull = secScroll.textContent || '';
          var sPreStart = Math.max(0, sOff - 24);
          return {
            kind: 'text',
            chapterHref: hrefScroll,
            chapterIndex: chScroll,
            cfi: cfiPathForNode(secScroll, sFoundNode, sFoundOff),
            textOffset: sOff,
            quotePrefix: sFull.slice(sPreStart, sOff).replace(/\s+/g, ' '),
            quoteExact: sFull.slice(sOff, sOff + 32).replace(/\s+/g, ' '),
            chapterFraction: chFracScroll
          };
        }
      }
      return {
        kind: 'text',
        chapterHref: hrefScroll,
        chapterIndex: chScroll,
        cfi: '',
        textOffset: 0,
        quotePrefix: '',
        quoteExact: '',
        chapterFraction: chFracScroll
      };
    }

    var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
    var chIdx = chapterForCol(leftCol);
    var sec = mountedSection(chIdx);
    var sp = spineEntryForChapter(chIdx);
    var href = sp ? sp.href : (sec ? (sec.getAttribute('data-href') || '') : '');
    var chStart = mountedStartCol(chIdx);
    var chCols = mountedColCount(chIdx);
    var chFrac = Math.min(1, Math.max(0, (leftCol - chStart) / Math.max(1, chCols)));
    if (!sec) {
      return {
        kind: 'text',
        chapterHref: href,
        chapterIndex: chIdx,
        cfi: '',
        textOffset: 0,
        quotePrefix: '',
        quoteExact: '',
        chapterFraction: chFrac
      };
    }

    var frameRect = els.frame ? els.frame.getBoundingClientRect() : { left: 0, top: 0, right: state.colW, bottom: state.frameH };
    var colLeft = frameRect.left - 2;
    var colRight = frameRect.left + state.colW + 2;

    var foundTextNode = null;
    var foundOffset = 0;
    var searchSecs = sec ? [sec] : [];
    for (var si = 0; si < state.chapters.length; si++) {
      if (state.chapters[si] !== sec) searchSecs.push(state.chapters[si]);
    }
    if (document.caretRangeFromPoint && sec) {
      var probeYs = [frameRect.top + 18, frameRect.top + 48, frameRect.top + state.frameH * 0.35];
      for (var py = 0; py < probeYs.length; py++) {
        var caretRange = document.caretRangeFromPoint(frameRect.left + 12, probeYs[py]);
        if (caretRange && caretRange.startContainer && caretRange.startContainer.nodeType === 3 && sec.contains(caretRange.startContainer)) {
          if ((caretRange.startContainer.nodeValue || '').trim().length > 0) {
            foundTextNode = caretRange.startContainer;
            foundOffset = caretRange.startOffset;
            break;
          }
        }
      }
    }

    var matchedSec = sec;
    if (!foundTextNode) {
      for (var sIdx = 0; sIdx < searchSecs.length && !foundTextNode; sIdx++) {
        var candSec = searchSecs[sIdx];
        var walker = document.createTreeWalker(candSec, NodeFilter.SHOW_TEXT, null);
        var tNode;
        while ((tNode = walker.nextNode())) {
          var val = tNode.nodeValue || '';
          if (!val.trim()) continue;
          var r = document.createRange();
          r.selectNodeContents(tNode);
          var rects = r.getClientRects ? r.getClientRects() : [];
          for (var ri = 0; ri < rects.length; ri++) {
            var rect = rects[ri];
            if (rect.width > 0.5 && rect.height > 0.5 && rect.right > colLeft && rect.left < colRight) {
              foundTextNode = tNode;
              foundOffset = 0;
              matchedSec = candSec;
              break;
            }
          }
          if (foundTextNode) break;
        }
      }
    }

    if (foundTextNode && matchedSec) {
      var pLead = /\S/.exec((foundTextNode.nodeValue || '').slice(foundOffset));
      if (pLead) foundOffset += pLead.index;
      var mChIdx = chapterIndexForSection(matchedSec);
      var mSp = spineEntryForChapter(mChIdx);
      var mHref = mSp ? mSp.href : (matchedSec.getAttribute('data-href') || href);
      var mStart = mountedStartCol(mChIdx);
      var mCols = mountedColCount(mChIdx);
      var mFrac = Math.min(1, Math.max(0, (leftCol - mStart) / Math.max(1, mCols)));
      var off = textOffsetInSection(matchedSec, foundTextNode, foundOffset);
      var fullStr = matchedSec.textContent || '';
      var prefixStart = Math.max(0, off - 24);
      var quotePrefix = fullStr.slice(prefixStart, off).replace(/\s+/g, ' ');
      var quoteExact = fullStr.slice(off, off + 32).replace(/\s+/g, ' ');
      return {
        kind: 'text',
        chapterHref: mHref,
        chapterIndex: mChIdx,
        cfi: cfiPathForNode(matchedSec, foundTextNode, foundOffset),
        textOffset: off,
        quotePrefix: quotePrefix,
        quoteExact: quoteExact,
        chapterFraction: mFrac
      };
    }

    for (var ms = 0; ms < searchSecs.length; ms++) {
      var mSec = searchSecs[ms];
      var mediaList = mSec.querySelectorAll('img, svg, figure, h1, h2, h3, p, div');
      for (var mi = 0; mi < mediaList.length; mi++) {
        var el = mediaList[mi];
        var mr = el.getBoundingClientRect ? el.getBoundingClientRect() : null;
        if (mr && mr.width > 0.5 && mr.height > 0.5 && mr.right > colLeft && mr.left < colRight) {
          var eChIdx = chapterIndexForSection(mSec);
          var eSp = spineEntryForChapter(eChIdx);
          var eHref = eSp ? eSp.href : (mSec.getAttribute('data-href') || href);
          var eStart = mountedStartCol(eChIdx);
          var eCols = mountedColCount(eChIdx);
          var eFrac = Math.min(1, Math.max(0, (leftCol - eStart) / Math.max(1, eCols)));
          return {
            kind: 'element',
            chapterHref: eHref,
            chapterIndex: eChIdx,
            cfi: cfiPathForNode(mSec, el),
            textOffset: 0,
            quotePrefix: '',
            quoteExact: el.getAttribute ? (el.getAttribute('src') || el.tagName.toLowerCase()) : '',
            elementIndex: mi,
            chapterFraction: eFrac
          };
        }
      }
    }

    return {
      kind: 'text',
      chapterHref: href,
      chapterIndex: chIdx,
      cfi: '',
      textOffset: 0,
      quotePrefix: '',
      quoteExact: '',
      chapterFraction: chFrac
    };
  }

  function resolveRectForSemanticAnchor(sec, anchor) {
    if (!sec || !anchor) return null;
    if (anchor.kind === 'element') {
      if (anchor.cfi) {
        var resolvedEl = resolveCfiPath(sec, anchor.cfi);
        if (resolvedEl && resolvedEl.node && resolvedEl.node.getBoundingClientRect) {
          var er = resolvedEl.node.getBoundingClientRect();
          if (er && (er.width > 0 || er.height > 0)) return er;
        }
      }
      if (anchor.quoteExact) {
        var imgs = sec.querySelectorAll('img');
        for (var i = 0; i < imgs.length; i++) {
          if (imgs[i].getAttribute('src') === anchor.quoteExact) {
            return imgs[i].getBoundingClientRect();
          }
        }
      }
      if (typeof anchor.elementIndex === 'number') {
        var list = sec.querySelectorAll('img, svg, figure, h1, h2, h3, p, div');
        if (anchor.elementIndex >= 0 && anchor.elementIndex < list.length) {
          return list[anchor.elementIndex].getBoundingClientRect();
        }
      }
      return null;
    }

    if (anchor.cfi) {
      var res = resolveCfiPath(sec, anchor.cfi);
      if (res && res.node && res.node.nodeType === 3) {
        var cfiValid = true;
        if (anchor.quoteExact) {
          var needle = String(anchor.quoteExact).replace(/\s+/g, ' ').trim().slice(0, 24).trim();
          if (needle) {
            var rawVal = res.node.nodeValue || '';
            var clampedOff = Math.max(0, Math.min(rawVal.length, res.offset));
            var startSlice = Math.max(0, clampedOff - 8);
            var snippet = rawVal.slice(startSlice);
            if (snippet.length < needle.length + 32) {
              if (sec.contains(res.node)) {
                var tw = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT, null);
                tw.currentNode = res.node;
                var nxt;
                while (snippet.length < needle.length + 64 && (nxt = tw.nextNode())) {
                  snippet += (nxt.nodeValue || '');
                }
              }
            }
            var normSnippet = snippet.replace(/\s+/g, ' ').replace(/^\s+/, '');
            var matchIdx = normSnippet.indexOf(needle);
            if (matchIdx === -1 || matchIdx > 16) {
              cfiValid = false;
            }
          }
        }
        if (cfiValid) {
          var maxOff = res.node.nodeValue ? res.node.nodeValue.length : 0;
          var startO = Math.max(0, Math.min(maxOff, res.offset));
          var r = nonWhitespaceRangeFromNodeOffset(sec, res.node, startO);
          var br = firstVisibleRectForRange(r);
          if (br) return br;
        }
      }
    }

    if (anchor.quoteExact) {
      var qRange = findQuoteRangeInSection(sec, anchor.quotePrefix || '', anchor.quoteExact, anchor.textOffset);
      var qr = firstVisibleRectForRange(qRange);
      if (qr) return qr;
    }

    if (typeof anchor.textOffset === 'number' && anchor.textOffset >= 0 && (anchor.textOffset > 0 || anchor.cfi || anchor.quoteExact)) {
      var oRange = rangeFromTextOffsetInSection(sec, anchor.textOffset, Math.max(1, (anchor.quoteExact || '').length || 6));
      if (oRange) {
        if (oRange.startContainer && oRange.startContainer.nodeType === 3) {
          var nwRange = nonWhitespaceRangeFromNodeOffset(sec, oRange.startContainer, oRange.startOffset);
          var nwr = firstVisibleRectForRange(nwRange);
          if (nwr) return nwr;
        }
        var or = firstVisibleRectForRange(oRange);
        if (or) return or;
      }
    }
    return null;
  }

  function resolveChapterIndexForTarget(target) {
    if (!target) return 0;
    if (target.chapterHref) {
      var byHref = chapterIndexForHref(target.chapterHref);
      if (byHref !== null) return byHref;
    }
    if (typeof target.chapterIndex === 'number') {
      return Math.max(0, Math.min(Math.max(0, state.spine.length - 1), target.chapterIndex));
    }
    return 0;
  }

  function restoreTargetPosition(target) {
    if (!target || !els.content) return false;
    if (target.type === 'element' && target.elementId) {
      var el = document.getElementById(target.elementId);
      if (!el) return false;
      if (state.prefs.layout === 'scroll') {
        state.ignoreScrollUntil = performance.now() + 180;
        el.scrollIntoView({ behavior: 'auto', block: 'start' });
        state.lastScrollY = window.scrollY || 0;
        return true;
      }
      var frameLeftE = els.frame.getBoundingClientRect().left;
      var targetEl = el.classList.contains('ac-chapter') ? (el.firstElementChild || el) : el;
      var elRect = targetEl.getBoundingClientRect();
      var colE;
      if (elRect.width > 0 || elRect.height > 0 || elRect.left !== 0) {
        colE = Math.max(0, Math.min(state.totalCols - 1, state.renderedLeftCol + Math.floor((elRect.left - frameLeftE + 6) / state.colStep)));
      } else {
        var parsedTarget = parseElementTarget(target.elementId);
        var ownerSec = el.closest ? el.closest('section.ac-chapter') : null;
        var ownerCh = parsedTarget.chapterIndex !== null ? parsedTarget.chapterIndex : (ownerSec ? chapterIndexForSection(ownerSec) : state.activeChapterIndex);
        colE = mountedStartCol(ownerCh);
      }
      state.spreadIndex = state.isSpread ? Math.floor(colE / 2) : colE;
      return true;
    }

    if (target.type === 'highlight' && target.highlightId) {
      var mark = els.content.querySelector('mark.ac-hl[data-hl-id="' + target.highlightId + '"]');
      if (!mark) {
        return target.fallback ? restoreTargetPosition(target.fallback) : false;
      }
      if (state.prefs.layout === 'scroll') {
        state.ignoreScrollUntil = performance.now() + 180;
        mark.scrollIntoView({ behavior: 'smooth', block: 'center' });
        state.lastScrollY = window.scrollY || 0;
      } else {
        var frameLeftH = els.frame.getBoundingClientRect().left;
        var colH = Math.max(0, Math.min(state.totalCols - 1, state.renderedLeftCol + Math.floor((mark.getBoundingClientRect().left - frameLeftH + 6) / state.colStep)));
        state.spreadIndex = state.isSpread ? Math.floor(colH / 2) : colH;
      }
      flashHighlight(target.highlightId);
      return true;
    }

    if (target.type === 'searchHit') {
      var secSH = mountedSection(target.chapterIndex);
      if (!secSH) return false;
      var sRange = findQuoteRangeInSection(secSH, target.matchPrefix || '', target.matchQuote || '', target.textOffset)
        || rangeFromTextOffsetInSection(secSH, target.textOffset || 0, (target.matchQuote || '').length || 1);
      if (sRange) {
        if (state.prefs.layout === 'scroll') {
          var sEl = sRange.startContainer.nodeType === 1 ? sRange.startContainer : sRange.startContainer.parentElement;
          if (sEl && sEl.scrollIntoView) {
            state.ignoreScrollUntil = performance.now() + 240;
            sEl.scrollIntoView({ behavior: 'auto', block: 'center' });
            state.lastScrollY = window.scrollY || 0;
          }
        } else {
          var frameLeftS = els.frame.getBoundingClientRect().left;
          var sr = firstVisibleRectForRange(sRange);
          if (sr && (sr.width > 0 || sr.height > 0)) {
            var colS = Math.max(0, Math.min(state.totalCols - 1, state.renderedLeftCol + Math.floor((sr.left - frameLeftS + 6) / state.colStep)));
            state.spreadIndex = state.isSpread ? Math.floor(colS / 2) : colS;
          } else {
            var chStartS = mountedStartCol(target.chapterIndex);
            state.spreadIndex = state.isSpread ? Math.floor(chStartS / 2) : chStartS;
          }
        }
        state.pendingSearchFlashRange = sRange;
        return true;
      }
      var chStartFallback = mountedStartCol(target.chapterIndex);
      state.spreadIndex = state.isSpread ? Math.floor(chStartFallback / 2) : chStartFallback;
      return true;
    }

    var chIdx = resolveChapterIndexForTarget(target);
    var sec = mountedSection(chIdx);
    if (!sec) return false;

    if (state.prefs.layout === 'scroll') {
      if (target.type === 'scrollOffset' && typeof target.offsetFromTop === 'number') {
        state.ignoreScrollUntil = performance.now() + 240;
        window.scrollTo(0, Math.max(0, Math.round(sec.offsetTop + target.offsetFromTop)));
        state.lastScrollY = window.scrollY || 0;
        return true;
      }
      if (target.type !== 'chapterFraction' && (target.cfi || target.quoteExact || (typeof target.textOffset === 'number' && target.textOffset > 0))) {
        var rectS = resolveRectForSemanticAnchor(sec, target);
        if (rectS) {
          var targetY = Math.max(0, Math.round((window.scrollY || 0) + rectS.top - scrollTopReadOffset()));
          state.ignoreScrollUntil = performance.now() + 240;
          window.scrollTo(0, targetY);
          state.lastScrollY = window.scrollY || 0;
          return true;
        }
      }
      var fracScroll = typeof target.chapterFraction === 'number' ? target.chapterFraction : 0;
      var y = sec.offsetTop + Math.round(Math.max(0, sec.offsetHeight - state.vh * 0.5) * fracScroll);
      state.ignoreScrollUntil = performance.now() + 240;
      window.scrollTo(0, Math.max(0, y));
      state.lastScrollY = window.scrollY || 0;
      return true;
    }

    var chStart = mountedStartCol(chIdx);
    var chCols = mountedColCount(chIdx);
    var chEnd = Math.max(chStart, Math.min(state.totalCols - 1, chStart + chCols - 1));

    if (target.edge === 'start') {
      state.spreadIndex = state.isSpread ? Math.floor(chStart / 2) : chStart;
      return true;
    }
    if (target.edge === 'end') {
      state.spreadIndex = state.isSpread ? Math.floor(chEnd / 2) : chEnd;
      return true;
    }

    if (target.type === 'chapterFraction') {
      var fCol = chStart + Math.round(Math.min(1, Math.max(0, target.chapterFraction || 0)) * Math.max(0, chCols - 1));
      fCol = Math.max(chStart, Math.min(chEnd, fCol));
      state.spreadIndex = state.isSpread ? Math.floor(fCol / 2) : fCol;
      return true;
    }

    var rect = resolveRectForSemanticAnchor(sec, target);
    if (rect && els.frame) {
      var frameLeft = els.frame.getBoundingClientRect().left;
      var col = state.renderedLeftCol + Math.floor((rect.left - frameLeft + 4) / state.colStep);
      col = Math.max(chStart, Math.min(chEnd, col));
      state.spreadIndex = state.isSpread ? Math.floor(col / 2) : col;
      return true;
    }

    var fallbackFrac = typeof target.chapterFraction === 'number' ? target.chapterFraction : 0;
    var fbCol = chStart + Math.round(Math.min(1, Math.max(0, fallbackFrac)) * Math.max(0, chCols - 1));
    fbCol = Math.max(chStart, Math.min(chEnd, fbCol));
    state.spreadIndex = state.isSpread ? Math.floor(fbCol / 2) : fbCol;
    return true;
  }

  function flashHighlight(hlId) {
    state.flashHlId = hlId;
    renderHighlightOverlay();
    setTimeout(function(){
      if (state.flashHlId === hlId) {
        state.flashHlId = null;
        renderHighlightOverlay();
      }
    }, 1500);
  }

  function flashSearchRange(range) {
    if (!els.selLayer || !range) return;
    var rects = range.getClientRects ? range.getClientRects() : [];
    var frag = document.createDocumentFragment();
    var bounds = visibleOverlayBounds();
    for (var i = 0; i < rects.length; i++) {
      var r = rects[i];
      if (r.width < 1 || r.height < 1) continue;
      if (r.right <= bounds.left + 1 || r.left >= bounds.right - 1) continue;
      var box = document.createElement('div');
      box.className = 'ac-search-rect';
      box.style.left = (r.left - 2).toFixed(1) + 'px';
      box.style.top = (r.top - 2).toFixed(1) + 'px';
      box.style.width = (r.width + 4).toFixed(1) + 'px';
      box.style.height = (r.height + 4).toFixed(1) + 'px';
      frag.appendChild(box);
    }
    els.selLayer.replaceChildren(frag);
    setTimeout(function(){
      if (els.selLayer) els.selLayer.replaceChildren();
    }, 2200);
  }

  function layoutContent(keepFraction) {
    var target = (typeof keepFraction === 'number') ? { legacyFraction: keepFraction } : null;
    layoutContentInternal(target);
  }

  function layoutContentWithAnchor(anchor) {
    layoutContentInternal(anchor);
  }

  function layoutContentInternal(restoreTarget) {
    ensureShell();
    if (!els.content) return;
    cancelFlip();
    var p = state.prefs;
    var paged = p.layout !== 'scroll';
    var vw = Math.max(320, window.innerWidth);
    var vh = Math.max(260, window.innerHeight);
    state.vw = vw;
    state.vh = vh;
    var spread = paged && p.layout === 'spread' && vw >= 980;
    state.isSpread = spread;
    document.documentElement.classList.toggle('ac-mode-paged', paged);
    document.documentElement.classList.toggle('ac-mode-scroll', !paged);

    refreshMountedChaptersList();
    var baseVMargin = p.verticalMargin || 96;
    var isIOS = document.documentElement.classList.contains('ac-ios');
    var rootStyle = getComputedStyle(document.documentElement);
    var cssSafeTop = parseInt(rootStyle.getPropertyValue('--ac-safe-top') || '0', 10) || state.safeTop || 0;
    var cssSafeBot = parseInt(rootStyle.getPropertyValue('--ac-safe-bottom') || '0', 10) || state.safeBot || 0;
    var cssSafeLeft = parseInt(rootStyle.getPropertyValue('--ac-safe-left') || '0', 10) || state.safeLeft || 0;
    var cssSafeRight = parseInt(rootStyle.getPropertyValue('--ac-safe-right') || '0', 10) || state.safeRight || 0;
    var sideSafeMax = isIOS ? Math.max(cssSafeLeft, cssSafeRight) : 0;

    if (!paged) {
      var scrollMargin = p.margin || 96;
      var scrollPadX = (vw < 740 ? (scrollMargin <= 70 ? 24 : (scrollMargin >= 120 ? 52 : 36)) : Math.max(40, Math.round(scrollMargin * 0.72))) + sideSafeMax;
      var baseBandS = Math.max(cssSafeTop, cssSafeBot, (isIOS || vw < 740) ? 44 : 36);
      var vExtraS = baseVMargin <= 70 ? 18 : (baseVMargin >= 120 ? 52 : 34);
      var scrollPadY = baseBandS + vExtraS;
      document.documentElement.style.setProperty('--ac-scroll-pad-x', scrollPadX + 'px');
      document.documentElement.style.setProperty('--ac-scroll-pad-y', scrollPadY + 'px');
      document.documentElement.style.setProperty('--ac-col-max-h', Math.max(240, vh - 120) + 'px');
      els.frame.removeAttribute('style');
      els.content.removeAttribute('style');
      state.spreadIndex = 0;
      state.spreadCount = 1;
      state.totalCols = 1;
      state.mountedMeta = state.chapters.map(function(sec){
        return { chapterIndex: chapterIndexForSection(sec), startCol: 0, colCount: 1, sec: sec };
      });
      if (restoreTarget && typeof restoreTarget.legacyFraction === 'number') {
        var maxY = Math.max(0, document.documentElement.scrollHeight - vh);
        state.ignoreScrollUntil = performance.now() + 240;
        window.scrollTo(0, Math.round(maxY * restoreTarget.legacyFraction));
        state.lastScrollY = window.scrollY || 0;
      } else if (restoreTarget) {
        state.ignoreScrollUntil = performance.now() + 240;
        restoreTargetPosition(restoreTarget);
        state.lastScrollY = window.scrollY || 0;
      }
      renderHighlightOverlay();
      reportMetrics();
      return;
    }

    var vExtra = baseVMargin <= 70 ? 12 : (baseVMargin >= 120 ? 38 : 24);
    var topY = 52 + vExtra;
    var botY = 44 + vExtra;
    if (isIOS || vw < 740) {
      var safeTop = cssSafeTop > 0 ? cssSafeTop : (vw < 740 ? (vh >= 780 ? 54 : 20) : 0);
      var safeBot = cssSafeBot > 0 ? cssSafeBot : (vw < 740 ? (vh >= 780 ? 34 : 0) : 0);
      var gapHud = baseVMargin <= 70 ? 8 : (baseVMargin >= 120 ? 36 : 20);
      topY = safeTop + 42 + gapHud;
      botY = safeBot + 50 + gapHud;
      if (els.topTitle) {
        els.topTitle.style.top = Math.round(safeTop + 15) + 'px';
        els.topTitle.style.padding = vw < 740 ? '0 64px' : ('0 ' + Math.max(120, sideSafeMax + 80) + 'px');
      }
      if (els.numLeft) {
        els.numLeft.style.bottom = Math.round(safeBot + 18) + 'px';
      }
      if (els.numRight) {
        els.numRight.style.bottom = Math.round(safeBot + 18) + 'px';
      }
    } else if (els.topTitle) {
      els.topTitle.style.padding = '0 160px';
    }
    var rawFrameH = Math.max(160, vh - topY - botY);
    var computedLH = els.content ? parseFloat(getComputedStyle(els.content).lineHeight) : NaN;
    var isLatinDoc = document.documentElement.classList.contains('ac-lang-latin');
    var baseLHLayout = (typeof p.lineHeight === 'number' && !isNaN(p.lineHeight)) ? p.lineHeight : 1.92;
    var fallbackLH = isLatinDoc ? Math.max(1.2, Math.min(2.4, Number((baseLHLayout - 0.22).toFixed(2)))) : baseLHLayout;
    var linePx = Math.max(12, (!isNaN(computedLH) && computedLH >= 12) ? computedLH : ((p.fontSize || 18) * fallbackLH));
    var linesFit = Math.max(4, Math.floor((rawFrameH - 2) / linePx));
    var frameH = Math.min(rawFrameH, Math.ceil(linesFit * linePx) + 2);
    var extraSlack = Math.max(0, rawFrameH - frameH);
    if (extraSlack > 0) {
      var addTop = Math.floor(extraSlack / 2);
      topY += addTop;
      botY += (extraSlack - addTop);
    }
    var baseMargin = p.margin || 86;
    var minSafePadX = sideSafeMax > 0 ? (sideSafeMax + 16) : 0;
    var padX, gap, colW, frameW;
    if (spread) {
      padX = Math.max(minSafePadX, Math.round(Math.max(40, Math.min(vw * 0.12, baseMargin * (vw / 1280)))));
      var usable = Math.max(360, vw - padX * 2);
      gap = Math.round(Math.max(68, Math.min(usable * 0.14, padX * 1.42)));
      if ((usable - gap) % 2 !== 0) gap += 1;
      colW = Math.max(180, (usable - gap) / 2);
      frameW = colW * 2 + gap;
    } else if (vw < 740) {
      var mobileMargin = baseMargin <= 70 ? 18 : (baseMargin >= 120 ? 36 : 22);
      padX = Math.max(minSafePadX, mobileMargin);
      colW = Math.max(180, vw - padX * 2);
      gap = 40;
      frameW = colW;
    } else {
      var availW = Math.max(220, vw - minSafePadX * 2);
      var targetCol = Math.min(680, availW - Math.max(minSafePadX > 0 ? 16 : 64, minSafePadX > 0 ? 16 : baseMargin));
      colW = Math.max(220, Math.min(availW, Math.round(targetCol)));
      padX = Math.max(minSafePadX, Math.floor((vw - colW) / 2));
      gap = 80;
      frameW = colW;
    }

    state.padX = padX;
    state.topY = topY;
    state.botY = botY;
    state.gap = gap;
    state.colW = colW;
    state.colStep = colW + gap;
    state.frameW = frameW;
    state.frameH = frameH;

    document.documentElement.style.setProperty('--ac-col-max-h', Math.max(120, frameH - 8) + 'px');

    els.frame.style.left = padX + 'px';
    els.frame.style.top = topY + 'px';
    els.frame.style.width = frameW + 'px';
    els.frame.style.height = frameH + 'px';

    var preservedSpread = state.spreadIndex;
    els.content.style.width = frameW + 'px';
    els.content.style.height = frameH + 'px';
    els.content.style.columnWidth = colW + 'px';
    els.content.style.columnGap = gap + 'px';
    els.content.style.transition = 'none';
    els.content.style.transform = 'translate3d(0, 0, 0)';
    state.renderedLeftCol = 0;
    state.spreadIndex = 0;

    clampWideElements(els.content, colW);

    var totalCols = computeTotalCols();
    state.totalCols = totalCols;
    state.spreadCount = spread ? Math.max(1, Math.ceil(totalCols / 2)) : totalCols;

    var frameLeft = els.frame.getBoundingClientRect().left;
    var mockColShift = detectMockColShift(frameLeft);
    var mountedStarts = [];
    var allZeroRects = true;
    for (var i = 0; i < state.chapters.length; i++) {
      var sec = state.chapters[i];
      var chIdx = chapterIndexForSection(sec);
      var anchorEl = sec.firstElementChild || sec;
      var r = anchorEl.getBoundingClientRect();
      var measuredLeft = r.left;
      var hasRect = (r.width > 0 || r.height > 0 || r.left !== 0);
      if (!hasRect) {
        var children = sec.querySelectorAll('*');
        for (var ci = 0; ci < children.length && ci < 24; ci++) {
          var cr = children[ci].getBoundingClientRect();
          if (cr && (cr.width > 0 || cr.height > 0 || cr.left !== 0)) {
            measuredLeft = cr.left;
            hasRect = true;
            break;
          }
        }
      }
      if (hasRect) allZeroRects = false;
      var startC = hasRect ? Math.max(0, Math.min(totalCols - 1, Math.round((measuredLeft - frameLeft) / state.colStep) + mockColShift)) : 0;
      mountedStarts.push({ chapterIndex: chIdx, startCol: startC, colCount: 1, sec: sec, hasRect: hasRect });
    }
    if (allZeroRects && mountedStarts.length > 1 && totalCols >= mountedStarts.length) {
      for (var d = 0; d < mountedStarts.length; d++) {
        mountedStarts[d].startCol = Math.min(totalCols - 1, Math.floor((d * totalCols) / mountedStarts.length));
      }
    }
    for (var k = 0; k < mountedStarts.length; k++) {
      var cur = mountedStarts[k];
      var nextStart = (k + 1 < mountedStarts.length) ? mountedStarts[k + 1].startCol : totalCols;
      cur.colCount = Math.max(1, nextStart - cur.startCol);
      var mEntry = state.mountedChapters.get(cur.chapterIndex);
      if (mEntry) {
        mEntry.startCol = cur.startCol;
        mEntry.colCount = cur.colCount;
      }
      if (cur.chapterIndex >= 0 && cur.chapterIndex < state.chapterColEstimates.length) {
        state.chapterColEstimates[cur.chapterIndex] = cur.colCount;
      }
    }
    state.mountedMeta = mountedStarts;
    state.chStartCol = mountedStarts.map(function(m){ return m.startCol; });

    if (restoreTarget && typeof restoreTarget.legacyFraction === 'number') {
      var targetColIdx = Math.round(restoreTarget.legacyFraction * Math.max(0, totalCols - 1));
      state.spreadIndex = spread ? Math.floor(targetColIdx / 2) : targetColIdx;
    } else if (restoreTarget) {
      restoreTargetPosition(restoreTarget);
    } else {
      state.spreadIndex = preservedSpread;
    }

    state.spreadIndex = Math.max(0, Math.min(state.spreadCount - 1, state.spreadIndex));
    var curLeft = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
    if (restoreTarget && restoreTarget.type === 'element' && restoreTarget.elementId) {
      var parsedEl = parseElementTarget(restoreTarget.elementId);
      state.activeChapterIndex = parsedEl.chapterIndex !== null ? parsedEl.chapterIndex : chapterForCol(curLeft);
    } else if (restoreTarget && typeof restoreTarget.chapterIndex === 'number' && !allZeroRects) {
      state.activeChapterIndex = chapterForCol(curLeft);
    } else if (restoreTarget && typeof restoreTarget.chapterIndex === 'number') {
      state.activeChapterIndex = restoreTarget.chapterIndex;
    } else {
      state.activeChapterIndex = chapterForCol(curLeft);
    }
    syncStaticSpread();
    reportMetrics();
    if (state.pendingSearchFlashRange) {
      var flashRange = state.pendingSearchFlashRange;
      state.pendingSearchFlashRange = null;
      flashSearchRange(flashRange);
    }
  }

  function relayoutPreservingAnchor(capturedAnchor) {
    if (state.flipping) {
      state.pendingRelayoutAnchor = capturedAnchor || state.pendingRelayoutAnchor || stableAnchorForRelayout();
      return;
    }
    var anchor = capturedAnchor || stableAnchorForRelayout();
    layoutContentWithAnchor(anchor);
  }

  function scheduleReflowPreservingAnchor(delayMs) {
    if (!state.pendingReflowAnchor) {
      state.pendingReflowAnchor = stableAnchorForRelayout();
    }
    if (state.flipping) {
      state.pendingRelayoutAnchor = state.pendingRelayoutAnchor || state.pendingReflowAnchor;
      return;
    }
    if (state.reflowTimer) clearTimeout(state.reflowTimer);
    state.reflowTimer = setTimeout(function(){
      state.reflowTimer = null;
      if (!els.content) { state.pendingReflowAnchor = null; return; }
      var anchor = state.pendingReflowAnchor;
      state.pendingReflowAnchor = null;
      if (state.flipping) {
        state.pendingRelayoutAnchor = state.pendingRelayoutAnchor || anchor;
        return;
      }
      if (state.prefs.layout === 'scroll' || Math.abs(els.content.scrollWidth - (state.lastScrollW || 0)) >= 2) {
        relayoutPreservingAnchor(anchor);
      }
    }, typeof delayMs === 'number' ? delayMs : 60);
  }

  function syncStaticSpread() {
    if (state.prefs.layout === 'scroll' || !els.content) return;
    clearSelOverlay();
    state.pendingReflowAnchor = null;
    var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
    state.renderedLeftCol = leftCol;
    var x = -leftCol * state.colStep;
    els.content.style.transition = 'none';
    els.content.style.transform = 'translate3d(' + x + 'px, 0, 0)';
    updatePageNumbers(leftCol);
    renderHighlightOverlay();
  }

  function updatePageNumbers(leftCol) {
    if (!els.numLeft || !els.numRight) return;
    var metrics = bookMetrics();
    var bookLeftPage = metrics.pageIndex;
    var bookTotalPages = metrics.pageCount;
    if (state.isSpread) {
      els.numLeft.style.left = (state.padX + state.colW / 2) + 'px';
      els.numLeft.textContent = String(bookLeftPage + 1);
      els.numLeft.style.display = 'block';
      var rightCol = leftCol + 1;
      if (rightCol < state.totalCols) {
        els.numRight.style.left = (state.vw - state.padX - state.colW / 2) + 'px';
        els.numRight.textContent = String(bookLeftPage + 2);
        els.numRight.style.display = 'block';
      } else {
        els.numRight.style.display = 'none';
      }
    } else {
      els.numLeft.style.left = (state.vw / 2) + 'px';
      els.numLeft.textContent = state.vw < 740 ? ((bookLeftPage + 1) + ' / ' + bookTotalPages) : String(bookLeftPage + 1);
      els.numLeft.style.display = 'block';
      els.numRight.style.display = 'none';
    }
  }

  function fetchChapter(idx) {
    if (idx < 0 || idx >= state.spine.length) return Promise.resolve(null);
    var cached = cacheGetChapter(idx);
    if (cached) return Promise.resolve(cached);
    if (state.inflightFetches.has(idx)) return state.inflightFetches.get(idx);
    var p;
    if (typeof customChapterFetcher === 'function') {
      p = Promise.resolve(customChapterFetcher(idx)).then(function(payload){
        state.inflightFetches.delete(idx);
        if (payload) cacheSetChapter(payload);
        return payload;
      }).catch(function(err){
        state.inflightFetches.delete(idx);
        throw err;
      });
    } else {
      p = fetch('acdian-epub://book/__acdian_chapter__/' + idx).then(function(res){
        if (!res.ok) throw new Error('HTTP ' + res.status);
        return res.json();
      }).then(function(payload){
        state.inflightFetches.delete(idx);
        if (payload) cacheSetChapter(payload);
        return payload;
      }).catch(function(err){
        state.inflightFetches.delete(idx);
        throw err;
      });
    }
    state.inflightFetches.set(idx, p);
    return p;
  }

  function buildSectionElement(payload) {
    var sec = document.createElement('section');
    var idx = payload.chapterIndex;
    sec.className = payload.isCover ? 'ac-chapter ac-cover-chapter' : 'ac-chapter';
    sec.id = 'ac-ch-' + idx;
    sec.setAttribute('data-chapter', String(idx));
    if (payload.href) sec.setAttribute('data-href', payload.href);
    sec.innerHTML = '<div class="ac-ch-anchor" id="ac-anchor-' + idx + '"></div>' + (payload.html || '');
    return sec;
  }

  function attachChapterMediaListeners(sec) {
    if (!sec) return;
    var imgs = sec.querySelectorAll('img');
    for (var i = 0; i < imgs.length; i++) {
      if (!imgs[i].complete) {
        imgs[i].addEventListener('load', function(){ scheduleReflowPreservingAnchor(120); }, { once: true });
        imgs[i].addEventListener('error', function(){ scheduleReflowPreservingAnchor(120); }, { once: true });
      }
    }
  }

  function removeChapterDOM(chIdx) {
    var existing = state.mountedChapters.get(chIdx);
    if (existing) {
      if (existing.sectionEl && existing.sectionEl.parentNode) {
        existing.sectionEl.parentNode.removeChild(existing.sectionEl);
      }
      if (existing.styleEl && existing.styleEl.parentNode) {
        existing.styleEl.parentNode.removeChild(existing.styleEl);
      }
      state.mountedChapters.delete(chIdx);
    } else {
      var domSec = document.getElementById('ac-ch-' + chIdx);
      if (domSec && domSec.parentNode) domSec.parentNode.removeChild(domSec);
      var domStyle = document.querySelector('style[data-ac-ch-css="' + chIdx + '"]');
      if (domStyle && domStyle.parentNode) domStyle.parentNode.removeChild(domStyle);
    }
  }

  function applyWindow(start, end, center, payloadsByIdx, restoreTarget) {
    ensureShell();
    if (!els.content) return;
    if (state.prefs.layout === 'scroll') {
      state.ignoreScrollUntil = performance.now() + 180;
    }
    var anchor = restoreTarget || (state.mountedChapters.has(center) ? captureSemanticAnchor() : { chapterIndex: center, edge: 'start' });

    var keys = Array.from(state.mountedChapters.keys());
    for (var i = 0; i < keys.length; i++) {
      var k = keys[i];
      if (k < start || k > end) {
        removeChapterDOM(k);
      }
    }
    var straySecs = els.content.querySelectorAll('section.ac-chapter');
    for (var s = 0; s < straySecs.length; s++) {
      var sIdx = chapterIndexForSection(straySecs[s]);
      if (sIdx < start || sIdx > end) {
        if (straySecs[s].parentNode) straySecs[s].parentNode.removeChild(straySecs[s]);
      }
    }
    var strayStyles = document.head ? document.head.querySelectorAll('style[data-ac-ch-css]') : [];
    for (var st = 0; st < strayStyles.length; st++) {
      var stIdx = parseInt(strayStyles[st].getAttribute('data-ac-ch-css') || '-1', 10);
      if (stIdx < start || stIdx > end) {
        if (strayStyles[st].parentNode) strayStyles[st].parentNode.removeChild(strayStyles[st]);
      }
    }

    var prevNode = null;
    for (var idx = start; idx <= end; idx++) {
      var mounted = state.mountedChapters.get(idx);
      var sec = mounted ? mounted.sectionEl : document.getElementById('ac-ch-' + idx);
      var styleEl = mounted ? mounted.styleEl : (document.head ? document.head.querySelector('style[data-ac-ch-css="' + idx + '"]') : null);
      var payload = payloadsByIdx[idx] || cacheGetChapter(idx);
      if (!sec && payload) {
        if (payload.scopedCSS && document.head && !styleEl) {
          styleEl = document.createElement('style');
          styleEl.setAttribute('data-ac-ch-css', String(idx));
          styleEl.textContent = payload.scopedCSS;
          document.head.appendChild(styleEl);
        }
        sec = buildSectionElement(payload);
        if (prevNode && prevNode.nextSibling) {
          els.content.insertBefore(sec, prevNode.nextSibling);
        } else if (!prevNode && els.content.firstChild) {
          els.content.insertBefore(sec, els.content.firstChild);
        } else {
          els.content.appendChild(sec);
        }
        attachChapterMediaListeners(sec);
      } else if (sec) {
        if (prevNode) {
          if (sec.previousElementSibling !== prevNode) {
            els.content.insertBefore(sec, prevNode.nextSibling);
          }
        } else if (els.content.firstElementChild !== sec) {
          els.content.insertBefore(sec, els.content.firstElementChild);
        }
      }
      if (sec) {
        var spEntry = spineEntryForChapter(idx);
        state.mountedChapters.set(idx, {
          index: idx,
          sectionEl: sec,
          styleEl: styleEl || null,
          href: (payload && payload.href) || (spEntry && spEntry.href) || sec.getAttribute('data-href') || '',
          startCol: mounted ? mounted.startCol : 0,
          colCount: mounted ? mounted.colCount : 1
        });
        prevNode = sec;
      }
    }

    state.windowRange = [start, end];
    state.activeChapterIndex = center;
    refreshMountedChaptersList();
    detectBookLanguage();
    renderAllHighlights();
    layoutContentWithAnchor(anchor);

    var prefetchIndices = [center + 1, center - 1, center + 2, center - 2];
    setTimeout(function(){
      for (var pi = 0; pi < prefetchIndices.length; pi++) {
        var pIdx = prefetchIndices[pi];
        if (pIdx >= 0 && pIdx < state.spine.length && !state.chapterCache.has(pIdx)) {
          fetchChapter(pIdx).catch(function(){});
        }
      }
    }, 30);

    var queued = state.pendingWindowTarget;
    state.pendingWindowTarget = null;
    if (queued !== null && queued !== center) {
      ensureWindow(queued, null);
    }
  }

  function ensureWindow(centerIndex, restoreTarget) {
    if (!state.spine.length) {
      if (restoreTarget) {
        layoutContentWithAnchor(restoreTarget);
      }
      return Promise.resolve();
    }
    var center = Math.max(0, Math.min(state.spine.length - 1, centerIndex));
    if (state.pendingWindowTarget !== null && state.pendingWindowTarget !== center) {
      state.pendingWindowTarget = null;
    }
    var start = Math.max(0, center - 1);
    var end = Math.min(state.spine.length - 1, center + 1);
    state.windowGeneration += 1;
    var gen = state.windowGeneration;

    var allMounted = true;
    for (var m = start; m <= end; m++) {
      if (!state.mountedChapters.has(m)) { allMounted = false; break; }
    }
    if (allMounted && state.windowRange[0] === start && state.windowRange[1] === end) {
      if (state.pendingWindowTarget === center) state.pendingWindowTarget = null;
      state.activeChapterIndex = center;
      if (restoreTarget) {
        layoutContentWithAnchor(restoreTarget);
      }
      return Promise.resolve();
    }

    var allCached = true;
    var payloadsByIdx = {};
    for (var i = start; i <= end; i++) {
      if (state.mountedChapters.has(i)) continue;
      var cached = cacheGetChapter(i);
      if (cached) {
        payloadsByIdx[i] = cached;
      } else {
        allCached = false;
      }
    }

    if (allCached) {
      applyWindow(start, end, center, payloadsByIdx, restoreTarget);
      return Promise.resolve();
    }

    var tasks = [];
    for (var j = start; j <= end; j++) {
      if (state.mountedChapters.has(j) || payloadsByIdx[j]) continue;
      (function(chIdx){
        tasks.push(fetchChapter(chIdx).then(function(payload){
          if (payload) {
            payloadsByIdx[chIdx] = payload;
          } else {
            var spEmpty = spineEntryForChapter(chIdx);
            payloadsByIdx[chIdx] = {
              chapterIndex: chIdx,
              href: (spEmpty && spEmpty.href) || '',
              title: (spEmpty && spEmpty.title) || '',
              isCover: false,
              scopedCSS: '',
              html: ''
            };
          }
        }).catch(function(){
          var spErr = spineEntryForChapter(chIdx);
          payloadsByIdx[chIdx] = {
            chapterIndex: chIdx,
            href: (spErr && spErr.href) || '',
            title: (spErr && spErr.title) || '',
            isCover: false,
            scopedCSS: '',
            html: ''
          };
        }));
      })(j);
    }

    return Promise.all(tasks).then(function(){
      if (gen !== state.windowGeneration) return;
      applyWindow(start, end, center, payloadsByIdx, restoreTarget);
    }).catch(function(){});
  }

  function scheduleWindowSlide(newActiveChapter) {
    if (state.windowSlideTimer) {
      clearTimeout(state.windowSlideTimer);
      state.windowSlideTimer = null;
    }
    var targetStart = Math.max(0, newActiveChapter - 1);
    var targetEnd = Math.min(Math.max(0, state.spine.length - 1), newActiveChapter + 1);
    if (state.windowRange[0] === targetStart && state.windowRange[1] === targetEnd) {
      state.activeChapterIndex = newActiveChapter;
      return;
    }
    if (state.flipping || state.slideTimer || state.slideDragging) {
      state.pendingWindowTarget = newActiveChapter;
      return;
    }
    state.windowSlideTimer = setTimeout(function(){
      state.windowSlideTimer = null;
      if (state.flipping || state.slideTimer || state.slideDragging) {
        state.pendingWindowTarget = newActiveChapter;
        return;
      }
      ensureWindow(newActiveChapter, null);
    }, 35);
  }

  function maybeSlideWindowAfterTurn() {
    if (state.prefs.layout === 'scroll' || !state.spine.length) return;
    var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
    var activeCh = chapterForCol(leftCol);
    if (state.flipping || state.slideTimer || state.slideDragging) {
      var targetStart = Math.max(0, activeCh - 1);
      var targetEnd = Math.min(Math.max(0, state.spine.length - 1), activeCh + 1);
      if (state.windowRange[0] !== targetStart || state.windowRange[1] !== targetEnd) {
        state.pendingWindowTarget = activeCh;
      }
      return;
    }
    if (activeCh !== state.activeChapterIndex) {
      state.activeChapterIndex = activeCh;
      scheduleWindowSlide(activeCh);
    } else if (state.pendingWindowTarget !== null) {
      var pending = state.pendingWindowTarget;
      state.pendingWindowTarget = null;
      scheduleWindowSlide(pending);
    }
  }

  function beginFlipSession(targetSpread, originSpread) {
    if (state.flipWatchdog) {
      clearTimeout(state.flipWatchdog);
      state.flipWatchdog = null;
    }
    state.flipSessionId += 1;
    state.flipping = true;
    state.flipOriginSpread = typeof originSpread === 'number' ? originSpread : state.spreadIndex;
    state.flipTargetSpread = targetSpread;
    state.flipStartedAt = performance.now();
    var sid = state.flipSessionId;
    state.flipWatchdog = setTimeout(function(){
      if (state.flipping && state.flipSessionId === sid) {
        cancelFlip();
      }
    }, 900);
    return sid;
  }

  function clearPendingSlide() {
    if (state.slideTimer) {
      clearTimeout(state.slideTimer);
      state.slideTimer = null;
    }
    if (state.slideEndHandler && els.content) {
      els.content.removeEventListener('transitionend', state.slideEndHandler);
    }
    state.slideEndHandler = null;
  }

  function cancelFlip(silent) {
    drag = null;
    state.slideDragging = false;
    clearPendingSlide();
    if (state.animFrame) { cancelAnimationFrame(state.animFrame); state.animFrame = 0; }
    if (state.flipWatchdog) { clearTimeout(state.flipWatchdog); state.flipWatchdog = null; }
    var wasFlipping = state.flipping;
    var canceledSid = state.flipSessionId;
    state.flipping = false;
    state.flipTargetSpread = null;
    state.flipOriginSpread = null;
    state.flipSessionId += 1;
    if (els.rig) els.rig.style.display = 'none';
    if (wasFlipping && !silent) {
      post({ type: 'curlCancel', sessionId: canceledSid });
    }
    if (state.pendingRelayoutAnchor) {
      var anchor = state.pendingRelayoutAnchor;
      state.pendingRelayoutAnchor = null;
      relayoutPreservingAnchor(anchor);
    }
  }

  function turnPage(delta, instant) {
    if (state.prefs.layout === 'scroll') {
      markUserNavigated();
      window.scrollBy({ top: Math.round(state.vh * 0.86) * (delta > 0 ? 1 : -1), behavior: instant ? 'auto' : 'smooth' });
      return;
    }
    var dir = delta > 0 ? 1 : -1;
    var baseSpread = (state.flipTargetSpread !== null) ? state.flipTargetSpread : state.spreadIndex;
    var target = baseSpread + dir;

    if (target < 0) {
      if (state.windowRange[0] > 0) {
        markUserNavigated();
        var prevCh = state.windowRange[0] - 1;
        cancelFlip();
        state.pendingWindowTarget = null;
        ensureWindow(prevCh, { chapterIndex: prevCh, edge: 'end' });
      }
      return;
    }
    if (target >= state.spreadCount) {
      if (state.windowRange[1] + 1 < state.spine.length) {
        markUserNavigated();
        var nextCh = state.windowRange[1] + 1;
        cancelFlip();
        state.pendingWindowTarget = null;
        ensureWindow(nextCh, { chapterIndex: nextCh, edge: 'start' });
      }
      return;
    }

    markUserNavigated();
    var now = performance.now();
    var isRapid = state.lastTurnAt > 0 && (now - state.lastTurnAt) < 260;
    state.lastTurnAt = now;

    if (instant || state.flipping || isRapid || state.prefs.animation === 'none') {
      hideHighlightPopover();
      clearSelOverlay();
      window.getSelection()?.removeAllRanges();
      if (state.flipping) {
        cancelFlip();
      }
      state.spreadIndex = target;
      syncStaticSpread();
      reportMetrics();
      maybeSlideWindowAfterTurn();
      return;
    }

    if (state.prefs.animation === 'slide') {
      hideHighlightPopover();
      clearSelOverlay();
      window.getSelection()?.removeAllRanges();
      clearPendingSlide();
      state.spreadIndex = target;
      var leftCol = state.isSpread ? target * 2 : target;
      state.renderedLeftCol = leftCol;
      if (els.hlLayer) els.hlLayer.replaceChildren();
      var slideDone = false;
      var finishSlide = function() {
        if (slideDone) return;
        slideDone = true;
        clearPendingSlide();
        els.content.style.transition = 'none';
        renderHighlightOverlay();
        reportMetrics();
        maybeSlideWindowAfterTurn();
      };
      state.slideEndHandler = function(e) {
        if (e && e.target !== els.content) return;
        finishSlide();
      };
      els.content.addEventListener('transitionend', state.slideEndHandler);
      state.slideTimer = setTimeout(finishSlide, 280);
      els.content.style.transition = 'transform 240ms cubic-bezier(0.22, 1, 0.36, 1)';
      els.content.style.transform = 'translate3d(' + (-leftCol * state.colStep) + 'px, 0, 0)';
      updatePageNumbers(leftCol);
      return;
    }

    hideHighlightPopover();
    clearSelOverlay();
    window.getSelection()?.removeAllRanges();
    var sid = beginFlipSession(target, baseSpread);
    post({
      type: 'curlTurn',
      forward: dir > 0,
      originSpread: baseSpread,
      targetSpread: target,
      isSpread: state.isSpread,
      isDark: !!state.prefs.dark,
      sessionId: sid
    });
  }

  window.acdianEpubCancelFlip = cancelFlip;

  window.acdianEpubPreviewSpread = function(target) {
    state.spreadIndex = Math.max(0, Math.min(state.spreadCount - 1, target));
    syncStaticSpread();
    if (state.userHasNavigated) {
      reportMetrics();
    }
  };

  window.acdianEpubSlideDrag = function(dx) {
    if (state.prefs.layout === 'scroll' || !els.content) return;
    var numDx = Number(dx) || 0;
    if (!state.slideDragging) {
      markUserNavigated();
      clearPendingSlide();
      hideHighlightPopover();
      clearSelOverlay();
      if (els.hlLayer) els.hlLayer.replaceChildren();
      state.slideDragging = true;
    }
    var canPrev = state.spreadIndex > 0 || state.windowRange[0] > 0;
    var canNext = (state.spreadIndex + 1 < state.spreadCount) || (state.windowRange[1] + 1 < state.spine.length);
    var effDx = numDx;
    if ((numDx > 0 && !canPrev) || (numDx < 0 && !canNext)) {
      effDx = numDx * 0.25;
    }
    var spreadPx = (state.isSpread ? 2 : 1) * state.colStep;
    if (effDx > spreadPx) effDx = spreadPx;
    if (effDx < -spreadPx) effDx = -spreadPx;
    var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
    var baseX = -leftCol * state.colStep;
    els.content.style.transition = 'none';
    els.content.style.transform = 'translate3d(' + (baseX + effDx) + 'px, 0, 0)';
  };

  window.acdianEpubSlideEnd = function(commit, delta) {
    if (state.prefs.layout === 'scroll' || !els.content) return;
    state.slideDragging = false;
    clearPendingSlide();
    var dir = delta > 0 ? 1 : (delta < 0 ? -1 : 0);
    var shouldCommit = !!commit && dir !== 0;
    var target = state.spreadIndex;
    if (shouldCommit) {
      var cand = state.spreadIndex + dir;
      if (cand < 0) {
        if (state.windowRange[0] > 0) {
          markUserNavigated();
          var prevCh = state.windowRange[0] - 1;
          state.pendingWindowTarget = null;
          ensureWindow(prevCh, { chapterIndex: prevCh, edge: 'end' });
          return;
        }
        shouldCommit = false;
      } else if (cand >= state.spreadCount) {
        if (state.windowRange[1] + 1 < state.spine.length) {
          markUserNavigated();
          var nextCh = state.windowRange[1] + 1;
          state.pendingWindowTarget = null;
          ensureWindow(nextCh, { chapterIndex: nextCh, edge: 'start' });
          return;
        }
        shouldCommit = false;
      } else {
        markUserNavigated();
        target = cand;
      }
    }
    state.spreadIndex = target;
    var leftCol = state.isSpread ? target * 2 : target;
    state.renderedLeftCol = leftCol;
    var slideDone = false;
    var finishSlide = function() {
      if (slideDone) return;
      slideDone = true;
      clearPendingSlide();
      els.content.style.transition = 'none';
      renderHighlightOverlay();
      if (shouldCommit) reportMetrics();
      maybeSlideWindowAfterTurn();
    };
    state.slideEndHandler = function(e) {
      if (e && e.target !== els.content) return;
      finishSlide();
    };
    els.content.addEventListener('transitionend', state.slideEndHandler);
    state.slideTimer = setTimeout(finishSlide, 280);
    els.content.style.transition = 'transform 240ms cubic-bezier(0.22, 1, 0.36, 1)';
    els.content.style.transform = 'translate3d(' + (-leftCol * state.colStep) + 'px, 0, 0)';
    if (shouldCommit) updatePageNumbers(leftCol);
  };

  window.acdianEpubFinishPan = function(commit, target, sessionId) {
    if (typeof sessionId === 'number' && sessionId !== state.flipSessionId) {
      return;
    }
    if (state.flipWatchdog) { clearTimeout(state.flipWatchdog); state.flipWatchdog = null; }
    var originSpread = state.flipOriginSpread !== null ? state.flipOriginSpread : state.spreadIndex;
    var destSpread = typeof target === 'number'
      ? target
      : (commit ? (state.flipTargetSpread !== null ? state.flipTargetSpread : state.spreadIndex) : originSpread);
    state.flipping = false;
    state.flipTargetSpread = null;
    state.flipOriginSpread = null;
    var clampedTarget = Math.max(0, Math.min(state.spreadCount - 1, destSpread));
    state.spreadIndex = clampedTarget;
    syncStaticSpread();
    if (commit) {
      markUserNavigated();
      reportMetrics();
      maybeSlideWindowAfterTurn();
      if (state.pendingRelayoutAnchor) {
        var a = state.pendingRelayoutAnchor;
        state.pendingRelayoutAnchor = null;
        if (clampedTarget !== originSpread) {
          relayoutPreservingAnchor(captureSemanticAnchor());
        } else {
          relayoutPreservingAnchor(a);
        }
      }
    } else {
      if (state.pendingRelayoutAnchor) {
        var a2 = state.pendingRelayoutAnchor;
        state.pendingRelayoutAnchor = null;
        relayoutPreservingAnchor(a2);
      }
      requestAnimationFrame(function(){
        requestAnimationFrame(function(){
          post({ type: 'panSettled' });
        });
      });
    }
  };

  window.acdianEpubFinishCurl = function(target, report, sessionId) {
    if (typeof sessionId === 'number' && sessionId !== state.flipSessionId) {
      return;
    }
    if (state.flipWatchdog) { clearTimeout(state.flipWatchdog); state.flipWatchdog = null; }
    var originSpread = state.flipOriginSpread;
    state.flipping = false;
    state.flipTargetSpread = null;
    state.flipOriginSpread = null;
    var clampedTarget = Math.max(0, Math.min(state.spreadCount - 1, target));
    state.spreadIndex = clampedTarget;
    syncStaticSpread();
    if (report) {
      markUserNavigated();
      reportMetrics();
    }
    maybeSlideWindowAfterTurn();
    if (state.pendingRelayoutAnchor) {
      var a = state.pendingRelayoutAnchor;
      state.pendingRelayoutAnchor = null;
      if (originSpread !== null && clampedTarget !== originSpread) {
        relayoutPreservingAnchor(captureSemanticAnchor());
      } else {
        relayoutPreservingAnchor(a);
      }
    }
    if (!report) {
      requestAnimationFrame(function(){
        requestAnimationFrame(function(){
          post({ type: 'panSettled' });
        });
      });
    }
  };

  function clearSelOverlay() {
    if (els.selLayer) els.selLayer.replaceChildren();
  }

  function visibleOverlayBounds() {
    if (state.prefs.layout !== 'scroll' && els.frame) {
      return els.frame.getBoundingClientRect();
    }
    return { left: -10, top: -10, right: state.vw + 10, bottom: state.vh + 10 };
  }

  function buildUniformRects(rawRects, fontSize, bounds) {
    var fs = fontSize || state.prefs.fontSize || 18;
    var filtered = [];
    for (var i = 0; i < rawRects.length; i++) {
      var r = rawRects[i];
      if (r.width < 1 || r.height < 1) continue;
      if (r.right <= bounds.left + 1 || r.left >= bounds.right - 1) continue;
      if (r.bottom <= bounds.top + 1 || r.top >= bounds.bottom - 1) continue;
      filtered.push({
        left: Math.max(bounds.left, r.left),
        right: Math.min(bounds.right, r.right),
        top: r.top,
        bottom: r.bottom,
        midY: (r.top + r.bottom) * 0.5
      });
    }
    filtered.sort(function(a, b) {
      if (Math.abs(a.midY - b.midY) >= fs * 0.45) return a.midY - b.midY;
      return a.left - b.left;
    });
    var merged = [];
    for (var j = 0; j < filtered.length; j++) {
      var cur = filtered[j];
      var prev = merged.length ? merged[merged.length - 1] : null;
      if (prev && Math.abs(prev.midY - cur.midY) < fs * 0.48 && cur.left <= prev.right + 6) {
        prev.left = Math.min(prev.left, cur.left);
        prev.right = Math.max(prev.right, cur.right);
        prev.top = Math.min(prev.top, cur.top);
        prev.bottom = Math.max(prev.bottom, cur.bottom);
        prev.midY = (prev.top + prev.bottom) * 0.5;
      } else {
        merged.push(cur);
      }
    }
    var padX = 2;
    var padY = 1;
    var out = [];
    for (var k = 0; k < merged.length; k++) {
      var m = merged[k];
      var mh = m.bottom - m.top;
      var gh = Math.min(mh, fs * 1.06);
      var midY = mh > fs * 1.08 ? (m.top + mh * 0.52) : m.midY;
      var top = midY - gh * 0.5 - padY;
      var bottom = midY + gh * 0.5 + padY;
      if (out.length) {
        var last = out[out.length - 1];
        var sameCol = Math.abs((m.left + m.right) * 0.5 - (last.left + last.width * 0.5)) < Math.max(120, state.colW * 0.85);
        if (sameCol && top < last.top + last.height + 1) {
          top = last.top + last.height + 1;
          if (bottom < top + 2) bottom = top + 2;
        }
      }
      out.push({
        left: m.left - padX,
        top: top,
        width: (m.right - m.left) + padX * 2,
        height: bottom - top
      });
    }
    return out;
  }

  function activeSelectionRects(bounds) {
    var sel = window.getSelection && window.getSelection();
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) return [];
    var range = sel.getRangeAt(0);
    var startEl = range.startContainer.nodeType === 1 ? range.startContainer : range.startContainer.parentElement;
    if (!startEl || !startEl.closest || !startEl.closest('#ac-epub-content')) return [];
    var raw = range.getClientRects ? range.getClientRects() : [];
    var out = [];
    for (var i = 0; i < raw.length; i++) {
      var r = raw[i];
      if (r.width < 1 || r.height < 1) continue;
      if (r.right <= bounds.left + 1 || r.left >= bounds.right - 1) continue;
      if (r.bottom <= bounds.top + 1 || r.top >= bounds.bottom - 1) continue;
      out.push({
        left: Math.max(bounds.left, r.left) - 3,
        right: Math.min(bounds.right, r.right) + 3,
        top: r.top,
        bottom: r.bottom
      });
    }
    return out;
  }

  function subtractSelectionRects(boxes, selRects) {
    if (!selRects || !selRects.length) return boxes;
    var out = [];
    for (var i = 0; i < boxes.length; i++) {
      var bx = boxes[i];
      var bTop = bx.top;
      var bBot = bx.top + bx.height;
      var segs = [[bx.left, bx.left + bx.width]];
      for (var j = 0; j < selRects.length; j++) {
        var sr = selRects[j];
        var vOverlap = Math.min(bBot, sr.bottom) - Math.max(bTop, sr.top);
        if (vOverlap <= 2) continue;
        var nextSegs = [];
        for (var k = 0; k < segs.length; k++) {
          var sL = segs[k][0];
          var sR = segs[k][1];
          if (sr.right <= sL || sr.left >= sR) {
            nextSegs.push([sL, sR]);
          } else {
            if (sr.left > sL + 2) nextSegs.push([sL, sr.left]);
            if (sr.right < sR - 2) nextSegs.push([sr.right, sR]);
          }
        }
        segs = nextSegs;
        if (!segs.length) break;
      }
      for (var m = 0; m < segs.length; m++) {
        var w = segs[m][1] - segs[m][0];
        if (w >= 2) {
          out.push({ left: segs[m][0], top: bx.top, width: w, height: bx.height });
        }
      }
    }
    return out;
  }

  function renderHighlightOverlay() {
    if (!els.hlLayer || !els.content) return;
    var marks = els.content.querySelectorAll('mark.ac-hl');
    if (!marks.length) {
      els.hlLayer.replaceChildren();
      return;
    }
    var bounds = visibleOverlayBounds();
    var selRects = activeSelectionRects(bounds);
    var groups = {};
    var order = [];
    for (var i = 0; i < marks.length; i++) {
      var mk = marks[i];
      var hid = mk.getAttribute('data-hl-id') || ('_' + i);
      if (!groups[hid]) {
        var fs = parseFloat(getComputedStyle(mk).fontSize) || state.prefs.fontSize || 18;
        groups[hid] = { id: hid, fs: fs, rects: [] };
        order.push(groups[hid]);
      }
      var rects = mk.getClientRects();
      for (var j = 0; j < rects.length; j++) groups[hid].rects.push(rects[j]);
    }
    var frag = document.createDocumentFragment();
    for (var g = 0; g < order.length; g++) {
      var grp = order[g];
      var boxes = subtractSelectionRects(buildUniformRects(grp.rects, grp.fs, bounds), selRects);
      var isFlash = state.flashHlId && state.flashHlId === grp.id;
      for (var b = 0; b < boxes.length; b++) {
        var bx = boxes[b];
        var div = document.createElement('div');
        div.className = isFlash ? 'ac-hl-rect ac-hl-flash' : 'ac-hl-rect';
        div.style.left = bx.left.toFixed(1) + 'px';
        div.style.top = bx.top.toFixed(1) + 'px';
        div.style.width = bx.width.toFixed(1) + 'px';
        div.style.height = bx.height.toFixed(1) + 'px';
        frag.appendChild(div);
      }
    }
    els.hlLayer.replaceChildren(frag);
  }

  var hadActiveSelection = false;
  var lastSelectionClearedAt = 0;
  function setActiveSelectionState(active) {
    var next = !!active;
    if (hadActiveSelection === next) return false;
    if (hadActiveSelection && !next) {
      lastSelectionClearedAt = performance.now();
    }
    hadActiveSelection = next;
    post({ type: 'selectionState', active: next });
    return true;
  }

  function renderSelOverlay() {
    var sel = window.getSelection && window.getSelection();
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) {
      if (state.pendingSel) hideHighlightPopover();
      if (setActiveSelectionState(false)) {
        renderHighlightOverlay();
      }
      return;
    }
    var range = sel.getRangeAt(0);
    var startEl = range.startContainer.nodeType === 1 ? range.startContainer : range.startContainer.parentElement;
    if (!startEl || !startEl.closest || !startEl.closest('#ac-epub-content')) {
      if (setActiveSelectionState(false)) {
        renderHighlightOverlay();
      }
      return;
    }
    setActiveSelectionState(true);
    var jumped = false;
    if (state.prefs.layout !== 'scroll' && els.frame) {
      var rr = range.getBoundingClientRect();
      var fb = els.frame.getBoundingClientRect();
      if (rr.width > 0 && rr.height > 0 && (rr.right < fb.left + 2 || rr.left > fb.right - 2)) {
        var curLeftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
        var deltaCols = Math.floor((rr.left - fb.left + 6) / state.colStep);
        var targetCol = Math.max(0, Math.min(state.totalCols - 1, curLeftCol + deltaCols));
        var targetSpread = state.isSpread ? Math.floor(targetCol / 2) : targetCol;
        if (targetSpread !== state.spreadIndex) {
          state.spreadIndex = targetSpread;
          var x = -(state.isSpread ? targetSpread * 2 : targetSpread) * state.colStep;
          els.content.style.transition = 'none';
          els.content.style.transform = 'translate3d(' + x + 'px, 0, 0)';
          updatePageNumbers(state.isSpread ? targetSpread * 2 : targetSpread);
          renderHighlightOverlay();
          reportMetrics();
          jumped = true;
        }
      }
    }
    if (!jumped && els.content && els.content.querySelector('mark.ac-hl')) {
      renderHighlightOverlay();
    }
  }

  window.acdianEpubHighlightSelection = function() {
    var s = window.getSelection && window.getSelection();
    if (!s || s.isCollapsed || s.rangeCount === 0) return false;
    var info = chapterOffsetsForRange(s.getRangeAt(0));
    if (!info || !info.text.trim().length) return false;
    s.removeAllRanges();
    setActiveSelectionState(false);
    clearSelOverlay();
    hideHighlightPopover();
    post({
      type: 'highlightAdd',
      chapterIndex: info.chapterIndex,
      chapterHref: info.chapterHref || '',
      textAnchor: info.textAnchor || '',
      startOffset: info.startOffset,
      endOffset: info.endOffset,
      contextPrefix: info.contextPrefix || '',
      pageNumber: info.pageNumber,
      text: info.text,
      color: 'pink',
      note: ''
    });
    return true;
  };

  document.addEventListener('selectionchange', renderSelOverlay);

  function hideHighlightPopover() {
    state.pendingSel = null;
    state.activeHlId = null;
    if (els.hlPop) els.hlPop.style.display = 'none';
  }

  function positionPopover(rect) {
    if (!els.hlPop || !rect) return;
    els.hlPop.style.display = 'flex';
    var pw = els.hlPop.offsetWidth || 220;
    var ph = els.hlPop.offsetHeight || 38;
    var left = Math.max(14, Math.min(state.vw - pw - 14, rect.left + rect.width / 2 - pw / 2));
    var top = rect.top - ph - 10;
    if (top < 14) top = Math.min(state.vh - ph - 14, rect.bottom + 10);
    els.hlPop.style.left = Math.round(left) + 'px';
    els.hlPop.style.top = Math.round(top) + 'px';
  }

  function chapterOffsetsForRange(range) {
    var startNode = range.startContainer;
    var el = startNode.nodeType === 1 ? startNode : startNode.parentElement;
    var sec = el && el.closest ? el.closest('section.ac-chapter') : null;
    if (!sec) return null;
    var endEl = range.endContainer.nodeType === 1 ? range.endContainer : range.endContainer.parentElement;
    var endSec = endEl && endEl.closest ? endEl.closest('section.ac-chapter') : null;
    if (endSec !== sec) return null;
    var chIdx = parseInt(sec.getAttribute('data-chapter') || '0', 10);
    var sp = spineEntryForChapter(chIdx);
    var chHref = (sp && sp.href) || sec.getAttribute('data-href') || '';
    var pre = document.createRange();
    pre.selectNodeContents(sec);
    pre.setEnd(range.startContainer, range.startOffset);
    var preText = pre.toString();
    var startOff = preText.length;
    var text = range.toString();
    var endOff = startOff + text.length;
    var block = el && el.closest ? el.closest('p, li, blockquote, div') : sec;
    var prefixRaw = '';
    if (block && sec.contains(block)) {
      var pRange = document.createRange();
      pRange.selectNodeContents(block);
      pRange.setEnd(range.startContainer, range.startOffset);
      prefixRaw = pRange.toString();
    } else {
      prefixRaw = preText.slice(-16);
    }
    prefixRaw = prefixRaw.replace(/[\r\n]+/g, ' ').replace(/^\s+/, '');
    var lastStop = Math.max(prefixRaw.lastIndexOf('。'), prefixRaw.lastIndexOf('！'), prefixRaw.lastIndexOf('？'), prefixRaw.lastIndexOf('. '), prefixRaw.lastIndexOf('! '), prefixRaw.lastIndexOf('? '));
    if (lastStop >= 0) prefixRaw = prefixRaw.slice(lastStop + 1).replace(/^\s+/, '');
    if (prefixRaw.length > 10) prefixRaw = prefixRaw.slice(-10);
    var rect = range.getBoundingClientRect();
    var metrics = bookMetrics();
    var pageNum = metrics.pageIndex + 1;
    if (state.isSpread && rect && rect.left + rect.width / 2 >= state.vw / 2) {
      pageNum += 1;
    }
    var cfi = cfiPathForNode(sec, range.startContainer, range.startOffset);
    return {
      chapterIndex: chIdx,
      chapterHref: chHref,
      textAnchor: 'ch:' + chHref + '|cfi:' + cfi + '|off:' + startOff,
      startOffset: startOff,
      endOffset: endOff,
      contextPrefix: prefixRaw,
      text: text,
      pageNumber: pageNum,
      rect: rect
    };
  }

  function unwrapAllHighlights() {
    if (!els.content) return;
    var marks = els.content.querySelectorAll('mark.ac-hl');
    for (var i = 0; i < marks.length; i++) {
      var m = marks[i];
      var parent = m.parentNode;
      if (!parent) continue;
      while (m.firstChild) parent.insertBefore(m.firstChild, m);
      parent.removeChild(m);
      parent.normalize();
    }
  }

  function sectionFullText(sec) {
    var walker = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT, null);
    var out = '';
    var node;
    while ((node = walker.nextNode())) {
      out += node.nodeValue || '';
    }
    return out;
  }

  function resolveHighlightOffsets(fullText, h) {
    var len = fullText.length;
    var s = typeof h.startOffset === 'number' ? h.startOffset : 0;
    var e = typeof h.endOffset === 'number' ? h.endOffset : 0;
    var quote = typeof h.text === 'string' ? h.text : '';
    if (s >= 0 && e > s && e <= len) {
      if (!quote || fullText.slice(s, e) === quote) {
        return { start: s, end: e };
      }
    }
    if (!quote) {
      if (s >= 0 && e > s && e <= len) return { start: s, end: e };
      return null;
    }
    var prefix = typeof h.contextPrefix === 'string' ? h.contextPrefix : '';
    if (prefix) {
      var combined = prefix + quote;
      var cIdx = fullText.indexOf(combined);
      if (cIdx >= 0) {
        var startC = cIdx + prefix.length;
        return { start: startC, end: startC + quote.length };
      }
    }
    var bestIdx = -1;
    var bestDist = Infinity;
    var searchPos = 0;
    while (searchPos <= len - quote.length) {
      var idx = fullText.indexOf(quote, searchPos);
      if (idx < 0) break;
      var dist = Math.abs(idx - s);
      if (dist < bestDist) {
        bestDist = dist;
        bestIdx = idx;
      }
      searchPos = idx + 1;
    }
    if (bestIdx >= 0) {
      return { start: bestIdx, end: bestIdx + quote.length };
    }
    return null;
  }

  function flattenHighlightSpans(spans) {
    if (!spans.length) return [];
    var points = [];
    for (var i = 0; i < spans.length; i++) {
      points.push(spans[i].start, spans[i].end);
    }
    points.sort(function(a, b){ return a - b; });
    var unique = [];
    for (var j = 0; j < points.length; j++) {
      if (!unique.length || points[j] !== unique[unique.length - 1]) {
        unique.push(points[j]);
      }
    }
    var flat = [];
    for (var k = 0; k + 1 < unique.length; k++) {
      var segStart = unique[k];
      var segEnd = unique[k + 1];
      if (segEnd <= segStart) continue;
      var winner = null;
      for (var m = 0; m < spans.length; m++) {
        if (spans[m].start <= segStart && spans[m].end >= segEnd) {
          winner = spans[m];
        }
      }
      if (!winner) continue;
      var prev = flat.length ? flat[flat.length - 1] : null;
      if (prev && prev.end === segStart && prev.id === winner.id) {
        prev.end = segEnd;
      } else {
        flat.push({ start: segStart, end: segEnd, id: winner.id });
      }
    }
    return flat;
  }

  function wrapDisjointSegmentsInSection(sec, flatSpans) {
    if (!flatSpans.length) return;
    var walker = document.createTreeWalker(sec, NodeFilter.SHOW_TEXT, null);
    var pos = 0;
    var ops = [];
    var spanIdx = 0;
    var node;
    while ((node = walker.nextNode()) && spanIdx < flatSpans.length) {
      var len = node.nodeValue ? node.nodeValue.length : 0;
      var nextPos = pos + len;
      while (spanIdx < flatSpans.length && flatSpans[spanIdx].end <= pos) {
        spanIdx += 1;
      }
      var curIdx = spanIdx;
      while (curIdx < flatSpans.length && flatSpans[curIdx].start < nextPos) {
        var sp = flatSpans[curIdx];
        var s = Math.max(0, sp.start - pos);
        var e = Math.min(len, sp.end - pos);
        if (e > s) {
          ops.push({ node: node, s: s, e: e, id: sp.id });
        }
        if (sp.end <= nextPos) {
          curIdx += 1;
        } else {
          break;
        }
      }
      pos = nextPos;
    }
    for (var i = ops.length - 1; i >= 0; i--) {
      var seg = ops[i];
      var target = seg.node;
      if (seg.e < target.nodeValue.length) target.splitText(seg.e);
      if (seg.s > 0) target = target.splitText(seg.s);
      if (!target.nodeValue) continue;
      var mark = document.createElement('mark');
      mark.className = 'ac-hl';
      mark.setAttribute('data-hl-id', seg.id);
      mark.setAttribute('data-color', 'pink');
      target.parentNode.insertBefore(mark, target);
      mark.appendChild(target);
    }
  }

  function renderHighlightsForChapter(chIdx) {
    var sec = mountedSection(chIdx);
    if (!sec) return;
    var chapterList = [];
    for (var i = 0; i < state.highlights.length; i++) {
      var h = state.highlights[i];
      var targetIdx = h.chapterHref ? chapterIndexForHref(h.chapterHref) : null;
      var matchesCh = (targetIdx !== null ? targetIdx === chIdx : h.chapterIndex === chIdx);
      if (matchesCh) chapterList.push(h);
    }
    if (!chapterList.length) return;
    var fullText = sectionFullText(sec);
    var resolved = [];
    for (var j = 0; j < chapterList.length; j++) {
      var item = chapterList[j];
      var range = resolveHighlightOffsets(fullText, item);
      if (range && range.end > range.start) {
        resolved.push({ start: range.start, end: range.end, id: item.id });
      }
    }
    wrapDisjointSegmentsInSection(sec, flattenHighlightSpans(resolved));
  }

  function renderAllHighlights() {
    unwrapAllHighlights();
    var byChapter = {};
    for (var i = 0; i < state.highlights.length; i++) {
      var h = state.highlights[i];
      var targetIdx = h.chapterHref ? chapterIndexForHref(h.chapterHref) : null;
      var chIdx = targetIdx !== null ? targetIdx : h.chapterIndex;
      if (!byChapter[chIdx]) byChapter[chIdx] = [];
      byChapter[chIdx].push(h);
    }
    var keys = Object.keys(byChapter);
    for (var k = 0; k < keys.length; k++) {
      var cIdx = parseInt(keys[k], 10);
      var sec = mountedSection(cIdx);
      if (!sec) continue;
      var fullText = sectionFullText(sec);
      var list = byChapter[keys[k]];
      var resolved = [];
      for (var j = 0; j < list.length; j++) {
        var item = list[j];
        var range = resolveHighlightOffsets(fullText, item);
        if (range && range.end > range.start) {
          resolved.push({ start: range.start, end: range.end, id: item.id });
        }
      }
      wrapDisjointSegmentsInSection(sec, flattenHighlightSpans(resolved));
    }
    renderHighlightOverlay();
  }

  window.acdianEpubSetHighlights = function(list) {
    ensureShell();
    var hasContent = state.chapters.length > 0 && state.initialReadyPosted;
    var anchor = hasContent ? stableAnchorForRelayout() : null;
    state.highlights = Array.isArray(list) ? list : [];
    renderAllHighlights();
    if (hasContent && anchor) {
      if (els.content && state.prefs.layout !== 'scroll' && Math.abs(els.content.scrollWidth - (state.lastScrollW || 0)) >= 2) {
        relayoutPreservingAnchor(anchor);
      } else if (!state.userHasNavigated && state.pinnedRestoreTarget && state.pinnedRestoreTarget.type === 'highlight') {
        relayoutPreservingAnchor(anchor);
      }
      if (state.userHasNavigated) {
        var refreshed = captureSemanticAnchor();
        if (refreshed && (refreshed.cfi || refreshed.quoteExact || refreshed.chapterFraction > 0 || refreshed.chapterIndex > 0)) {
          state.lastAnchor = refreshed;
        }
      }
    }
  };

  window.acdianEpubJumpHighlight = function(hlId, optChapterIndex) {
    ensureShell();
    cancelFlip();
    if (!hlId) return;
    markUserNavigated();
    var targetCh = typeof optChapterIndex === 'number' ? optChapterIndex : null;
    if (targetCh === null) {
      for (var i = 0; i < state.highlights.length; i++) {
        if (state.highlights[i].id === hlId) {
          var h = state.highlights[i];
          var byHref = h.chapterHref ? chapterIndexForHref(h.chapterHref) : null;
          targetCh = byHref !== null ? byHref : h.chapterIndex;
          break;
        }
      }
    }
    if (targetCh !== null && !state.mountedChapters.has(targetCh)) {
      ensureWindow(targetCh, { type: 'highlight', highlightId: hlId });
      return;
    }
    var mark = els.content && els.content.querySelector('mark.ac-hl[data-hl-id="' + hlId + '"]');
    if (!mark) return;
    if (state.prefs.layout === 'scroll') {
      state.ignoreScrollUntil = performance.now() + 240;
      mark.scrollIntoView({ behavior: 'smooth', block: 'center' });
      state.lastScrollY = window.scrollY || 0;
      reportMetrics();
    } else {
      els.content.style.transition = 'none';
      els.content.style.transform = 'translate3d(0, 0, 0)';
      state.renderedLeftCol = 0;
      var frameLeft = els.frame.getBoundingClientRect().left;
      var col = Math.max(0, Math.min(state.totalCols - 1, Math.floor((mark.getBoundingClientRect().left - frameLeft + 6) / state.colStep)));
      state.spreadIndex = state.isSpread ? Math.floor(col / 2) : col;
      syncStaticSpread();
      reportMetrics();
      maybeSlideWindowAfterTurn();
    }
    flashHighlight(hlId);
  };

  window.acdianEpubJumpSearchHit = function(chapterIndex, matchQuote, matchPrefix, textOffset) {
    ensureShell();
    cancelFlip();
    markUserNavigated();
    var targetCh = Math.max(0, Math.min(Math.max(0, state.spine.length - 1), Number(chapterIndex) || 0));
    var target = {
      type: 'searchHit',
      chapterIndex: targetCh,
      matchQuote: matchQuote || '',
      matchPrefix: matchPrefix || '',
      textOffset: Number(textOffset) || 0
    };
    if (!state.mountedChapters.has(targetCh)) {
      ensureWindow(targetCh, target);
      return;
    }
    els.content.style.transition = 'none';
    els.content.style.transform = 'translate3d(0, 0, 0)';
    state.renderedLeftCol = 0;
    restoreTargetPosition(target);
    syncStaticSpread();
    reportMetrics();
    if (state.pendingSearchFlashRange) {
      var flashRange = state.pendingSearchFlashRange;
      state.pendingSearchFlashRange = null;
      flashSearchRange(flashRange);
    }
  };

  function uiLabel(key, fallback) {
    return (state.prefs.ui && state.prefs.ui[key]) || fallback;
  }

  function showSelectionPopover(selInfo) {
    if ('ontouchstart' in window) return;
    state.pendingSel = selInfo;
    state.activeHlId = null;
    var pop = els.hlPop;
    if (!pop) return;
    pop.innerHTML =
      '<div class="ac-hl-row">' +
        '<button class="ac-hl-btn" data-act="highlight">' + uiLabel('highlight', 'Highlight') + '</button>' +
        '<span class="ac-hl-sep"></span>' +
        '<button class="ac-hl-btn" data-act="copy">' + uiLabel('copy', 'Copy') + '</button>' +
      '</div>';
    positionPopover(selInfo.rect);
  }

  function showExistingHighlightPopover(hlId, rect) {
    var exists = false;
    for (var i = 0; i < state.highlights.length; i++) {
      if (state.highlights[i].id === hlId) { exists = true; break; }
    }
    if (!exists) return;
    state.pendingSel = null;
    state.activeHlId = hlId;
    var pop = els.hlPop;
    if (!pop) return;
    pop.innerHTML =
      '<div class="ac-hl-row">' +
        '<button class="ac-hl-btn" data-act="copy">' + uiLabel('copy', 'Copy') + '</button>' +
        '<span class="ac-hl-sep"></span>' +
        '<button class="ac-hl-btn danger" data-act="delete">' + uiLabel('delete', 'Delete') + '</button>' +
      '</div>';
    positionPopover(rect);
  }

  var lastPopoverDismissedAt = 0;

  function isHighlightPopoverVisible() {
    return !!(els.hlPop && (els.hlPop.style.display === 'flex' || els.hlPop.style.display === 'block'));
  }

  function hasActiveHighlightSelection() {
    if (isHighlightPopoverVisible()) return true;
    var sel = window.getSelection && window.getSelection();
    return !!(sel && !sel.isCollapsed && sel.rangeCount > 0);
  }

  function dismissPopoverOutside(e) {
    if (els.hlPop && els.hlPop.contains(e.target)) {
      e.stopPropagation();
      return;
    }
    if (isHighlightPopoverVisible()) {
      lastPopoverDismissedAt = performance.now();
      hideHighlightPopover();
    }
  }
  document.addEventListener('mousedown', dismissPopoverOutside, true);
  document.addEventListener('touchstart', dismissPopoverOutside, { capture: true, passive: true });

  document.addEventListener('click', function(e){
    if (els.hlPop && els.hlPop.contains(e.target)) {
      var dot = e.target.closest && e.target.closest('.ac-hl-dot');
      if (dot) {
        var color = 'pink';
        if (state.pendingSel) {
          var info = state.pendingSel;
          window.getSelection()?.removeAllRanges();
          hideHighlightPopover();
          post({
            type: 'highlightAdd',
            chapterIndex: info.chapterIndex,
            chapterHref: info.chapterHref || '',
            textAnchor: info.textAnchor || '',
            startOffset: info.startOffset,
            endOffset: info.endOffset,
            contextPrefix: info.contextPrefix || '',
            pageNumber: info.pageNumber,
            text: info.text,
            color: color,
            note: ''
          });
        } else if (state.activeHlId) {
          var curId = state.activeHlId;
          var inp = els.hlPop.querySelector('.ac-hl-note-input');
          post({ type: 'highlightUpdate', id: curId, color: color, note: inp ? inp.value : '' });
          hideHighlightPopover();
        }
        return;
      }
      var btn = e.target.closest && e.target.closest('.ac-hl-btn');
      if (btn) {
        var act = btn.getAttribute('data-act');
        if (act === 'highlight' && state.pendingSel) {
          var infoH = state.pendingSel;
          window.getSelection()?.removeAllRanges();
          hideHighlightPopover();
          post({
            type: 'highlightAdd',
            chapterIndex: infoH.chapterIndex,
            chapterHref: infoH.chapterHref || '',
            textAnchor: infoH.textAnchor || '',
            startOffset: infoH.startOffset,
            endOffset: infoH.endOffset,
            contextPrefix: infoH.contextPrefix || '',
            pageNumber: infoH.pageNumber,
            text: infoH.text,
            color: 'pink',
            note: ''
          });
        } else if (act === 'copy' && state.pendingSel) {
          post({ type: 'copyText', text: state.pendingSel.text });
          window.getSelection()?.removeAllRanges();
          hideHighlightPopover();
        } else if (act === 'lookup' && state.pendingSel) {
          post({ type: 'lookupText', text: state.pendingSel.text });
          window.getSelection()?.removeAllRanges();
          hideHighlightPopover();
        } else if (act === 'share' && state.pendingSel) {
          post({ type: 'shareText', text: state.pendingSel.text });
          window.getSelection()?.removeAllRanges();
          hideHighlightPopover();
        } else if (act === 'copy' && state.activeHlId) {
          var foundText = '';
          for (var hi = 0; hi < state.highlights.length; hi++) {
            if (state.highlights[hi].id === state.activeHlId) { foundText = state.highlights[hi].text || ''; break; }
          }
          if (foundText) post({ type: 'copyText', text: foundText });
          hideHighlightPopover();
        } else if (act === 'delete' && state.activeHlId) {
          post({ type: 'highlightDelete', id: state.activeHlId });
          hideHighlightPopover();
        }
        return;
      }
      return;
    }
    var mark = e.target && e.target.closest ? e.target.closest('mark.ac-hl') : null;
    if (mark) {
      var sel = window.getSelection && window.getSelection();
      if (!sel || sel.isCollapsed) {
        var hid = mark.getAttribute('data-hl-id');
        if (hid) {
          e.stopPropagation();
          if ('ontouchstart' in window || (navigator.maxTouchPoints && navigator.maxTouchPoints > 0)) {
            var hlText = '';
            for (var k = 0; k < state.highlights.length; k++) {
              if (state.highlights[k].id === hid) { hlText = state.highlights[k].text || ''; break; }
            }
            var rect = mark.getBoundingClientRect();
            var lineRects = mark.getClientRects ? mark.getClientRects() : [];
            var anchorX = rect.left + rect.width * 0.5;
            var anchorY = rect.top;
            if (typeof e.clientX === 'number' && typeof e.clientY === 'number') {
              for (var li = 0; li < lineRects.length; li++) {
                var lr = lineRects[li];
                if (e.clientY >= lr.top - 8 && e.clientY <= lr.bottom + 8) {
                  anchorX = Math.max(lr.left, Math.min(lr.right, e.clientX));
                  anchorY = lr.top;
                  break;
                }
              }
            }
            post({ type: 'highlightTap', id: hid, text: hlText, x: anchorX, y: anchorY });
          } else {
            showExistingHighlightPopover(hid, mark.getBoundingClientRect(), false);
          }
          return;
        }
      }
    }
  });

  function currentFraction() {
    if (state.prefs.layout === 'scroll') {
      var maxY = Math.max(1, document.documentElement.scrollHeight - state.vh);
      return Math.min(1, Math.max(0, window.scrollY / maxY));
    }
    if (state.totalCols <= 1 && state.spine.length <= 1) return 0;
    return bookMetrics().overallFraction;
  }

  function currentChapterIndex() {
    if (state.prefs.layout === 'scroll') {
      var y = window.scrollY + 120;
      var ans = state.activeChapterIndex || 0;
      for (var i = 0; i < state.chapters.length; i++) {
        if (state.chapters[i].offsetTop <= y) ans = chapterIndexForSection(state.chapters[i]);
        else break;
      }
      return ans;
    }
    var leftCol = state.isSpread ? state.spreadIndex * 2 : state.spreadIndex;
    return chapterForCol(leftCol);
  }

  function reportMetrics(isInitial) {
    if (typeof document === 'undefined' || !document || !els.content) return;
    var effectiveInitial = !!isInitial || !state.userHasNavigated;
    var anchor = captureSemanticAnchor();
    if ((state.userHasNavigated || !state.pinnedRestoreTarget) && anchor && (anchor.cfi || anchor.quoteExact || anchor.chapterFraction > 0 || anchor.chapterIndex > 0)) {
      state.lastAnchor = anchor;
    }
    if (!state.initialReadyPosted) return;
    var m = bookMetrics();
    post({
      type: 'metrics',
      pageIndex: m.pageIndex,
      pageCount: m.pageCount,
      chapterIndex: m.chapterIndex,
      fraction: m.overallFraction,
      semanticAnchor: anchor,
      isInitial: effectiveInitial
    });
  }

  function flushPendingMetrics() {
    if (scrollTimer) {
      clearTimeout(scrollTimer);
      scrollTimer = null;
      if (state.userHasNavigated) {
        reportMetrics();
      }
    } else if (state.userHasNavigated && state.initialReadyPosted) {
      reportMetrics();
    }
  }

  window.acdianEpubFlushMetrics = flushPendingMetrics;

  window.acdianEpubTurn = function(delta, instant, fromKey) {
    if (fromKey && hasActiveHighlightSelection()) return;
    turnPage(delta, !!instant);
  };

  window.acdianEpubSetTitleCenterY = function(centerY) {
    if (!els.topTitle || typeof centerY !== 'number' || centerY <= 0) return;
    els.topTitle.style.top = Math.round(centerY - 7) + 'px';
  };

  window.acdianEpubSetSafeArea = function(topPx, botPx, leftPx, rightPx) {
    var nt = Math.round(topPx || 0);
    var nb = Math.round(botPx || 0);
    var nl = Math.round(leftPx || 0);
    var nr = Math.round(rightPx || 0);
    if (nt === state.safeTop && nb === state.safeBot && nl === state.safeLeft && nr === state.safeRight) return;
    if (!state.pendingResizeAnchor) {
      state.pendingResizeAnchor = stableAnchorForRelayout();
    }
    state.safeTop = nt;
    state.safeBot = nb;
    state.safeLeft = nl;
    state.safeRight = nr;
    var r = document.documentElement.style;
    r.setProperty('--ac-safe-top', nt + 'px');
    r.setProperty('--ac-safe-bottom', nb + 'px');
    r.setProperty('--ac-safe-left', nl + 'px');
    r.setProperty('--ac-safe-right', nr + 'px');
    if (resizeTimer) clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function(){
      resizeTimer = null;
      var captured = state.pendingResizeAnchor;
      state.pendingResizeAnchor = null;
      relayoutPreservingAnchor(captured);
    }, 90);
  };

  window.acdianEpubSetChromeVisible = function(visible) {
    state.chromeVisible = !!visible;
    document.documentElement.classList.toggle('ac-chrome-shown', state.chromeVisible);
  };

  window.acdianEpubHandleTap = function(xRatio, yRatio) {
    var sel = window.getSelection && window.getSelection();
    if (sel && !sel.isCollapsed) return;
    if (lastSelectionClearedAt && (performance.now() - lastSelectionClearedAt) < 320) return;
    if (typeof yRatio === 'number') {
      var hit = document.elementFromPoint(xRatio * state.vw, yRatio * state.vh);
      if (hit && hit.closest && hit.closest('#ac-hl-pop, mark.ac-hl, a[href]')) return;
    }
    if (els.hlPop && els.hlPop.style.display !== 'none') {
      hideHighlightPopover();
      return;
    }
    if (state.chromeVisible) {
      post({ type: 'toggleChrome' });
      return;
    }
    if (state.prefs.layout !== 'scroll') {
      if (xRatio < 0.25) { turnPage(-1); return; }
      var rightEdge = state.isSpread ? 0.72 : 0.65;
      if (xRatio > rightEdge) { turnPage(1); return; }
      if (!state.isSpread && typeof yRatio === 'number' && yRatio > 0.80) { turnPage(1); return; }
    }
    post({ type: 'toggleChrome' });
  };

  window.acdianEpubCanPanTurn = function() {
    if (state.prefs.layout === 'scroll') return false;
    var sel = window.getSelection && window.getSelection();
    if (sel && !sel.isCollapsed) return false;
    return true;
  };

  window.acdianEpubBeginPan = function(forward) {
    if (state.prefs.layout === 'scroll') return null;
    var sel = window.getSelection && window.getSelection();
    if (sel && !sel.isCollapsed) return null;
    var wasFlipping = state.flipping;
    var baseSpread = (state.flipTargetSpread !== null) ? state.flipTargetSpread : state.spreadIndex;
    if (wasFlipping) {
      cancelFlip(true);
      state.spreadIndex = Math.max(0, Math.min(state.spreadCount - 1, baseSpread));
      syncStaticSpread();
    }
    var target = baseSpread + (forward ? 1 : -1);
    var hasNextChapter = state.windowRange[1] + 1 < state.spine.length;
    var hasPrevChapter = state.windowRange[0] > 0;
    if (target < 0 && !hasPrevChapter) return null;
    if (target >= state.spreadCount && !hasNextChapter) return null;
    markUserNavigated();
    var now = performance.now();
    var rapid = state.lastTurnAt > 0 && (now - state.lastTurnAt) < 260;
    state.lastTurnAt = now;
    hideHighlightPopover();
    clearSelOverlay();
    var sid = beginFlipSession(target, baseSpread);
    return {
      originSpread: baseSpread,
      targetSpread: target,
      isSpread: state.isSpread,
      isDark: !!state.prefs.dark,
      interrupted: wasFlipping,
      instantOnly: wasFlipping || rapid || target < 0 || target >= state.spreadCount,
      sessionId: sid
    };
  };

  window.acdianEpubApplyPrefs = function(nextPrefs) {
    if (!state.pendingPrefsAnchor) {
      state.pendingPrefsAnchor = stableAnchorForRelayout();
    }
    var updatedFontCSS = false;
    if (nextPrefs && typeof nextPrefs.fontCSS === 'string') {
      var styleEl = document.getElementById('acdian-epub-fonts');
      if (styleEl && styleEl.textContent !== nextPrefs.fontCSS) {
        styleEl.textContent = nextPrefs.fontCSS;
        updatedFontCSS = true;
      }
    }
    state.prefs = Object.assign({}, state.prefs, nextPrefs || {});
    applyCSSVars();
    if (updatedFontCSS && els.content) {
      els.content.style.fontFamily = '';
      void els.content.offsetHeight;
    }
    resetUnmountedEstimates();
    if (state.prefsRaf) cancelAnimationFrame(state.prefsRaf);
    state.prefsRaf = requestAnimationFrame(function(){
      state.prefsRaf = 0;
      var anchor = state.pendingPrefsAnchor;
      state.pendingPrefsAnchor = null;
      relayoutPreservingAnchor(anchor);
    });
  };

  window.acdianEpubRefreshFonts = function(fontCSS) {
    var anchor = stableAnchorForRelayout();
    var styleEl = document.getElementById('acdian-epub-fonts');
    if (styleEl && typeof fontCSS === 'string') styleEl.textContent = fontCSS;
    applyCSSVars();
    resetUnmountedEstimates();
    if (els.content) {
      els.content.style.fontFamily = '';
      void els.content.offsetHeight;
    }
    relayoutPreservingAnchor(anchor);
  };

  function parseElementTarget(elId) {
    if (!elId) return { chapterIndex: null, elementId: elId };
    var chMatch = /^ac-ch-(\d+)$/.exec(elId);
    if (chMatch) return { chapterIndex: parseInt(chMatch[1], 10), elementId: elId };
    var fragMatch = /^ac-c(\d+)-(.*)$/.exec(elId);
    if (fragMatch) return { chapterIndex: parseInt(fragMatch[1], 10), elementId: elId };
    return { chapterIndex: null, elementId: elId };
  }

  window.acdianEpubJumpElement = function(elId) {
    ensureShell();
    cancelFlip();
    if (!elId) return Promise.resolve();
    markUserNavigated();
    var parsed = parseElementTarget(elId);
    if (parsed.chapterIndex !== null && !state.mountedChapters.has(parsed.chapterIndex)) {
      return ensureWindow(parsed.chapterIndex, { type: 'element', elementId: elId });
    }
    var el = document.getElementById(elId);
    if (!el) return Promise.resolve();
    if (state.prefs.layout === 'scroll') {
      state.ignoreScrollUntil = performance.now() + 240;
      el.scrollIntoView({ behavior: 'auto', block: 'start' });
      state.lastScrollY = window.scrollY || 0;
      reportMetrics();
      return Promise.resolve();
    }
    els.content.style.transition = 'none';
    els.content.style.transform = 'translate3d(0, 0, 0)';
    state.renderedLeftCol = 0;
    var frameLeft = els.frame.getBoundingClientRect().left;
    var target = el.classList.contains('ac-chapter') ? (el.firstElementChild || el) : el;
    var col = Math.max(0, Math.min(state.totalCols - 1, Math.floor((target.getBoundingClientRect().left - frameLeft + 6) / state.colStep)));
    state.spreadIndex = state.isSpread ? Math.floor(col / 2) : col;
    state.activeChapterIndex = chapterForCol(state.isSpread ? state.spreadIndex * 2 : state.spreadIndex);
    syncStaticSpread();
    reportMetrics();
    maybeSlideWindowAfterTurn();
    return Promise.resolve();
  };

  function chapterAndFractionForOverallFraction(fraction) {
    var f = Math.min(1, Math.max(0, Number(fraction) || 0));
    if (!state.spine.length) return { chapterIndex: 0, chapterFraction: f };
    var lo = 0, hi = state.spine.length - 1, ans = 0;
    while (lo <= hi) {
      var mid = (lo + hi) >> 1;
      if ((state.spine[mid].startWeight || 0) <= f) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    var sp = state.spine[ans];
    var w = Math.max(1e-9, sp.weight || (1 / state.spine.length));
    var localFrac = Math.min(1, Math.max(0, (f - (sp.startWeight || 0)) / w));
    return { chapterIndex: ans, chapterFraction: localFrac };
  }

  window.acdianEpubJumpFraction = function(fraction) {
    ensureShell();
    cancelFlip();
    markUserNavigated();
    var f = Math.min(1, Math.max(0, Number(fraction) || 0));
    if (!state.spine.length) {
      layoutContent(f);
      return;
    }
    var mapped = chapterAndFractionForOverallFraction(f);
    ensureWindow(mapped.chapterIndex, {
      type: 'chapterFraction',
      chapterIndex: mapped.chapterIndex,
      chapterFraction: mapped.chapterFraction
    });
  };

  window.acdianEpubJumpSemanticAnchor = function(anchor) {
    ensureShell();
    cancelFlip();
    if (!anchor) return;
    markUserNavigated();
    var chIdx = resolveChapterIndexForTarget(anchor);
    ensureWindow(chIdx, anchor);
  };

  function bootstrapFromExistingDOM() {
    refreshMountedChaptersList();
    if (!state.spine.length && state.chapters.length) {
      var totalLen = 0;
      var weights = [];
      for (var i = 0; i < state.chapters.length; i++) {
        var sec = state.chapters[i];
        var chIdx = chapterIndexForSection(sec);
        var len = Math.max(1, (sec.textContent || '').length || 1800);
        totalLen += len;
        weights.push({
          index: chIdx,
          href: sec.getAttribute('data-href') || ('chapter-' + chIdx + '.xhtml'),
          title: sec.getAttribute('data-title') || ('Chapter ' + (chIdx + 1)),
          byteSize: len
        });
      }
      var acc = 0;
      state.spine = weights.map(function(w){
        var weight = w.byteSize / Math.max(1, totalLen);
        var item = {
          index: w.index,
          href: w.href,
          title: w.title,
          weight: weight,
          startWeight: acc,
          byteSize: w.byteSize
        };
        acc += weight;
        return item;
      });
    }
    initEstimatesFromSpine();
    for (var j = 0; j < state.chapters.length; j++) {
      var s = state.chapters[j];
      var idx = chapterIndexForSection(s);
      var styleEl = document.head ? document.head.querySelector('style[data-ac-ch-css="' + idx + '"]') : null;
      var sp = spineEntryForChapter(idx);
      state.mountedChapters.set(idx, {
        index: idx,
        sectionEl: s,
        styleEl: styleEl,
        href: (sp && sp.href) || s.getAttribute('data-href') || '',
        startCol: 0,
        colCount: 1
      });
      attachChapterMediaListeners(s);
    }
    if (state.chapters.length) {
      var firstIdx = chapterIndexForSection(state.chapters[0]);
      var lastIdx = chapterIndexForSection(state.chapters[state.chapters.length - 1]);
      state.windowRange = [firstIdx, lastIdx];
      state.activeChapterIndex = firstIdx;
    }
  }

  function init() {
    ensureShell();
    var p = state.prefs || {};
    var r = document.documentElement.style;
    if (typeof p.safeTop === 'number' && p.safeTop > 0) {
      state.safeTop = Math.round(p.safeTop);
      r.setProperty('--ac-safe-top', state.safeTop + 'px');
    }
    if (typeof p.safeBot === 'number' && p.safeBot > 0) {
      state.safeBot = Math.round(p.safeBot);
      r.setProperty('--ac-safe-bottom', state.safeBot + 'px');
    }
    if (typeof p.safeLeft === 'number' && p.safeLeft > 0) {
      state.safeLeft = Math.round(p.safeLeft);
      r.setProperty('--ac-safe-left', state.safeLeft + 'px');
    }
    if (typeof p.safeRight === 'number' && p.safeRight > 0) {
      state.safeRight = Math.round(p.safeRight);
      r.setProperty('--ac-safe-right', state.safeRight + 'px');
    }
    if (Array.isArray(p.initialHighlights)) {
      state.highlights = p.initialHighlights.slice();
    }
    state.chromeVisible = !!p.chromeVisible;
    document.documentElement.classList.toggle('ac-chrome-shown', state.chromeVisible);
    applyCSSVars();

    var hasInitialHighlightID = typeof p.initialHighlightID === 'string' && p.initialHighlightID.length > 0;
    var initialRestoreTarget = null;
    state.userHasNavigated = false;

    if (p.initialWindow && Array.isArray(p.initialWindow.chapters) && p.initialWindow.chapters.length) {
      initEstimatesFromSpine();
      var payloadsByIdx = {};
      var minIdx = p.initialWindow.chapters[0].chapterIndex;
      var maxIdx = minIdx;
      for (var i = 0; i < p.initialWindow.chapters.length; i++) {
        var cp = p.initialWindow.chapters[i];
        cacheSetChapter(cp);
        payloadsByIdx[cp.chapterIndex] = cp;
        if (cp.chapterIndex < minIdx) minIdx = cp.chapterIndex;
        if (cp.chapterIndex > maxIdx) maxIdx = cp.chapterIndex;
      }
      var center = typeof p.initialWindow.centerIndex === 'number' ? p.initialWindow.centerIndex : minIdx;
      var baseTarget = null;
      if (p.initialAnchor) {
        baseTarget = p.initialAnchor;
      } else if (typeof p.initialFraction === 'number' && p.initialFraction > 0) {
        var mapped = chapterAndFractionForOverallFraction(p.initialFraction);
        baseTarget = { type: 'chapterFraction', chapterIndex: mapped.chapterIndex, chapterFraction: mapped.chapterFraction };
      } else {
        baseTarget = { legacyFraction: 0 };
      }
      initialRestoreTarget = hasInitialHighlightID
        ? { type: 'highlight', highlightId: p.initialHighlightID, fallback: baseTarget }
        : baseTarget;
      state.pinnedRestoreTarget = initialRestoreTarget;
      applyWindow(minIdx, maxIdx, center, payloadsByIdx, initialRestoreTarget);
    } else {
      bootstrapFromExistingDOM();
      if (state.highlights.length) {
        renderAllHighlights();
      }
      var startFrac = (typeof p.initialFraction === 'number' && p.initialFraction > 0) ? Math.min(1, p.initialFraction) : 0;
      var domBaseTarget = p.initialAnchor ? p.initialAnchor : { legacyFraction: startFrac };
      initialRestoreTarget = hasInitialHighlightID
        ? { type: 'highlight', highlightId: p.initialHighlightID, fallback: domBaseTarget }
        : domBaseTarget;
      state.pinnedRestoreTarget = initialRestoreTarget;
      layoutContentWithAnchor(initialRestoreTarget);
    }

    var readyStarted = false;
    function finishInitialReady() {
      if (readyStarted || typeof document === 'undefined' || !document || !document.documentElement) return;
      readyStarted = true;
      var wasLoading = document.documentElement.classList.contains('ac-font-loading');
      document.documentElement.classList.remove('ac-font-loading');
      var scrollChanged = els.content && Math.abs(els.content.scrollWidth - (state.lastScrollW || 0)) >= 2;
      if (wasLoading || scrollChanged) {
        layoutContentWithAnchor(state.pinnedRestoreTarget || (!state.userHasNavigated && initialRestoreTarget) || stableAnchorForRelayout());
      }
      renderHighlightOverlay();
      requestAnimationFrame(function(){
        if (typeof document === 'undefined' || !document || !els.content) return;
        requestAnimationFrame(function(){
          if (typeof document === 'undefined' || !document || !els.content) return;
          if (state.initialReadyPosted) return;
          state.initialReadyPosted = true;
          reportMetrics(true);
          post({ type: 'ready' });
        });
      });
    }

    var fontTimeoutId = null;
    var fontRace;
    if (document.fonts) {
      if (typeof document.fonts.addEventListener === 'function') {
        document.fonts.addEventListener('loadingdone', function(){
          if (typeof document === 'undefined' || !document || !document.documentElement) return;
          if (state.initialReadyPosted || readyStarted || !document.documentElement.classList.contains('ac-font-loading')) {
            scheduleReflowPreservingAnchor(80);
          }
        });
      }
      if (document.fonts.ready && typeof document.fonts.ready.then === 'function') {
        fontRace = Promise.race([
          document.fonts.ready.catch(function(){}),
          new Promise(function(resolve){
            fontTimeoutId = setTimeout(resolve, 650);
          })
        ]);
      } else {
        fontRace = Promise.resolve();
      }
    } else {
      fontRace = Promise.resolve();
    }

    fontRace.then(function(){
      if (fontTimeoutId) {
        clearTimeout(fontTimeoutId);
        fontTimeoutId = null;
      }
      finishInitialReady();
    });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();

  window.addEventListener('resize', function(){
    if (!state.pendingResizeAnchor) {
      state.pendingResizeAnchor = stableAnchorForRelayout();
    }
    cancelFlip();
    resetUnmountedEstimates();
    if (resizeTimer) clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function(){
      resizeTimer = null;
      var captured = state.pendingResizeAnchor;
      state.pendingResizeAnchor = null;
      cancelFlip();
      layoutContentWithAnchor(captured);
    }, 90);
  });

  window.addEventListener('blur', function(){
    cancelFlip();
    flushPendingMetrics();
  });
  document.addEventListener('visibilitychange', function(){
    if (document.hidden) {
      cancelFlip();
      flushPendingMetrics();
    }
  });
  window.addEventListener('pagehide', function(){
    cancelFlip();
    flushPendingMetrics();
  });
  window.addEventListener('orientationchange', cancelFlip);
  window.addEventListener('touchcancel', cancelFlip);
  window.addEventListener('pointercancel', cancelFlip);

  window.addEventListener('scroll', function(){
    if (state.prefs.layout !== 'scroll') return;
    renderSelOverlay();
    renderHighlightOverlay();
    var scrollY = window.scrollY || 0;
    if (performance.now() < state.ignoreScrollUntil) {
      state.lastScrollY = scrollY;
      return;
    }
    if (state.initialReadyPosted) {
      markUserNavigated();
    }
    if (scrollTimer) clearTimeout(scrollTimer);
    scrollTimer = setTimeout(reportMetrics, 160);
    var prevScrollY = state.lastScrollY;
    state.lastScrollY = scrollY;
    if (!state.windowLoading && state.spine.length > 0) {
      var docH = document.documentElement ? document.documentElement.scrollHeight : 0;
      var maxScroll = Math.max(0, docH - state.vh);
      var nextCenter = null;
      if (scrollY > prevScrollY && maxScroll > 0 && (maxScroll - scrollY) < 600 && state.windowRange[1] + 1 < state.spine.length) {
        nextCenter = Math.min(state.spine.length - 1, state.windowRange[1]);
      } else if (scrollY < prevScrollY && scrollY < 600 && state.windowRange[0] > 0) {
        nextCenter = Math.max(0, state.windowRange[0]);
      }
      if (nextCenter !== null) {
        var newStart = Math.max(0, nextCenter - 1);
        var newEnd = Math.min(state.spine.length - 1, nextCenter + 1);
        var curCh = currentChapterIndex();
        var anchorCh = Math.max(newStart, Math.min(newEnd, curCh));
        var anchorSec = mountedSection(anchorCh);
        var scrollAnchor = anchorSec
          ? { type: 'scrollOffset', chapterIndex: anchorCh, offsetFromTop: scrollY - anchorSec.offsetTop }
          : captureSemanticAnchor();
        state.windowLoading = true;
        Promise.resolve(ensureWindow(nextCenter, scrollAnchor)).then(function(){
          state.windowLoading = false;
        }, function(){
          state.windowLoading = false;
        });
      }
    }
  }, { passive: true });

  window.addEventListener('mousemove', function(e){
    var nearTop = e.clientY <= 52;
    if (nearTop !== state.chromeShown) {
      state.chromeShown = nearTop;
      post({ type: 'chromeHover', show: nearTop });
    }
  }, { passive: true });

  window.addEventListener('wheel', function(e){
    if (state.prefs.layout === 'scroll') return;
    if (hasActiveHighlightSelection()) return;
    e.preventDefault();
    var now = performance.now();
    var lockWindow = state.flipping ? 180 : 260;
    if (now < state.wheelLockUntil) return;
    var primary = Math.abs(e.deltaX) >= Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    state.wheelAccum += primary;
    if (Math.abs(state.wheelAccum) >= 32) {
      var dir = state.wheelAccum > 0 ? 1 : -1;
      state.wheelAccum = 0;
      state.wheelLockUntil = now + lockWindow;
      turnPage(dir, state.flipping);
    }
  }, { passive: false });

  var lastTouchAt = 0;
  document.addEventListener('touchstart', function(){ lastTouchAt = performance.now(); }, { passive: true, capture: true });
  document.addEventListener('touchend', function(){ lastTouchAt = performance.now(); }, { passive: true, capture: true });

  var drag = null;
  document.addEventListener('mousedown', function(e){
    if (lastTouchAt > 0 && performance.now() - lastTouchAt < 900) return;
    if (els.hlPop && els.hlPop.contains(e.target)) return;
    if (e.button !== 0 || state.prefs.layout === 'scroll') return;
    if (e.detail && e.detail > 1) return;
    if (hasActiveHighlightSelection()) return;
    var nowDown = performance.now();
    if (lastSelectionClearedAt && (nowDown - lastSelectionClearedAt) < 350) return;
    if (lastPopoverDismissedAt && (nowDown - lastPopoverDismissedAt) < 250) return;
    if (e.target && e.target.closest && e.target.closest('a[href], mark.ac-hl')) return;
    var frameRect = els.frame ? els.frame.getBoundingClientRect() : null;
    var inLeftMargin = false;
    var inRightMargin = false;
    if (frameRect && frameRect.width > 0) {
      inLeftMargin = e.clientX < frameRect.left - 4;
      inRightMargin = e.clientX > frameRect.right + 4;
    } else {
      var ratio = e.clientX / Math.max(1, state.vw);
      inLeftMargin = ratio <= 0.10;
      inRightMargin = ratio >= 0.90;
    }
    if (!inLeftMargin && !inRightMargin) return;
    var forward = inRightMargin;
    var baseSpread = (state.flipTargetSpread !== null) ? state.flipTargetSpread : state.spreadIndex;
    var target = baseSpread + (forward ? 1 : -1);
    var canCrossPrev = state.windowRange[0] > 0;
    var canCrossNext = state.windowRange[1] + 1 < state.spine.length;
    if (target < 0 && !canCrossPrev) return;
    if (target >= state.spreadCount && !canCrossNext) return;
    if (state.flipping) {
      cancelFlip();
      state.spreadIndex = Math.max(0, Math.min(state.spreadCount - 1, baseSpread));
      syncStaticSpread();
    }
    drag = {
      startX: e.clientX,
      startY: e.clientY,
      origin: state.spreadIndex,
      forward: forward,
      target: target,
      startedRig: false,
      progress: forward ? 0 : 1,
      sessionId: 0
    };
  });

  window.addEventListener('mousemove', function(e){
    if (!drag) return;
    var dx = e.clientX - drag.startX;
    var dy = e.clientY - drag.startY;
    if (!drag.startedRig) {
      var curSel = window.getSelection && window.getSelection();
      if (curSel && !curSel.isCollapsed) {
        drag = null;
        return;
      }
      if (Math.hypot(dx, dy) < 8) return;
      var correctDir = drag.forward ? (dx < -8) : (dx > 8);
      if (!correctDir || Math.abs(dx) < Math.abs(dy) * 1.25) return;
      if (state.prefs.animation !== 'curl') return;
      if (drag.target < 0 || drag.target >= state.spreadCount) return;
      drag.startedRig = true;
      drag.sessionId = beginFlipSession(drag.target, drag.origin);
      hideHighlightPopover();
      window.getSelection()?.removeAllRanges();
      post({
        type: 'curlDragStart',
        forward: drag.forward,
        originSpread: drag.origin,
        targetSpread: drag.target,
        isSpread: state.isSpread,
        isDark: !!state.prefs.dark,
        sessionId: drag.sessionId
      });
    }
    var span = Math.max(220, state.vw * 0.64);
    var p = drag.forward ? Math.min(1, Math.max(0, -dx / span)) : Math.min(1, Math.max(0, dx / span));
    var yNorm = (e.clientY / Math.max(1, state.vh)) - 0.5;
    var angle = Math.max(-0.24, Math.min(0.24, -yNorm * 0.42));
    drag.progress = drag.forward ? p : (1 - p);
    post({ type: 'curlDragMove', progress: drag.progress, angle: angle, sessionId: drag.sessionId });
  });

  window.addEventListener('mouseup', function(e){
    if (lastTouchAt > 0 && performance.now() - lastTouchAt < 900) { drag = null; return; }
    if (drag) {
      var d = drag;
      drag = null;
      if (!d.startedRig) {
        var sel = window.getSelection && window.getSelection();
        if (sel && !sel.isCollapsed) {
          var info0 = chapterOffsetsForRange(sel.getRangeAt(0));
          if (info0 && info0.text.trim().length > 0) showSelectionPopover(info0);
          return;
        }
        if (Math.hypot(e.clientX - d.startX, e.clientY - d.startY) < 6) {
          turnPage(d.forward ? 1 : -1);
        }
        return;
      }
      var moved = d.forward ? d.progress : (1 - d.progress);
      var commit = moved >= 0.22;
      post({
        type: 'curlDragEnd',
        commit: commit,
        forward: d.forward,
        originSpread: d.origin,
        targetSpread: d.target,
        sessionId: d.sessionId
      });
      return;
    }
    if (els.hlPop && els.hlPop.contains(e.target)) return;
    setTimeout(function(){
      var sel2 = window.getSelection && window.getSelection();
      if (!sel2 || sel2.isCollapsed || sel2.rangeCount === 0) return;
      var range = sel2.getRangeAt(0);
      var info = chapterOffsetsForRange(range);
      if (info && info.text.trim().length > 0) {
        showSelectionPopover(info);
      }
    }, 10);
  });

  document.addEventListener('click', function(e){
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    if (!a) return;
    var href = a.getAttribute('href');
    if (!href) return;
    if (/^https?:\/{2}/i.test(href) || /^mailto:/i.test(href)) {
      e.preventDefault();
      post({ type: 'external', href: href });
      return;
    }
    if (href.startsWith('#')) {
      e.preventDefault();
      var fromMetrics = bookMetrics();
      post({ type: 'internalJump', fromPage: fromMetrics.pageIndex + 1, fromFraction: fromMetrics.overallFraction });
      window.acdianEpubJumpElement(href.slice(1));
      return;
    }
  }, true);

  document.addEventListener('keydown', function(e){
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    var sel = window.getSelection && window.getSelection();
    if (sel && !sel.isCollapsed) return;
    var fast = !!e.repeat || state.flipping;
    if (e.key === 'ArrowRight' || e.key === 'PageDown' || (e.key === ' ' && !e.shiftKey)) {
      if (state.prefs.layout !== 'scroll' || e.key === 'ArrowRight') { e.preventDefault(); turnPage(1, fast); }
    } else if (e.key === 'ArrowLeft' || e.key === 'PageUp' || (e.key === ' ' && e.shiftKey)) {
      if (state.prefs.layout !== 'scroll' || e.key === 'ArrowLeft') { e.preventDefault(); turnPage(-1, fast); }
    }
  });

  document.addEventListener('contextmenu', function(e){ e.preventDefault(); });

  window.__ACDIAN_EPUB_TEST__ = {
    getState: function(){ return state; },
    ensureWindow: ensureWindow,
    captureSemanticAnchor: captureSemanticAnchor,
    restoreSemanticAnchor: restoreTargetPosition,
    relayoutPreservingAnchor: relayoutPreservingAnchor,
    relayoutForTest: function(){ layoutContentWithAnchor(captureSemanticAnchor()); },
    setFlippingForTest: function(flag, targetSpread){
      state.flipping = !!flag;
      if (state.flipping) {
        state.flipSessionId += 1;
        state.flipOriginSpread = state.spreadIndex;
        state.flipTargetSpread = typeof targetSpread === 'number' ? targetSpread : state.spreadIndex;
        state.flipStartedAt = performance.now();
      } else {
        if (state.flipWatchdog) { clearTimeout(state.flipWatchdog); state.flipWatchdog = null; }
        state.flipTargetSpread = null;
        state.flipOriginSpread = null;
      }
    },
    computeTotalCols: computeTotalCols,
    clampWideElements: clampWideElements,
    findQuoteRangeInSection: findQuoteRangeInSection,
    flushPendingMetrics: flushPendingMetrics,
    stableAnchorForRelayout: stableAnchorForRelayout,
    turnPage: turnPage,
    cancelFlip: cancelFlip,
    layoutContent: layoutContent,
    bookMetrics: bookMetrics,
    chapterAndFractionForOverallFraction: chapterAndFractionForOverallFraction,
    setChapterFetcher: function(fn){ customChapterFetcher = fn; }
  };
})();
