;;; check-site-frame.el --- the frame of the site is one frame -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The site is a GNU Emacs frame, and a frame is one thing: the reader who
;; turns from the main page to the journal must stay inside the same
;; frame, not land in a page that draws a smaller one.  This check reads
;; the pages of the site -- the front page and the five pages the split
;; of 2026-12-26 made, beside the journal, the comparison, the benchmark
;; and the mobile build -- and holds them to the contract of the frame:
;;
;;   1. every page carries the same site tabs -- one per buffer of the
;;      frame: *scratch*, *how*, *emacs*, *install*, *reference*,
;;      *mobile*, *evidence*, *compare*, *benchmark* and *journal* --
;;      with the hrefs of the pages they name, and exactly one of them is
;;      selected: the tab of the page itself (the page of Yeah Mobile
;;      joined on 2026-12-19; the five pages of the split, 2026-12-26);
;;   2. the Buffers menu of every page lists every buffer of the site
;;      and every window (`data-buffer') of that page, so the menu is the
;;      map of the whole site and not of one page;
;;   3. the File menu of every page opens the pages of the site --
;;      Open Journal…, Open Comparison…, Open Site… -- beside the files
;;      it always held (the owner's decision of 2026-12-11);
;;   4. the footer of the main page is the plain-language map: Comparison
;;      points at the comparison page, and Benchmark points at the
;;      benchmark page, not at another site or a window of the main page;
;;   5. the hero of the main page offers one primary door, not eight
;;      equal ones;
;;   6. the tabs sit on two lines: the tab bar holds the pages and the
;;      tab line holds the windows of the page -- a tab of one line
;;      never sits in the other.
;;
;; The bite is the ordinary one: take any promise away -- delete a site
;; tab, drop a window from the Buffers menu, drop a page from the File
;; menu, mix the site tabs with the window tabs on one line, point the
;; footer Benchmark elsewhere, add a second primary button -- and the
;; check fails by its own assertion.  A frame check
;; that cannot see a broken frame is a comment.
;;
;; Exit codes: 0 -- the pages of the site are one frame; 1 -- they are not.

;;; Code:

(require 'cl-lib)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--root ()
  "Return the root of the project."
  (expand-file-name default-directory))

(defun yeah-check--read (file)
  "Return the text of FILE, or the empty string when it cannot be read."
  (if (file-readable-p file)
      (with-temp-buffer
        (insert-file-contents file)
        (buffer-string))
    ""))

(defun yeah-check--page (name)
  "Return the text of the page NAME of the site."
  (yeah-check--read (expand-file-name name (expand-file-name "site" (yeah-check--root)))))

(defun yeah-check--attribute (tag attribute)
  "Return the value of ATTRIBUTE in the TAG, or nil when the TAG has none.
The match data of the caller is kept: this helper runs its own match
inside `save-match-data', so a loop that walks a page with
`string-match' keeps its place."
  (save-match-data
    (when (string-match (concat attribute "=\"\\([^\"]*\\)\"") tag)
      (match-string 1 tag))))

(defun yeah-check--site-tabs (page)
  "Return the site tabs of PAGE as a list of attribute alists."
  (let ((tabs nil)
        (start 0))
    (while (string-match "<a class=\"tab tab--site\"[^>]*>" page start)
      (let ((tag (match-string 0 page))
            (end (match-end 0)))
        (push `((href . ,(yeah-check--attribute tag "href"))
                (buffer . ,(yeah-check--attribute tag "data-buffer"))
                (selected . ,(yeah-check--attribute tag "aria-selected")))
              tabs)
        (setq start end)))
    (nreverse tabs)))

(defun yeah-check--menu (page name)
  "Return the list of the menu NAME of PAGE, or the empty string."
  (let ((start (string-match (concat "<\\(div\\|details\\) class=\"menu\" data-menu=\"" name "\">") page)))
    (if (not start)
        ""
      (let ((end (string-match "</ul>" page start)))
        (if (not end)
            ""
          (substring page start end))))))

