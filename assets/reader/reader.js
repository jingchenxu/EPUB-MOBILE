(function () {
  let book = null;
  let rendition = null;
  let currentFlow = "scrolled";
  let fontSize = 18;
  let lineHeight = 1.6;
  let fontFamily = "system";
  let readingTheme = "paper";
  let selectedText = "";
  let selectedCfi = "";
  let locationsReady = false;
  let autoTurning = false;
  const viewer = document.getElementById("viewer");
  const tocPanel = document.getElementById("toc-panel");
  const tocList = document.getElementById("toc-list");
  const searchPanel = document.getElementById("search-panel");
  const searchInput = document.getElementById("search-input");
  const searchResults = document.getElementById("search-results");
  const searchStatus = document.getElementById("search-status");
  const selectionMenu = document.getElementById("selection-menu");
  let lastChromeToggleAt = 0;

  function post(type, payload = {}) {
    if (window.ReaderBridge && window.ReaderBridge.postMessage) {
      window.ReaderBridge.postMessage(JSON.stringify({ type, ...payload }));
    }
  }

  function isMiddlePoint(x, y, width, height) {
    return x > width * 0.25 && x < width * 0.75 && y > height * 0.25 && y < height * 0.75;
  }

  function shouldIgnoreChromeToggle(target) {
    return Boolean(
      target &&
      target.closest &&
      target.closest("a, button, input, textarea, select, label")
    );
  }

  function registerMiddleTapToggle(target, getSize, getSelection) {
    let startX = 0;
    let startY = 0;
    let moved = false;
    target.addEventListener("touchstart", (event) => {
      if (!event.touches || !event.touches.length) return;
      startX = event.touches[0].clientX;
      startY = event.touches[0].clientY;
      moved = false;
    }, { capture: true, passive: true });

    target.addEventListener("touchmove", (event) => {
      if (!event.touches || !event.touches.length) return;
      const dx = Math.abs(event.touches[0].clientX - startX);
      const dy = Math.abs(event.touches[0].clientY - startY);
      if (dx > 12 || dy > 12) moved = true;
    }, { capture: true, passive: true });

    target.addEventListener("touchend", (event) => {
      if (moved || shouldIgnoreChromeToggle(event.target)) return;
      const selection = getSelection ? getSelection() : "";
      if (selection && selection.trim()) return;
      const touch = event.changedTouches && event.changedTouches.length ? event.changedTouches[0] : null;
      if (!touch) return;
      const size = getSize();
      if (isMiddlePoint(touch.clientX, touch.clientY, size.width, size.height)) {
        lastChromeToggleAt = Date.now();
        post("toggleChrome");
      }
    }, { capture: true, passive: true });

    target.addEventListener("click", (event) => {
      if (Date.now() - lastChromeToggleAt < 350 || shouldIgnoreChromeToggle(event.target)) return;
      const selection = getSelection ? getSelection() : "";
      if (selection && selection.trim()) return;
      const size = getSize();
      if (isMiddlePoint(event.clientX, event.clientY, size.width, size.height)) {
        lastChromeToggleAt = Date.now();
        post("toggleChrome");
      }
    }, true);
  }

  function base64ToArrayBuffer(base64) {
    const binary = window.atob(base64);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) {
      bytes[i] = binary.charCodeAt(i);
    }
    return bytes.buffer;
  }

  const readingThemes = {
    paper: { bg: "#fffdf9", fg: "#1f2937", panel: "#ffffff", line: "#e5e7eb", accent: "#667eea" },
    cream: { bg: "#f7f4e8", fg: "#2f2a22", panel: "#fffaf0", line: "#e7dcc4", accent: "#8a6f3d" },
    green: { bg: "#dceec8", fg: "#1f3324", panel: "#edf7df", line: "#bfd6aa", accent: "#4f7f43" },
    gray: { bg: "#666666", fg: "#f2f2f2", panel: "#575757", line: "#777777", accent: "#d5d5d5" },
    dark: { bg: "#111827", fg: "#f3f4f6", panel: "#1f2937", line: "#374151", accent: "#93c5fd" },
  };

  function activeTheme() {
    return readingThemes[readingTheme] || readingThemes.paper;
  }

  function themeCss() {
    const theme = activeTheme();
    const family = resolveFontFamily();
    return {
      html: {
        background: theme.bg,
      },
      body: {
        "font-size": `${fontSize}px`,
        "line-height": `${lineHeight}`,
        color: theme.fg,
        background: theme.bg,
        "font-family": family,
      },
      p: {
        "line-height": `${lineHeight}`,
      },
      a: {
        color: "#667eea",
      },
      "::selection": {
        background: "#facc15",
        color: "#111827",
      },
    };
  }

  function resolveFontFamily() {
    const fonts = {
      system: "system-ui, -apple-system, BlinkMacSystemFont, 'Segoe UI', sans-serif",
      serif: "Georgia, 'Times New Roman', 'Songti SC', SimSun, serif",
      sans: "Arial, 'PingFang SC', 'Microsoft YaHei', sans-serif",
      kai: "'Kaiti SC', KaiTi, STKaiti, serif",
    };
    return fonts[fontFamily] || fonts.system;
  }

  function applyTheme() {
    if (!rendition) return;
    const theme = activeTheme();
    document.body.classList.toggle("dark", readingTheme === "dark");
    document.documentElement.style.setProperty("--bg", theme.bg);
    document.documentElement.style.setProperty("--fg", theme.fg);
    document.documentElement.style.setProperty("--panel", theme.panel);
    document.documentElement.style.setProperty("--line", theme.line);
    document.documentElement.style.setProperty("--accent", theme.accent);
    rendition.themes.default(themeCss());
    rendition.themes.select("default");
    if (rendition.getContents) {
      rendition.getContents().forEach((contents) => applyContentTheme(contents));
    }
  }

  function applyContentTheme(contents) {
    const theme = activeTheme();
    const doc = contents && contents.document;
    if (!doc) return;
    const html = doc.documentElement;
    const body = doc.body;
    if (html) html.style.backgroundColor = theme.bg;
    if (body) {
      body.style.backgroundColor = theme.bg;
      body.style.color = theme.fg;
      body.style.fontSize = `${fontSize}px`;
      body.style.lineHeight = `${lineHeight}`;
    }
    upsertReaderStyle(doc, theme);
  }

  function upsertReaderStyle(doc, theme) {
    let style = doc.getElementById("epub-mobile-reader-style");
    if (!style) {
      style = doc.createElement("style");
      style.id = "epub-mobile-reader-style";
      doc.head.appendChild(style);
    }
    const family = resolveFontFamily();
    style.textContent = `
      html, body {
        background: ${theme.bg} !important;
        color: ${theme.fg} !important;
      }
      body, body * {
        font-family: ${family} !important;
      }
      body {
        font-size: ${fontSize}px !important;
        line-height: ${lineHeight} !important;
      }
      p, div, section, article, blockquote, li {
        line-height: ${lineHeight} !important;
      }
      p {
        margin-top: ${Math.max(0.4, lineHeight - 1.1)}em !important;
        margin-bottom: ${Math.max(0.4, lineHeight - 1.1)}em !important;
      }
    `;
  }

  function createRendition(targetCfi) {
    viewer.innerHTML = "";
    rendition = book.renderTo("viewer", {
      width: "100%",
      height: "100%",
      flow: currentFlow === "scrolled" ? "scrolled-doc" : "paginated",
      spread: "none",
      minSpreadWidth: 0,
    });
    rendition.hooks.content.register((contents) => {
      applyTheme();
      const doc = contents.document;
      doc.addEventListener("selectionchange", () => {
        const selection = contents.window.getSelection();
        selectedText = selection ? selection.toString().trim() : "";
      });
      doc.addEventListener("contextmenu", (event) => {
        const selection = contents.window.getSelection();
        selectedText = selection ? selection.toString().trim() : "";
        if (!selectedText) return;
        event.preventDefault();
        try {
          selectedCfi = contents.cfiFromRange(selection.getRangeAt(0));
        } catch (_) {
          selectedCfi = "";
        }
        showSelectionMenu(event.clientX, event.clientY);
      });
      registerMiddleTapToggle(
        doc,
        () => ({
          width: contents.window.innerWidth || doc.documentElement.clientWidth || 0,
          height: contents.window.innerHeight || doc.documentElement.clientHeight || 0,
        }),
        () => {
          const selection = contents.window.getSelection();
          return selection ? selection.toString() : "";
        }
      );
      registerScrollAutoTurn(contents);
    });
    rendition.on("relocated", (location) => {
      const cfi = location && location.start ? location.start.cfi : null;
      const progress = resolveProgress(location);
      post("progress", { cfi, progress });
    });
    applyTheme();
    return rendition.display(targetCfi || undefined);
  }

  function registerScrollAutoTurn(contents) {
    const scrollTarget = contents.document.scrollingElement || contents.document.documentElement;
    if (!scrollTarget || currentFlow !== "scrolled") return;

    let lastScrollTop = scrollTarget.scrollTop || 0;
    let lastTouchY = null;
    let gesturePull = 0;
    let gestureStartedAtBottom = false;
    let gestureStartedAtTop = false;
    let gestureHadBottomArmed = false;
    let gestureHadTopArmed = false;
    let bottomPull = 0;
    let topPull = 0;
    let bottomArmedAt = 0;
    let topArmedAt = 0;
    const edgeTolerance = 48;
    const pullThreshold = 150;
    const resetPull = () => {
      bottomPull = 0;
      topPull = 0;
      bottomArmedAt = 0;
      topArmedAt = 0;
    };
    const resetBottom = () => {
      bottomPull = 0;
      bottomArmedAt = 0;
    };
    const resetTop = () => {
      topPull = 0;
      topArmedAt = 0;
    };
    const edgeState = () => {
      const scrollTop = scrollTarget.scrollTop || 0;
      const clientHeight = scrollTarget.clientHeight || contents.window.innerHeight || 0;
      const scrollHeight = scrollTarget.scrollHeight || 0;
      return {
        scrollTop,
        clientHeight,
        scrollHeight,
        shortChapter: scrollHeight <= clientHeight + edgeTolerance,
        nearBottom: scrollTop + clientHeight >= scrollHeight - edgeTolerance,
        nearTop: scrollTop <= edgeTolerance,
      };
    };
    const inspectEdge = (inputDelta = 0, fromEdgeGesture = false) => {
      if (currentFlow !== "scrolled" || autoTurning || !rendition) return;

      const { scrollTop, clientHeight, scrollHeight, shortChapter, nearBottom, nearTop } = edgeState();
      const delta = scrollTop - lastScrollTop;
      lastScrollTop = scrollTop;

      if (shortChapter) {
        resetPull();
        if (inputDelta >= pullThreshold) {
          turnSpine("next");
        } else if (inputDelta <= -pullThreshold) {
          turnSpine("prev");
        }
        return;
      }

      const hasInput = inputDelta !== 0;
      const forward = inputDelta > 0 || delta > 0;
      const backward = inputDelta < 0 || delta < 0;
      const now = Date.now();

      if (!nearBottom || backward) resetBottom();
      if (!nearTop || forward) resetTop();

      if (nearBottom && forward) {
        if (!bottomArmedAt) {
          bottomArmedAt = now;
          bottomPull = 0;
          return;
        }
        if (hasInput || fromEdgeGesture) {
          bottomPull += Math.max(inputDelta, 0);
        }
      }

      if (nearTop && backward) {
        if (!topArmedAt) {
          topArmedAt = now;
          topPull = 0;
          return;
        }
        if (hasInput || fromEdgeGesture) {
          topPull += Math.max(Math.abs(inputDelta), 0);
        }
      }

      if (bottomPull >= pullThreshold) {
        resetPull();
        turnSpine("next");
      } else if (topPull >= pullThreshold) {
        resetPull();
        turnSpine("prev");
      }
    };

    scrollTarget.addEventListener("scroll", () => inspectEdge(), { passive: true });
    contents.window.addEventListener("wheel", (event) => inspectEdge(event.deltaY || 0), { passive: true });
    contents.window.addEventListener("touchstart", (event) => {
      lastTouchY = event.touches && event.touches.length ? event.touches[0].clientY : null;
      gesturePull = 0;
      const edge = edgeState();
      gestureStartedAtBottom = edge.nearBottom;
      gestureStartedAtTop = edge.nearTop;
      gestureHadBottomArmed = Boolean(bottomArmedAt) || edge.nearBottom;
      gestureHadTopArmed = Boolean(topArmedAt) || edge.nearTop;
      if (gestureStartedAtBottom && !bottomArmedAt) bottomArmedAt = Date.now();
      if (gestureStartedAtTop && !topArmedAt) topArmedAt = Date.now();
    }, { passive: true });
    contents.window.addEventListener("touchmove", (event) => {
      if (lastTouchY === null || !event.touches || !event.touches.length) return;
      const currentY = event.touches[0].clientY;
      const inputDelta = lastTouchY - currentY;
      lastTouchY = currentY;
      gesturePull += inputDelta;
      inspectEdge(inputDelta, (inputDelta > 0 && gestureStartedAtBottom) || (inputDelta < 0 && gestureStartedAtTop));
    }, { passive: true });
    contents.window.addEventListener("touchend", () => {
      const edge = edgeState();
      if (edge.shortChapter && gesturePull >= pullThreshold) {
        resetPull();
        turnSpine("next");
      } else if (edge.shortChapter && gesturePull <= -pullThreshold) {
        resetPull();
        turnSpine("prev");
      } else if (gestureStartedAtBottom && gestureHadBottomArmed && edge.nearBottom && gesturePull >= pullThreshold) {
        resetPull();
        turnSpine("next");
      } else if (gestureStartedAtTop && gestureHadTopArmed && edge.nearTop && gesturePull <= -pullThreshold) {
        resetPull();
        turnSpine("prev");
      } else if (gestureStartedAtBottom && gesturePull > 0) {
        inspectEdge(gesturePull, true);
      } else if (gestureStartedAtTop && gesturePull < 0) {
        inspectEdge(gesturePull, true);
      } else {
        inspectEdge(0);
      }
      lastTouchY = null;
      gesturePull = 0;
      gestureStartedAtBottom = false;
      gestureStartedAtTop = false;
      gestureHadBottomArmed = false;
      gestureHadTopArmed = false;
    }, { passive: true });
  }

  async function turnSpine(direction) {
    if (!rendition || autoTurning) return;
    autoTurning = true;
    try {
      if (direction === "prev") {
        await rendition.prev();
      } else {
        await rendition.next();
      }
    } catch (_) {
      // Ignore attempts to move past the beginning or end of the book.
    } finally {
      setTimeout(() => {
        autoTurning = false;
      }, 450);
    }
  }

  function resolveProgress(location) {
    if (!location) return 0;
    if (typeof location.percentage === "number") return location.percentage * 100;
    if (location.start && typeof location.start.percentage === "number") {
      return location.start.percentage * 100;
    }
    if (book && book.locations && location.start && location.start.cfi) {
      const percentage = book.locations.percentageFromCfi(location.start.cfi);
      if (typeof percentage === "number") return percentage * 100;
    }
    if (book && book.spine && location.start && typeof location.start.index === "number") {
      const items = book.spine.items || [];
      if (items.length > 0) return (location.start.index / items.length) * 100;
    }
    return 0;
  }

  async function generateLocationsInBackground() {
    if (!book || locationsReady) return;
    try {
      await new Promise((resolve) => setTimeout(resolve, 150));
      await book.locations.generate(700);
      locationsReady = true;
      if (rendition) {
        const location = rendition.currentLocation();
        const cfi = location && location.start ? location.start.cfi : null;
        post("progress", { cfi, progress: resolveProgress(location) });
      }
    } catch (_) {
      locationsReady = false;
    }
  }

  function buildToc() {
    tocList.innerHTML = "";
    const toc = (book.navigation && book.navigation.toc) || [];
    if (!toc.length) {
      tocList.innerHTML = "<p>暂无目录</p>";
      return;
    }
    toc.forEach((item) => {
      const button = document.createElement("button");
      button.className = "toc-item";
      button.textContent = item.label || item.href;
      button.addEventListener("click", () => {
        rendition.display(item.href);
        tocPanel.classList.remove("open");
      });
      tocList.appendChild(button);
    });
  }

  function showSelectionMenu(x, y) {
    selectionMenu.style.left = `${Math.max(8, Math.min(x, window.innerWidth - 150))}px`;
    selectionMenu.style.top = `${Math.max(8, Math.min(y, window.innerHeight - 64))}px`;
    selectionMenu.classList.add("open");
  }

  async function runSearch() {
    const query = searchInput.value.trim();
    searchResults.innerHTML = "";
    if (!query || !book) return;
    searchStatus.textContent = "搜索中...";
    const lowerQuery = query.toLowerCase();
    const results = [];
    const spineItems = book.spine && book.spine.items ? book.spine.items : [];
    for (let i = 0; i < spineItems.length; i += 1) {
      const item = spineItems[i];
      try {
        const doc = await book.load(item.href);
        const text = (doc && doc.documentElement && doc.documentElement.textContent) || "";
        const lowerText = text.toLowerCase();
        let position = 0;
        while ((position = lowerText.indexOf(lowerQuery, position)) !== -1) {
          const start = Math.max(0, position - 48);
          const end = Math.min(text.length, position + query.length + 80);
          results.push({
            href: item.href,
            chapter: item.label || `第 ${i + 1} 章`,
            excerpt: text.slice(start, end).trim(),
          });
          position += query.length;
          if (results.length >= 80) break;
        }
      } catch (_) {
        // Ignore broken spine entries.
      }
      if (results.length >= 80) break;
    }
    searchStatus.textContent = results.length ? `找到 ${results.length} 个结果` : "没有匹配结果";
    results.forEach((result) => {
      const button = document.createElement("button");
      button.className = "search-item";
      button.innerHTML = `<strong>${escapeHtml(result.chapter)}</strong><br>${highlight(
        result.excerpt,
        query
      )}`;
      button.addEventListener("click", () => {
        rendition.display(result.href);
        searchPanel.classList.remove("open");
      });
      searchResults.appendChild(button);
    });
  }
  function escapeHtml(value) {
    return value.replace(/[&<>"']/g, (char) => {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[char];
    });
  }

  function highlight(text, query) {
    const safeText = escapeHtml(text);
    const safeQuery = escapeHtml(query).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    return safeText.replace(new RegExp(`(${safeQuery})`, "gi"), "<mark>$1</mark>");
  }

  document.getElementById("toc-close").addEventListener("click", () => {
    tocPanel.classList.remove("open");
  });
  document.getElementById("search-close").addEventListener("click", () => {
    searchPanel.classList.remove("open");
  });
  document.getElementById("search-run").addEventListener("click", runSearch);
  searchInput.addEventListener("keydown", (event) => {
    if (event.key === "Enter") runSearch();
  });
  document.getElementById("selection-bookmark").addEventListener("click", () => {
    selectionMenu.classList.remove("open");
    post("bookmark", { cfi: selectedCfi });
  });
  document.getElementById("selection-annotation").addEventListener("click", () => {
    selectionMenu.classList.remove("open");
    const note = window.prompt("输入批注内容");
    if (note) post("annotation", { cfi: selectedCfi, selectedText, note });
  });
  document.addEventListener("click", () => selectionMenu.classList.remove("open"));
  registerMiddleTapToggle(
    viewer,
    () => ({ width: window.innerWidth, height: window.innerHeight }),
    () => ""
  );

  window.reader = {
    async openBook(payload) {
      try {
        if (rendition) rendition.destroy();
        locationsReady = false;
        book = ePub(base64ToArrayBuffer(payload.base64));
        await book.ready;
        await createRendition(payload.cfi);
        buildToc();
        post("ready");
        generateLocationsInBackground();
      } catch (error) {
        post("error", { message: error && error.message ? error.message : String(error) });
      }
    },
    next() {
      turnSpine("next");
    },
    prev() {
      turnSpine("prev");
    },
    display(cfi) {
      if (rendition) rendition.display(cfi);
    },
    toggleToc() {
      tocPanel.classList.toggle("open");
    },
    toggleSearch() {
      searchPanel.classList.toggle("open");
      if (searchPanel.classList.contains("open")) searchInput.focus();
    },
    setDarkMode(value) {
      readingTheme = value ? "dark" : "paper";
      applyTheme();
    },
    setTheme(value) {
      readingTheme = readingThemes[value] ? value : "paper";
      applyTheme();
    },
    changeFontSize(delta) {
      fontSize = Math.max(12, Math.min(32, fontSize + delta));
      applyTheme();
    },
    changeLineHeight(delta) {
      lineHeight = Math.max(1.2, Math.min(2.2, lineHeight + delta));
      applyTheme();
    },
    setFontFamily(value) {
      fontFamily = value || "system";
      applyTheme();
    },
    setFlow(flow) {
      currentFlow = flow === "paginated" ? "paginated" : "scrolled";
      const location = rendition ? rendition.currentLocation() : null;
      const cfi = location && location.start ? location.start.cfi : undefined;
      if (rendition) rendition.destroy();
      createRendition(cfi);
    },
  };
})();
