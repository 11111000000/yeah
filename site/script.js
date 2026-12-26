/* Yeah — the behaviour of an Emacs frame.
 *
 * The page is a frame: it has a menu bar, a tab bar of the pages of the
 * site, a tab line of the buffers of the window, a header line, a mode
 * line that stays where the frame keeps it, and an echo area
 * that carries the minibuffer.  The keys are the keys Emacs binds.
 */

(function () {
  "use strict";

  var doc = document;
  var root = doc.documentElement;
  var body = doc.body;

  function $(selector, scope) { return (scope || doc).querySelector(selector); }
  function $$(selector, scope) {
    return Array.prototype.slice.call((scope || doc).querySelectorAll(selector));
  }
  function clamp(value, low, high) { return Math.min(high, Math.max(low, value)); }

  var content = $(".buffer__content");
  var echoArea = $(".echo-area");
  var minibuffer = $("#minibuffer");
  var minibufferPrompt = $("[data-minibuffer-prompt]");
  var messageEl = $("[data-message]");
  var frameModeLine = $(".mode-line--frame");
  var clockEl = frameModeLine ? $("[data-clock]", frameModeLine) : null;
  var positionEl = frameModeLine ? $("[data-position]", frameModeLine) : null;
  var lineEl = frameModeLine ? $("[data-line]", frameModeLine) : null;
  var modeEl = frameModeLine ? $("[data-mode]", frameModeLine) : null;
  var bufferNameEl = frameModeLine ? $("[data-buffer-name]", frameModeLine) : null;

  /* ---------------------------------------------------------------- *
   * The echo area speaks
   * ---------------------------------------------------------------- */

  var messageTimer = null;

  function say(text, tone) {
    if (!messageEl) { return; }
    messageEl.textContent = text || "";
    if (tone) { messageEl.setAttribute("data-tone", tone); }
    else { messageEl.removeAttribute("data-tone"); }
    if (messageTimer) { window.clearTimeout(messageTimer); }
    if (text) {
      messageTimer = window.setTimeout(function () {
        messageEl.textContent = "";
        messageEl.removeAttribute("data-tone");
      }, 4000);
    }
  }

  /* ---------------------------------------------------------------- *
   * 1. Themes — Emacs has themes, so the site has themes
   * ---------------------------------------------------------------- */

  var THEME_KEY = "yeah-theme";

  function themeLabel(name) { return name === "dark" ? "Emacs dark" : "Emacs default"; }

  function setTheme(name) {
    root.setAttribute("data-theme", name);
    $$("[data-theme-label]").forEach(function (el) { el.textContent = themeLabel(name); });
    try { window.localStorage.setItem(THEME_KEY, name); } catch (error) { /* private mode */ }
  }

  function currentTheme() { return root.getAttribute("data-theme") === "dark" ? "dark" : "light"; }

  function toggleTheme() {
    var next = currentTheme() === "dark" ? "light" : "dark";
    setTheme(next);
    say("Theme set to " + themeLabel(next));
  }

  setTheme(currentTheme());

  /* ---------------------------------------------------------------- *
   * 2. The menu bar
   * ---------------------------------------------------------------- */

  var menus = $$(".menu");

  /* The menus are native disclosures: a <details> owns its own open
     state, and the page works without JavaScript.  The script only keeps
     the behaviour of a menu bar on top of it: one menu open at a time,
     the list placed under its title, Escape closes it. */
  function closeMenus(except) {
    menus.forEach(function (menu) {
      if (menu === except) { return; }
      menu.open = false;
    });
  }

  function openMenu(menu) {
    closeMenus(menu);
    menu.open = true;
    placeMenu(menu);
  }

  /* The list of a menu hangs under its title.  It is fixed to the viewport,
     so the script has to say where it goes: the menu bar scrolls sideways
     on a narrow frame, and a list that stayed inside it would be cut off. */
  function placeMenu(menu) {
    var title = $(".menu__title", menu);
    var list = $(".menu__list", menu);
    if (!title || !list) { return; }
    var rect = title.getBoundingClientRect();
    var width = list.offsetWidth;
    var left = rect.left;
    if (left + width > window.innerWidth - 8) {
      left = Math.max(8, window.innerWidth - width - 8);
    }
    list.style.left = Math.round(left) + "px";
    list.style.top = Math.round(rect.bottom) + "px";
  }

  function placeOpenMenu() {
    var open = $(".menu[open]");
    if (open) { placeMenu(open); }
  }

  function menuItems(menu) { return $$("a, button", $(".menu__list", menu)); }

  menus.forEach(function (menu) {
    var title = $(".menu__title", menu);

    title.addEventListener("click", function (event) {
      event.stopPropagation();
      event.preventDefault();
      if (menu.open) { closeMenus(); }
      else { openMenu(menu); }
    });

    title.addEventListener("mouseenter", function () {
      if ($$(".menu[open]").length) { openMenu(menu); }
    });

    menu.addEventListener("keydown", function (event) {
      var items = menuItems(menu);
      var index = items.indexOf(doc.activeElement);

      if (event.key === "ArrowDown" || event.key === "ArrowUp") {
        event.preventDefault();
        if (!menu.open) { openMenu(menu); }
        var next = event.key === "ArrowDown"
          ? (index + 1) % items.length
          : (index - 1 + items.length) % items.length;
        items[next].focus();
        return;
      }

      if (event.key === "Escape") {
        event.preventDefault();
        closeMenus();
        title.focus();
        return;
      }

      if (event.key === "Tab") { closeMenus(); }
    });

    /* An item that points into the buffer moves the frame itself: the menu
       closes under the click, and a browser that finds the link hidden does
       not scroll to it. */
    $(".menu__list", menu).addEventListener("click", function (event) {
      var link = event.target.closest('a[href^="#"]');
      if (!link) { return; }
      event.preventDefault();
      closeMenus();
      goTo(link.getAttribute("href"));
    });
  });

  doc.addEventListener("click", function () { closeMenus(); });
  doc.addEventListener("keydown", function (event) {
    if (event.key === "Escape") { closeMenus(); }
  });

  /* The strip of the menu bar scrolls sideways on a narrow frame, and the
     window changes its size; the open list follows its title. */
  var menuStrip = $(".menus");
  if (menuStrip) {
    menuStrip.addEventListener("scroll", placeOpenMenu, { passive: true });
  }
  window.addEventListener("resize", placeOpenMenu);

  function openBuffersMenu() {
    var buffers = $('.menu[data-menu="buffers"]');
    if (!buffers) { return; }
    openMenu(buffers);
    $(".menu__title", buffers).focus();
  }

  /* `C-x C-f' opens the File menu: the files of the frame are the files
     of the repository, and the menu is where they are. */
  function openFileMenu() {
    var file = $('.menu[data-menu="file"]');
    if (!file) { return; }
    openMenu(file);
    $(".menu__title", file).focus();
  }

  /* ---------------------------------------------------------------- *
   * 3. Buffers: the sections of the page
   * ---------------------------------------------------------------- */

  var windows = $$(".buffer__content section[data-buffer]");
  /* The tabs of the window: the row of them lives in the tab line, and
     every one of them names the window it scrolls to.  The tabs of the
     tab bar are the pages of the site -- plain links, no script. */
  var tabLineTabs = $(".tab-line__tabs");
  /* The tab line as the page ships it: the journal returns to it when
     the reader leaves a paper and comes back to the index of issues. */
  var defaultTabsHTML = tabLineTabs ? tabLineTabs.innerHTML : "";
  var tabsReplaced = false;
  var activeBuffer = null;
  var activeSectionId = null;

  /* A tab names a buffer; the window that shows that buffer is the one it
     belongs to.  The names are the link — the anchor of a tab may point
     somewhere else (the first tab aims at the top of the buffer). */
  function bufferFor(name) {
    for (var i = 0; i < windows.length; i += 1) {
      if (windows[i].dataset.buffer === name) { return windows[i]; }
    }
    return null;
  }

  /* The buffers of the frame are the windows of the page, in the order the
     page shows them.  `switch-to-buffer' takes the name of one of them. */
  function bufferNames() {
    return windows.map(function (window) { return window.dataset.buffer; });
  }

  function goTo(target) {
    var element = target && target.charAt(0) === "#" ? $(target) : null;
    if (!element) { return; }
    /* In Emacs there is no Back; on the web there is, and a visitor who
       presses it should stay inside the frame.  A switch of a window is
       a step of the history, and `popstate' walks the reader back to
       the window the history names. */
    if (window.history && window.history.pushState) {
      if (window.location.hash !== target) {
        window.history.pushState(null, "", target);
      }
    }
    scrollWindowTo(target, "smooth");
  }

  function scrollWindowTo(target, behavior) {
    var element = target && target.charAt(0) === "#" ? $(target) : null;
    if (!element) { return; }
    var top = element.getBoundingClientRect().top + window.scrollY - chromeHeight();
    window.scrollTo({ top: Math.max(0, top), behavior: behavior || "auto" });
  }

  /* Back, Forward and a hash typed by hand all arrive here; the frame
     moves to the window the history names and the mode line follows. */
  function onHistoryChange() {
    scrollWindowTo(window.location.hash);
    updateModeLine();
  }

  window.addEventListener("hashchange", onHistoryChange);
  window.addEventListener("popstate", onHistoryChange);

  /* The height of the bars that stay on top of the buffer.  A target that
     scrolls under them is a target the reader cannot see. */
  function chromeHeight() {
    var height = 0;
    [".menu-bar", ".tab-bar", ".tab-line", ".header-line"].forEach(function (selector) {
      var element = $(selector);
      if (element) { height += element.getBoundingClientRect().height; }
    });
    return height + 16;
  }

  /* Only the strip of tabs moves sideways.  scrollIntoView would move the
     page as well, and that cancels the scroll the reader is watching. */
  function revealTab(tab) {
    var strip = tab.parentNode;
    if (!strip) { return; }
    var left = tab.offsetLeft - strip.offsetLeft;
    var right = left + tab.offsetWidth;
    if (left < strip.scrollLeft) { strip.scrollLeft = left; }
    else if (right > strip.scrollLeft + strip.clientWidth) {
      strip.scrollLeft = right - strip.clientWidth;
    }
  }

  if (tabLineTabs) {
    tabLineTabs.addEventListener("click", function (event) {
      var tab = event.target.closest ? event.target.closest(".tab") : null;
      if (!tab || !tab.dataset.target) { return; }
      /* A tab of this page is a link as well as a button of the frame:
         the frame owns the scroll (the offset of the chrome, the history
         entry), and the default jump of the anchor does not run beside
         it.  The tabs of the other pages have no `data-target'; they are
         plain links, and the browser turns the page. */
      event.preventDefault();
      goTo(tab.dataset.target);
      var buffer = bufferFor(tab.dataset.buffer);
      if (buffer) { setActiveBuffer(buffer); }
    });
  }

  /* The journal draws its tab line twice over.  The index shows the
     issues; a paper that is open shows its own sections, with the way
     back to the index first.  A window opts in with `data-tabline':
     only the papers do, so the tab line of every other page stays the
     static row it has always been. */
  function paperHeadings(buffer) {
    if (!buffer) { return []; }
    return $$("#" + buffer.id + " h2[id], #" + buffer.id + " h3[id]").filter(function (heading) {
      return !heading.classList.contains("headline");
    });
  }

  function tabMarkup(target, name, buffer) {
    return '<a class="tab" role="tab" href="' + target + '" data-target="' + target +
      '" data-buffer="' + buffer + '" aria-selected="false"><span class="tab__name">' +
      name + "</span></a>";
  }

  function renderTabLine(buffer) {
    if (!tabLineTabs) { return; }
    if (buffer && buffer.dataset.tabline === "sections") {
      var root = buffer.dataset.tablineRoot || "#top";
      var rootName = buffer.dataset.tablineRootName || "← back";
      var marks = [];
      if (root.charAt(0) === "#") {
        /* The way back is a window of this page: the frame owns the
           scroll, as it does for every tab of the line. */
        var rootEl = $(root);
        var rootBuffer = rootEl && rootEl.dataset.buffer ? rootEl.dataset.buffer : "*scratch*";
        marks.push(tabMarkup(root, rootName, rootBuffer));
      } else {
        /* The way back leaves the page: a paper is a page of its own,
           and the tab that returns to the index is a plain link -- the
           browser turns the page, the way it does for the site tabs. */
        marks.push('<a class="tab" role="tab" href="' + root + '" aria-selected="false">' +
          '<span class="tab__name">' + rootName + "</span></a>");
      }
      paperHeadings(buffer).forEach(function (heading) {
        marks.push(tabMarkup("#" + heading.id, heading.textContent, buffer.dataset.buffer));
      });
      tabLineTabs.innerHTML = marks.join("");
      tabsReplaced = true;
    } else if (tabsReplaced) {
      tabLineTabs.innerHTML = defaultTabsHTML;
      tabsReplaced = false;
    }
    activeSectionId = null;
  }

  /* The section of the paper the reader is in: the tab of the window
     follows it, the way the mode line follows the point.  A heading is
     current when it has passed the probe line under the chrome. */
  function markActiveSection() {
    if (!activeBuffer || activeBuffer.dataset.tabline !== "sections") { return; }
    var headings = paperHeadings(activeBuffer);
    if (!headings.length) { return; }
    var probe = window.scrollY + 200;
    var current = headings[0];
    headings.forEach(function (heading) {
      if (heading.getBoundingClientRect().top + window.scrollY - 100 <= probe) { current = heading; }
    });
    if (current.id === activeSectionId) { return; }
    activeSectionId = current.id;
    $$(".tab-line .tab").forEach(function (tab) {
      var isActive = tab.dataset.target === "#" + current.id;
      tab.setAttribute("aria-selected", isActive ? "true" : "false");
      if (isActive) { revealTab(tab); }
    });
  }

  function setActiveBuffer(buffer) {
    if (!buffer || buffer === activeBuffer) { return; }
    activeBuffer = buffer;
    renderTabLine(buffer);

    if (buffer.dataset.tabline === "sections") {
      markActiveSection();
    } else {
      $$(".tab-line .tab").forEach(function (tab) {
        var isActive = tab.dataset.buffer === buffer.dataset.buffer;
        tab.setAttribute("aria-selected", isActive ? "true" : "false");
        if (isActive) { revealTab(tab); }
      });
    }

    if (frameModeLine) {
      if (bufferNameEl) { bufferNameEl.textContent = buffer.dataset.buffer || "*scratch*"; }
      if (modeEl) { modeEl.textContent = "(" + (buffer.dataset.mode || "Fundamental") + ")"; }
    }
  }

  /* The window that owns the top of the viewport is the selected one.
     At the very bottom of the buffer the last window cannot reach the top,
     so the reader is taken to be in it. */
  function currentWindow() {
    var last = windows[windows.length - 1];
    if (!last) { return null; }
    if (window.scrollY + window.innerHeight >= doc.documentElement.scrollHeight - 2) {
      return last;
    }
    var probe = window.scrollY + 140;
    var found = windows[0];
    for (var i = 0; i < windows.length; i += 1) {
      var top = windows[i].getBoundingClientRect().top + window.scrollY;
      if (top - 60 <= probe) { found = windows[i]; }
    }
    return found;
  }

  /* ---------------------------------------------------------------- *
   * 4. The mode line of the frame
   * ---------------------------------------------------------------- */

  function lineHeight() {
    var probe = $(".prose, .lead, .window__body p");
    if (probe) {
      var height = parseFloat(window.getComputedStyle(probe).lineHeight);
      if (height && !isNaN(height)) { return height; }
    }
    return 26;
  }

  function updateModeLine() {
    var scrolled = window.scrollY;
    var scrollable = doc.documentElement.scrollHeight - window.innerHeight;
    var percent = scrollable > 0 ? Math.round((scrolled / scrollable) * 100) : 0;
    var line = Math.round(scrolled / lineHeight()) + 1;

    if (positionEl) { positionEl.textContent = "U:" + clamp(percent, 0, 100) + "%-"; }
    if (lineEl) { lineEl.textContent = "L" + line; }

    var buffer = currentWindow();
    if (buffer) { setActiveBuffer(buffer); }
    markActiveSection();
  }

  function tickClock() {
    var now = new Date();
    var hours = ("0" + now.getHours()).slice(-2);
    var minutes = ("0" + now.getMinutes()).slice(-2);
    if (clockEl) { clockEl.textContent = hours + ":" + minutes; }
  }

  /* ---------------------------------------------------------------- *
   * 5. The minibuffer — M-x
   * ---------------------------------------------------------------- */

  var COMMANDS = {
    "yeah": {
      describe: "Start the Yeah agent in this Emacs",
      run: function () { goTo("#scratch"); }
    },
    "yeah-doctor": {
      describe: "Inspect the local diagnostics",
      run: function () { goTo("#status"); }
    },
    "open-file": {
      describe: "Open a file: the installation buffer",
      run: function () { goTo("#install"); }
    },
    "find-file": {
      describe: "Open the File menu of the frame",
      run: function () { openFileMenu(); }
    },
    "switch-to-buffer": {
      describe: "Prompt for a buffer name, and select that buffer in the current window",
      run: function () { openBufferPrompt(); }
    },
    "recenter": {
      describe: "Recentre the buffer on its first line",
      run: function () { window.scrollTo({ top: 0, behavior: "smooth" }); }
    },
    "toggle-theme": {
      describe: "Change between the Emacs themes",
      run: function () { toggleTheme(); }
    },
    "split-window-below": {
      describe: "Split the frame: the two windows side by side",
      run: function () { goTo("#split"); }
    },
    "toggle-frames": {
      describe: "Hide or show the chrome of the frame",
      run: function () { toggleChrome(); }
    },
    "quit": {
      describe: "Close the minibuffer",
      run: function () {}
    }
  };

  var COMMAND_NAMES = Object.keys(COMMANDS).sort();

  var miniState = "closed";   /* closed | command | search | buffer */
  var prefix = null;

  function setMiniState(state) {
    miniState = state;
    if (!echoArea || !minibuffer) { return; }
    var active = state !== "closed";
    echoArea.classList.toggle("is-active", active);
    if (state === "search") {
      setSearchPrompt(0, "");
      minibuffer.placeholder = "search in buffer…";
    } else if (state === "buffer") {
      minibufferPrompt.textContent = "Switch to buffer: ";
      minibuffer.placeholder = "buffer name";
    } else if (state === "command") {
      /* The prompt of the extended command ends in a space, as it does in
         Emacs 30.2 (`lisp/simple.el'). */
      minibufferPrompt.textContent = "M-x ";
      minibuffer.placeholder = "";
    } else {
      /* The frame is quiet: the line it rests on is the command it is
         ready for (`M-x yeah`), and the cursor waits right after it.  The
         prompt of the minibuffer comes back when a command is asked for. */
      minibufferPrompt.textContent = "";
      minibuffer.placeholder = "";
    }
  }

  /* The prompt of the incremental search is the one of Emacs: `I-search: ',
     with the number of the match and the number of the matches in front of
     it, the way `isearch-lazy-count' formats them, and `failing ' in front
     of it when the search finds nothing. */
  function setSearchPrompt(count, query) {
    if (!query) {
      minibufferPrompt.textContent = "I-search: ";
      return;
    }
    minibufferPrompt.textContent = count ? "1/" + count + " I-search: " : "failing I-search: ";
  }

  function openMinibuffer() {
    setMiniState("command");
    minibuffer.value = "";
    minibuffer.focus();
  }

  /* `switch-to-buffer' asks for the name of a buffer in the minibuffer. */
  function openBufferPrompt() {
    setMiniState("buffer");
    minibuffer.value = "";
    minibuffer.focus();
  }

  function closeMinibuffer() {
    if (miniState === "search") { clearSearch(); }
    setMiniState("closed");
    minibuffer.value = "";
    minibuffer.blur();
  }

  function runCommand(text) {
    var name = (text || "").trim();
    if (!name) { closeMinibuffer(); return; }

    var command = COMMANDS[name];
    if (!command) {
      /* Emacs 30.2 refuses a name that is not a command with exactly this
         message (lisp/simple.el: `(unless (commandp function) (error
         "`%s' is not a valid command name" command-name))').  The message
         about a void function belongs to the Elisp reader, not to `M-x'. */
      say("‘" + name + "’ is not a valid command name", "error");
      return;
    }
    say(command.describe, "success");
    closeMinibuffer();
    command.run();
  }

  function completeCommand() {
    var value = minibuffer.value;
    if (!value) { return; }
    var matches = COMMAND_NAMES.filter(function (name) {
      return name.indexOf(value) === 0;
    });
    if (matches.length === 1) {
      minibuffer.value = matches[0];
    } else if (matches.length > 1) {
      say(matches.join("  "));
    }
  }

  /* The completion of `switch-to-buffer' is over the names of the buffers
     of the frame. */
  function completeBuffer() {
    var value = minibuffer.value;
    var matches = bufferNames().filter(function (name) {
      return name.indexOf(value) === 0;
    });
    if (matches.length === 1) {
      minibuffer.value = matches[0];
    } else if (matches.length > 1) {
      say(matches.join("  "));
    }
  }

  /* Next Buffer and Previous Buffer walk the buffers of the frame in a
     cyclic order.  The buffers of this frame are the pages of the site:
     a switch of a buffer fills the window again, and on the site that is
     a turn of the page.  The windows of a page are reached by their tabs,
     by the Buffers menu and by `C-x b'. */
  var siteTabs = $$(".tab--site");

  function stepBuffer(delta) {
    if (!siteTabs.length) { return; }
    var index = -1;
    siteTabs.forEach(function (tab, i) {
      if (tab.getAttribute("aria-selected") === "true") { index = i; }
    });
    if (index < 0) { return; }
    var target = siteTabs[(index + delta + siteTabs.length) % siteTabs.length];
    var href = target && target.getAttribute("href");
    if (href && href !== "#") { window.location.assign(href); }
  }

  /* ---------------------------------------------------------------- *
   * 6. Incremental search — C-s
   * ---------------------------------------------------------------- */

  var searchMarks = [];
  var searchCurrent = null;

  function clearSearch() {
    searchMarks.forEach(function (mark) {
      var parent = mark.parentNode;
      if (!parent) { return; }
      while (mark.firstChild) { parent.insertBefore(mark.firstChild, mark); }
      parent.removeChild(mark);
      parent.normalize();
    });
    searchMarks = [];
    searchCurrent = null;
  }

  function highlightSearch(query) {
    clearSearch();
    if (!query || !content) { return 0; }

    var walker = doc.createTreeWalker(content, NodeFilter.SHOW_TEXT, null);
    var nodes = [];
    var node;
    while ((node = walker.nextNode())) {
      if (!node.nodeValue || !node.nodeValue.trim()) { continue; }
      if (node.parentElement && node.parentElement.closest("button, .mode-line__right")) { continue; }
      nodes.push(node);
    }

    var lower = query.toLowerCase();
    var count = 0;

    nodes.forEach(function (textNode) {
      var text = textNode.nodeValue;
      var haystack = text.toLowerCase();
      var at = haystack.indexOf(lower);
      if (at === -1) { return; }

      var fragment = doc.createDocumentFragment();
      var consumed = 0;
      while (at !== -1) {
        if (at > consumed) {
          fragment.appendChild(doc.createTextNode(text.slice(consumed, at)));
        }
        var mark = doc.createElement("mark");
        mark.className = "isearch";
        mark.appendChild(doc.createTextNode(text.slice(at, at + query.length)));
        fragment.appendChild(mark);
        searchMarks.push(mark);
        count += 1;
        consumed = at + query.length;
        at = haystack.indexOf(lower, consumed);
      }
      if (consumed < text.length) {
        fragment.appendChild(doc.createTextNode(text.slice(consumed)));
      }
      textNode.parentNode.replaceChild(fragment, textNode);
    });

    if (searchMarks.length) {
      searchCurrent = searchMarks[0];
      searchCurrent.classList.add("isearch-current");
      if (searchCurrent.scrollIntoView) {
        searchCurrent.scrollIntoView({ block: "center", behavior: "smooth" });
      }
    }
    return count;
  }

  function openSearch() {
    setMiniState("search");
    minibuffer.value = "";
    minibuffer.focus();
  }

  /* ---------------------------------------------------------------- *
   * 7. Chrome, zoom, copy
   * ---------------------------------------------------------------- */

  function toggleChrome() {
    var off = body.classList.toggle("chrome-off");
    say(off ? "Frame chrome hidden" : "Frame chrome shown");
  }

  var scale = 1;

  function setScale(next) {
    scale = clamp(Math.round(next * 20) / 20, 0.8, 1.4);
    root.style.setProperty("--ui-scale", String(scale));
    say("Zoom " + Math.round(scale * 100) + "%");
  }

  function copyText(text) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      return navigator.clipboard.writeText(text);
    }
    var area = doc.createElement("textarea");
    area.value = text;
    area.setAttribute("readonly", "");
    area.style.position = "fixed";
    area.style.left = "-9999px";
    doc.body.appendChild(area);
    area.select();
    var copied = false;
    try { copied = doc.execCommand("copy"); } catch (error) { copied = false; }
    doc.body.removeChild(area);
    return copied ? Promise.resolve() : Promise.reject(new Error("copy refused"));
  }

  $$("[data-copy-target]").forEach(function (button) {
    button.hidden = false;
    button.addEventListener("click", function () {
      var target = doc.getElementById(button.dataset.copyTarget);
      if (!target) { return; }
      var text = target.textContent.trim();
      copyText(text).then(function () {
        button.textContent = "copied";
        button.classList.add("is-done");
        say("Copied " + text.length + " characters", "success");
        window.setTimeout(function () {
          button.textContent = "copy";
          button.classList.remove("is-done");
        }, 1600);
      }, function () {
        button.textContent = "failed";
        button.classList.add("is-error");
        say("Could not write to the clipboard", "error");
        window.setTimeout(function () {
          button.textContent = "copy";
          button.classList.remove("is-error");
        }, 1600);
      });
    });
  });

  /* ---------------------------------------------------------------- *
   * 8. The commands of the menu bar
   * ---------------------------------------------------------------- */

  var ACTIONS = {
    "toggle-theme": toggleTheme,
    "theme-light": function () { setTheme("light"); say("Theme set to " + themeLabel("light")); },
    "theme-dark": function () { setTheme("dark"); say("Theme set to " + themeLabel("dark")); },
    "zoom-in": function () { setScale(scale + 0.05); },
    "zoom-out": function () { setScale(scale - 0.05); },
    "toggle-chrome": toggleChrome,
    "isearch": openSearch,
    "copy-install": function () {
      var snippet = doc.getElementById("install-vc");
      if (!snippet) { return; }
      copyText(snippet.textContent.trim()).then(function () {
        say("Install command copied", "success");
      }, function () {
        say("Could not write to the clipboard", "error");
      });
    },
    "copy-url": function () {
      copyText(window.location.href).then(function () {
        say("Page address copied", "success");
      }, function () {
        say("Could not write to the clipboard", "error");
      });
    },
    "select-all": function () {
      var selection = window.getSelection();
      if (content) {
        var range = doc.createRange();
        range.selectNodeContents(content);
        selection.removeAllRanges();
        selection.addRange(range);
      }
      say("Selected the whole buffer");
    },
    "new-buffer": function () { openBuffersMenu(); },
    "next-buffer": function () { stepBuffer(1); },
    "previous-buffer": function () { stepBuffer(-1); },
    "switch-to-buffer": function () { openBufferPrompt(); }
  };

  doc.addEventListener("click", function (event) {
    var trigger = event.target.closest("[data-action]");
    if (!trigger) { return; }
    var action = ACTIONS[trigger.dataset.action];
    if (action) {
      event.preventDefault();
      action();
    }
  });

  /* ---------------------------------------------------------------- *
   * 9. The keys Emacs binds
   * ---------------------------------------------------------------- */

  doc.addEventListener("keydown", function (event) {
    var inField = event.target && /^(INPUT|TEXTAREA)$/.test(event.target.tagName);

    if (event.key === "Escape") {
      if (miniState !== "closed") {
        event.preventDefault();
        closeMinibuffer();
      }
      return;
    }

    if (inField) { return; }

    if (event.altKey && (event.key === "x" || event.key === "X")) {
      event.preventDefault();
      openMinibuffer();
      return;
    }

    if (event.ctrlKey && !event.altKey && (event.key === "s" || event.key === "S")) {
      event.preventDefault();
      openSearch();
      return;
    }

    if (event.ctrlKey && !event.altKey && (event.key === "x" || event.key === "X")) {
      event.preventDefault();
      prefix = "C-x";
      say("C-x");
      return;
    }

    if (prefix === "C-x") {
      var key = (event.key || "").toLowerCase();
      prefix = null;
      if (key === "b") { event.preventDefault(); openBufferPrompt(); return; }
      if (key === "f") { event.preventDefault(); openSearch(); return; }
      if (key === "2") { event.preventDefault(); goTo("#split"); return; }
      if (key === "g") { event.preventDefault(); say(""); return; }
      say("");
      return;
    }

    if (event.ctrlKey && !event.altKey && (event.key === "g" || event.key === "G")) {
      event.preventDefault();
      if (miniState !== "closed") { closeMinibuffer(); }
      else { say(""); }
      return;
    }
  });

  minibuffer.addEventListener("keydown", function (event) {
    if (event.key === "Enter") {
      event.preventDefault();
      if (miniState === "search") {
        var count = searchMarks.length;
        say(count === 1 ? "1 match" : count + " matches", count ? "success" : "error");
        setMiniState("closed");
        minibuffer.blur();
      } else if (miniState === "buffer") {
        var name = minibuffer.value.trim();
        var target = bufferFor(name);
        if (!target) {
          say("No buffer matching " + name, "error");
          return;
        }
        closeMinibuffer();
        setActiveBuffer(target);
        goTo("#" + target.id);
        say("Buffer: " + target.dataset.buffer, "success");
      } else {
        runCommand(minibuffer.value);
      }
      return;
    }

    if (event.key === "Tab") {
      event.preventDefault();
      if (miniState === "search") { return; }
      if (miniState === "buffer") { completeBuffer(); return; }
      completeCommand();
      return;
    }

    if (event.key === "Escape") {
      event.preventDefault();
      closeMinibuffer();
    }
  });

  minibuffer.addEventListener("input", function () {
    if (miniState === "search") {
      var query = minibuffer.value.trim();
      var count = highlightSearch(query);
      setSearchPrompt(count, query);
    }
  });

  minibuffer.addEventListener("blur", function () {
    if (miniState !== "closed") {
      if (miniState === "search") { clearSearch(); }
      setMiniState("closed");
    }
  });

  /* Clicking straight into the echo area is the way into the minibuffer:
     the prompt appears as soon as the input holds the focus. */
  minibuffer.addEventListener("focus", function () {
    if (miniState === "closed") { setMiniState("command"); }
  });

  echoArea.addEventListener("click", function (event) {
    if (event.target === echoArea && miniState === "closed") { openMinibuffer(); }
  });

  /* ---------------------------------------------------------------- *
   * 9b. The gallery — every picture of the page opens into one
   * lightbox: full size, zoom, pan, and a flip through every picture
   * the page holds, on a desktop and on a phone.  A click on a
   * screenshot or a diagram used to navigate away; now it opens the
   * lightbox, and the plain links stay for a reader without
   * JavaScript.
   * ---------------------------------------------------------------- */

  var LINK_SELECTOR = "a.shot__open, a.diagram__open";
  var lightbox = null;
  var lbState = null;

  function lbBuild() {
    var el = doc.createElement("div");
    el.className = "lightbox";
    el.setAttribute("role", "dialog");
    el.setAttribute("aria-modal", "true");
    el.setAttribute("aria-label", "The pictures of the page");
    el.hidden = true;
    el.innerHTML =
      '<div class="lightbox__stage"><img class="lightbox__img" alt="" draggable="false"></div>' +
      '<button type="button" class="lightbox__nav lightbox__nav--prev" data-lb="prev" aria-label="Previous picture">&#x2039;</button>' +
      '<button type="button" class="lightbox__nav lightbox__nav--next" data-lb="next" aria-label="Next picture">&#x203a;</button>' +
      '<button type="button" class="lightbox__close" data-lb="close" aria-label="Close the gallery">&#xd7;</button>' +
      '<div class="lightbox__bar">' +
      '<span class="lightbox__name">*Pictures*</span>' +
      '<span class="lightbox__count"></span>' +
      '<span class="lightbox__caption"></span>' +
      '<span class="lightbox__zoom"></span>' +
      '<span class="lightbox__tools">' +
      '<button type="button" class="lightbox__btn" data-lb="zoom-out" aria-label="Zoom out">&#x2212;</button>' +
      '<button type="button" class="lightbox__btn" data-lb="zoom-reset" aria-label="Fit the picture">fit</button>' +
      '<button type="button" class="lightbox__btn" data-lb="zoom-in" aria-label="Zoom in">+</button>' +
      "</span></div>";
    body.appendChild(el);
    return el;
  }

  function lbEntries() {
    /* the pictures the page is showing right now: the theme hides one
     * variant of every diagram, and a hidden picture is not in the
     * gallery the reader sees */
    return $$(LINK_SELECTOR).filter(function (link) {
      var img = link.querySelector("img");
      return img && img.clientWidth > 0 && img.clientHeight > 0;
    }).map(function (link) {
      var img = link.querySelector("img");
      var figure = link.closest("figure");
      var caption = figure && figure.querySelector("figcaption");
      return {
        link: link,
        src: link.getAttribute("href"),
        alt: img ? img.alt : "",
        caption: caption ? caption.textContent.trim() : (img ? img.alt : "")
      };
    });
  }

  function lbZoomLabel() {
    return lbState.scale === 1 ? "fit" : "\u00d7" + (Math.round(lbState.scale * 100) / 100);
  }

  function lbApply() {
    var img = $(".lightbox__img", lightbox);
    img.style.transform = "translate(" + lbState.x + "px, " + lbState.y + "px) scale(" + lbState.scale + ")";
    $(".lightbox__zoom", lightbox).textContent = lbZoomLabel();
    $(".lightbox__count", lightbox).textContent = (lbState.index + 1) + " of " + lbState.entries.length;
    $(".lightbox__caption", lightbox).textContent = lbState.entries[lbState.index].caption || "";
    $(".lightbox__nav--prev", lightbox).disabled = lbState.index === 0;
    $(".lightbox__nav--next", lightbox).disabled = lbState.index === lbState.entries.length - 1;
  }

  function lbClampPan() {
    /* the picture may drift while the window turns; pull it back so a
     * zoomed picture never leaves the stage empty on one side */
    var img = $(".lightbox__img", lightbox);
    var limitX = Math.max(0, (img.clientWidth * (lbState.scale - 1)) / 2 + 40);
    var limitY = Math.max(0, (img.clientHeight * (lbState.scale - 1)) / 2 + 40);
    lbState.x = clamp(lbState.x, -limitX, limitX);
    lbState.y = clamp(lbState.y, -limitY, limitY);
  }

  function lbZoomAt(px, py, factor) {
    var next = clamp(lbState.scale * factor, 1, 8);
    if (next === lbState.scale) { return; }
    var k = next / lbState.scale;
    lbState.x = (lbState.x - px) * k + px;
    lbState.y = (lbState.y - py) * k + py;
    lbState.scale = next;
    if (lbState.scale === 1) { lbState.x = 0; lbState.y = 0; }
    else { lbClampPan(); }
    lbApply();
  }

  function lbShow(index) {
    var entry = lbState.entries[index];
    var img = $(".lightbox__img", lightbox);
    lbState.index = index;
    lbState.scale = 1;
    lbState.x = 0;
    lbState.y = 0;
    img.removeAttribute("src");
    img.src = entry.src;
    img.alt = entry.alt || "";
    lbApply();
    say("Picture " + (index + 1) + " of " + lbState.entries.length);
  }

  function lbMove(step) {
    var next = lbState.index + step;
    if (next < 0 || next >= lbState.entries.length) { return; }
    lbShow(next);
  }

  function lbOpen(entries, index) {
    if (!lightbox) { lightbox = lbBuild(); }
    lbState = { entries: entries, index: index, scale: 1, x: 0, y: 0, focus: doc.activeElement };
    lightbox.hidden = false;
    body.style.overflow = "hidden";
    lbShow(index);
    var close = $("[data-lb='close']", lightbox);
    if (close) { close.focus(); }
    say("The gallery opens; Esc closes, arrows flip, the wheel zooms");
  }

  function lbClose() {
    if (!lightbox) { return; }
    lightbox.hidden = true;
    body.style.overflow = "";
    var back = lbState && lbState.focus;
    lbState = null;
    if (back && typeof back.focus === "function") { back.focus(); }
    var img = $(".lightbox__img", lightbox);
    if (img) { img.removeAttribute("src"); }
  }

  /* the click on a picture of the page: the lightbox opens instead of
   * the browser navigating to the file */
  doc.addEventListener("click", function (event) {
    if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) { return; }
    var link = event.target.closest ? event.target.closest(LINK_SELECTOR) : null;
    if (!link) { return; }
    var entries = lbEntries();
    if (!entries.length) { return; }
    var index = entries.findIndex(function (entry) { return entry.link === link; });
    if (index < 0) { return; }
    event.preventDefault();
    lbOpen(entries, index);
  });

  /* buttons and keys of the lightbox itself; capture, so the keys of
   * the frame (C-s, M-x) wait while a picture is open */
  doc.addEventListener("keydown", function (event) {
    if (!lbState) { return; }
    var handled = true;
    switch (event.key) {
      case "Escape": lbClose(); break;
      case "ArrowLeft": case "p": lbMove(-1); break;
      case "ArrowRight": case "n": lbMove(1); break;
      case "Home": lbShow(0); break;
      case "End": lbShow(lbState.entries.length - 1); break;
      case "+": case "=": lbZoomAt(0, 0, 1.3); break;
      case "-": lbZoomAt(0, 0, 1 / 1.3); break;
      case "0": case "f": lbState.scale = 1; lbState.x = 0; lbState.y = 0; lbApply(); break;
      case "Tab": {
        var focusables = $$("button:not([disabled])", lightbox);
        if (focusables.length) {
          var at = focusables.indexOf(doc.activeElement);
          var nextTab = event.shiftKey ? (at <= 0 ? focusables.length - 1 : at - 1) : (at === focusables.length - 1 || at < 0 ? 0 : at + 1);
          focusables[nextTab].focus();
        }
        break;
      }
      default: handled = false;
    }
    if (handled) { event.preventDefault(); event.stopPropagation(); }
  }, true);

  doc.addEventListener("click", function (event) {
    if (!lbState) { return; }
    var action = event.target.getAttribute ? event.target.getAttribute("data-lb") : null;
    if (!action) { return; }
    if (action === "close") { lbClose(); }
    else if (action === "prev") { lbMove(-1); }
    else if (action === "next") { lbMove(1); }
    else if (action === "zoom-in") { lbZoomAt(0, 0, 1.3); }
    else if (action === "zoom-out") { lbZoomAt(0, 0, 1 / 1.3); }
    else if (action === "zoom-reset") { lbState.scale = 1; lbState.x = 0; lbState.y = 0; lbApply(); }
  });

  /* the stage: the wheel zooms at the cursor, a drag pans a zoomed
   * picture or flips a fitted one, two fingers pinch */
  (function () {
    var stage = null;
    var pointers = {};
    var pinch = null;
    var drag = null;
    var lastTap = 0;

    function stageOf() { return $(".lightbox__stage", lightbox); }

    doc.addEventListener("click", function (event) {
      if (!lbState) { return; }
      /* a click on the dark around the picture closes; a click that
       * finished a flip-drag does not */
      if (event.target === stageOf() && !(drag && drag.flipped)) { lbClose(); }
    });

    doc.addEventListener("wheel", function (event) {
      if (!lbState) { return; }
      var rect = stageOf().getBoundingClientRect();
      var px = event.clientX - rect.left - rect.width / 2;
      var py = event.clientY - rect.top - rect.height / 2;
      lbZoomAt(px, py, Math.exp(-event.deltaY * 0.0015));
      event.preventDefault();
    }, { passive: false });

    doc.addEventListener("pointerdown", function (event) {
      if (!lbState) { return; }
      var rect = stageOf().getBoundingClientRect();
      var inside = event.clientX >= rect.left && event.clientX <= rect.right && event.clientY >= rect.top && event.clientY <= rect.bottom;
      if (!inside) { return; }
      pointers[event.pointerId] = { x: event.clientX, y: event.clientY };
      var ids = Object.keys(pointers);
      if (ids.length === 2) {
        drag = null;
        var a = pointers[ids[0]];
        var b = pointers[ids[1]];
        pinch = { dist: Math.hypot(a.x - b.x, a.y - b.y), midX: (a.x + b.x) / 2, midY: (a.y + b.y) / 2 };
      } else if (ids.length === 1) {
        drag = { x0: event.clientX, y0: event.clientY, x: event.clientX, y: event.clientY, moved: false, flipped: false };
      }
    });

    doc.addEventListener("pointermove", function (event) {
      if (!lbState || !pointers[event.pointerId]) { return; }
      pointers[event.pointerId].x = event.clientX;
      pointers[event.pointerId].y = event.clientY;
      var ids = Object.keys(pointers);
      if (ids.length === 2 && pinch) {
        var a = pointers[ids[0]];
        var b = pointers[ids[1]];
        var dist = Math.hypot(a.x - b.x, a.y - b.y);
        var midX = (a.x + b.x) / 2;
        var midY = (a.y + b.y) / 2;
        var rect = stageOf().getBoundingClientRect();
        lbZoomAt(midX - rect.left - rect.width / 2, midY - rect.top - rect.height / 2, dist / (pinch.dist || 1));
        lbState.x += midX - pinch.midX;
        lbState.y += midY - pinch.midY;
        lbClampPan();
        lbApply();
        pinch = { dist: dist, midX: midX, midY: midY };
        return;
      }
      if (ids.length === 1 && drag) {
        var dx = event.clientX - drag.x;
        var dy = event.clientY - drag.y;
        drag.x = event.clientX;
        drag.y = event.clientY;
        if (Math.abs(event.clientX - drag.x0) > 6 || Math.abs(event.clientY - drag.y0) > 6) { drag.moved = true; }
        if (lbState.scale > 1) {
          lbState.x += dx;
          lbState.y += dy;
          lbClampPan();
          lbApply();
        }
      }
    });

    function releasePointer(event) {
      var wasPinch = Object.keys(pointers).length === 2;
      delete pointers[event.pointerId];
      if (Object.keys(pointers).length < 2) { pinch = null; }
      if (!lbState || !drag) { return; }
      var dx = event.clientX - drag.x0;
      var dy = event.clientY - drag.y0;
      var horizontal = Math.abs(dx) > Math.abs(dy) * 1.4;
      if (lbState.scale === 1 && drag.moved && horizontal && Math.abs(dx) > 40) {
        lbMove(dx < 0 ? 1 : -1);
        drag.flipped = true;
      } else if (!wasPinch && lbState.scale === 1 && !drag.moved && event.pointerType !== "mouse") {
        var now = Date.now();
        if (now - lastTap < 320) {
          var rect = stageOf().getBoundingClientRect();
          lbZoomAt(event.clientX - rect.left - rect.width / 2, event.clientY - rect.top - rect.height / 2, 2.4);
          lastTap = 0;
        } else { lastTap = now; }
      }
      if (Object.keys(pointers).length === 0) { drag = null; }
    }

    doc.addEventListener("pointerup", releasePointer);
    doc.addEventListener("pointercancel", releasePointer);

    doc.addEventListener("dblclick", function (event) {
      if (!lbState) { return; }
      if (event.target !== stageOf() && event.target !== $(".lightbox__img", lightbox)) { return; }
      if (lbState.scale === 1) { lbZoomAt(0, 0, 2.4); }
      else { lbState.scale = 1; lbState.x = 0; lbState.y = 0; lbApply(); }
    });
  })();

  /* ---------------------------------------------------------------- *
   * 10. The frame keeps up with the reader
   * ---------------------------------------------------------------- */

  var scheduled = false;

  function onScroll() {
    if (scheduled) { return; }
    scheduled = true;
    window.requestAnimationFrame(function () {
      scheduled = false;
      updateModeLine();
    });
  }

  window.addEventListener("scroll", onScroll, { passive: true });
  window.addEventListener("resize", function () {
    onScroll();
    tickClock();
  });

  tickClock();
  window.setInterval(tickClock, 15000);
  updateModeLine();
  if (window.location.hash) { scrollWindowTo(window.location.hash); }

  /* The frame starts idle: the echo area waits, and the prompt is empty
     until a command is asked for. */
  setMiniState("closed");
  say("Type M-x for the minibuffer, C-s to search");

})();