(defun yeah-check--buffers-of (page)
  "Return the names of the windows (`data-buffer') the PAGE carries."
  (let ((names nil)
        (start 0))
    (while (string-match "<\\(section\\|article\\)[^>]*data-buffer=\"\\([^\"]*\\)\"" page start)
      (push (match-string 2 page) names)
      (setq start (match-end 0)))
    (delete-dups (nreverse names))))

(defun yeah-check--fail (format &rest args)
  "Remember a failure of this check."
  (push (apply #'format format args) yeah-check--failures))

(defun yeah-check--label (file)
  "Return the name of the directory of FILE, or \"index\" at the root."
  (let ((dir (file-name-directory file)))
    (if dir
        (file-name-nondirectory (directory-file-name dir))
      "index")))

(defun yeah-check--page-tabs (file expected selected)
  "Check the site tabs of FILE against EXPECTED and SELECTED."
  (let ((page (yeah-check--page file))
        (label (yeah-check--label file)))
    (when (string-empty-p page)
      (yeah-check--fail "the page %s is not to be read" file))
    (let ((tabs (yeah-check--site-tabs page)))
      (unless (= (length tabs) (length expected))
        (yeah-check--fail "%s: the tab bar carries %d site tabs, not %d"
                          label (length tabs) (length expected)))
      (when (equal (mapcar (lambda (tab) (cdr (assq 'buffer tab))) tabs)
                   (mapcar #'car expected))
        (cl-loop for tab in tabs
                 for (name . href) in expected
                 do (unless (string= (cdr (assq 'href tab)) href)
                      (yeah-check--fail "%s: the tab %s points at %s, not at %s"
                                        label name (cdr (assq 'href tab)) href)))
        (let ((chosen (mapcar (lambda (tab) (cdr (assq 'buffer tab)))
                              (cl-remove-if-not
                               (lambda (tab) (string= (cdr (assq 'selected tab)) "true"))
                               tabs))))
          (unless (equal chosen (list selected))
            (yeah-check--fail "%s: the selected site tab is %s, not %s"
                              label (or (car chosen) "none") selected))))
      (let ((menu (yeah-check--menu page "buffers")))
        (when (string-empty-p menu)
          (yeah-check--fail "%s: the page has no Buffers menu" label))
        (dolist (name (mapcar #'car expected))
          (unless (string-match-p (concat ">\\*" (regexp-quote (substring name 1 -1)) "\\*</a>") menu)
            (yeah-check--fail "%s: the Buffers menu does not list %s" label name)))
        (dolist (name (yeah-check--buffers-of page))
          (unless (string-match-p (concat ">\\*" (regexp-quote (substring name 1 -1)) "\\*</a>") menu)
            (yeah-check--fail "%s: the Buffers menu does not list the window %s" label name))))
      (let ((file-menu (yeah-check--menu page "file")))
        (when (string-empty-p file-menu)
          (yeah-check--fail "%s: the page has no File menu" label))
        ;; The pages of the site are opened like files: the owner put
        ;; them back behind Open … on 2026-12-11.
        (dolist (page-href (yeah-check--other-pages file))
          (unless (string-match-p (concat "href=\"" (regexp-quote page-href) "\"") file-menu)
            (yeah-check--fail "%s: the File menu does not open the page %s" label page-href)))
        ;; The two lines of tabs: the tab bar holds the pages, the tab
        ;; line holds the windows of the page.
        (unless (string-match-p "<div class=\"tab-line\" role=\"tablist\" aria-label=\"Windows of this page\">" page)
          (yeah-check--fail "%s: the page has no tab line" label))
        (when (string-match-p "tab--sep" page)
          (yeah-check--fail "%s: the strip and the line are mixed again (a separator sits between the tabs)" label))
        (when (string-match-p "class=\"tab tab--site\"[^>]*data-target" page)
          (yeah-check--fail "%s: a site tab carries a window target" label))))))

;; The pages of the site: the buffer of the page, its directory and its
;; file.  One table feeds the tab bar, the Buffers menu and the File menu
;; of every page, so a page that joins the frame joins it once.
(defconst yeah-check--pages
  '(("*scratch*"   ""             "index.html")
    ("*how*"       "how-it-works/" "how-it-works/index.html")
    ("*emacs*"     "why-emacs/"    "why-emacs/index.html")
    ("*install*"   "install/"      "install/index.html")
    ("*reference*" "reference/"    "reference/index.html")
    ("*mobile*"    "mobile/"       "mobile/index.html")
    ("*evidence*"  "evidence/"     "evidence/index.html")
    ("*compare*"   "comparisons/"  "comparisons/index.html")
    ("*benchmark*" "benchmark/"    "benchmark/index.html")
    ("*journal*"   "journal/"      "journal/index.html")))

;; A paper of the journal shows the tab of the journal as its own.
(defconst yeah-check--papers
  '(("*journal*" "" "journal/paper-1/index.html")
    ("*journal*" "" "journal/paper-2/index.html")))

(defun yeah-check--href (file-dir site-dir)
  "The href of the page in SITE-DIR from the page in FILE-DIR."
  (if (string= file-dir site-dir)
      "#top"
    (let ((file-parts (split-string file-dir "/" t))
          (site-parts (split-string site-dir "/" t)))
      (while (and file-parts site-parts
                  (string= (car file-parts) (car site-parts)))
        (setq file-parts (cdr file-parts)
              site-parts (cdr site-parts)))
      (concat (cl-loop for _ in file-parts concat "../")
              (if site-parts (concat (mapconcat #'identity site-parts "/") "/") "")))))

(defun yeah-check--dir-of (file)
  "The directory of the page FILE, relative to the root of the site."
  (or (file-name-directory file) ""))

(defun yeah-check--expected-tabs (file)
  "The site tabs FILE must carry: a buffer and an href for each."
  (let ((dir (yeah-check--dir-of file)))
    (cl-loop for (buffer page _) in yeah-check--pages
             collect (cons buffer (yeah-check--href dir page)))))

(defun yeah-check--other-pages (file)
  "The hrefs of every page of the site but FILE itself."
  (let ((dir (yeah-check--dir-of file)))
    (delete-dups
     (cl-loop for (_buffer page _file) in yeah-check--pages
              unless (string= page dir)
              collect (yeah-check--href dir page)))))

;; Every page of the table: its tabs, its Buffers menu and its File menu.
(cl-loop for (buffer _page file) in (append yeah-check--pages yeah-check--papers)
         do (yeah-check--page-tabs file (yeah-check--expected-tabs file) buffer))

;; The footer of the main page: the map without the metaphor.
(let ((page (yeah-check--page "index.html")))
  (unless (string-match-p "<a href=\"comparisons/\">Comparison</a>" page)
    (yeah-check--fail "index: the footer has no Comparison"))
  (unless (string-match-p "<a href=\"benchmark/\">Benchmark</a>" page)
    (yeah-check--fail "index: the footer Benchmark does not point at benchmark/"))
  (when (string-match-p "<a href=\"https://github\\.com/11111000000/yeah/blob/main/bench/README\\.md\"[^>]*>Benchmark</a>" page)
    (yeah-check--fail "index: the footer Benchmark still points at GitHub"))
  (let ((primary (let ((start 0)
                       (count 0))
                   (while (string-match "class=\"button button--primary\"" page start)
                     (setq count (1+ count)
                           start (match-end 0)))
                   count)))
    (unless (= primary 1)
      (yeah-check--fail "index: the hero carries %d primary buttons, not 1" primary))))

(dolist (failure (nreverse yeah-check--failures))
  (message "site-frame: %s" failure))
(if yeah-check--failures
    (kill-emacs 1)
  (message "site-frame: the five pages are one frame")
  (kill-emacs 0))

;;; check-site-frame.el ends here.
