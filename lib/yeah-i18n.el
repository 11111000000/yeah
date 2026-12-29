;;; yeah-i18n.el --- the catalog of the person's language -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; One mechanism, languages as data.  Every user-facing string of the
;; kernel and of the phone goes through `yeah-tr' with its English
;; source text as the key; a language is a data file that registers a
;; catalog (`yeah-i18n-register'), and the mechanism knows no language
;; of its own.  A key the catalog does not carry falls back to the
;; English text -- never to an error -- so a partial catalog is a valid
;; intermediate state of the migration, and the release audit is what
;; demands completeness.
;;
;; `yeah-i18n-audit' is the backbone of adding translations: it reads
;; the source files as Elisp forms (the language reads itself), collects
;; the literal keys of every `yeah-tr' / `yeah-trn' call, and names the
;; missing entries, the dead entries, the format-specifier mismatches
;; and the non-literal keys.  The workflow of a new string: write the
;; English text at the call site, run the audit, fill the entry it
;; names, run the audit again.  A new language: one data file and one
;; symbol in the choice of `yeah-language'; the mechanism does not
;; change.
;;
;; Model-facing text (the disciplines, the nudges, the tool
;; descriptions, the journal vocabulary) is not user-facing and does
;; not go through the catalog; the one clause that names the answer
;; language reads `yeah-language' directly.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defgroup yeah-i18n nil
  "The catalog of the person's language."
  :group 'yeah)

(defcustom yeah-language 'en
  "The language of the person using the interface.
The English source text is the key of every catalog entry; a language
other than English loads its data file (`yeah-i18n-ru' for Russian)
and reads its catalog.  A key the catalog does not carry answers with
the English text, never with an error.  The setting is a preference of
the person, read at render time and at prompt-build time; it is not
run context and does not leak into sessions."
  :type '(choice (const :tag "English" en)
                 (const :tag "Russian" ru))
  :group 'yeah-i18n)

(defvar yeah-i18n--catalogs nil
  "Alist (LANG . HASH) of the registered catalogs.
HASH maps the English source text to its translation: a string, or a
vector of plural forms for the entries `yeah-trn' reads.  Data files
register through `yeah-i18n-register'; the mobile layer merges its own
entries into the same language hash.")

(defvar yeah-i18n--plural-rules nil
  "Alist (LANG . FN) of the plural-index rules.
FN takes the count N and answers the index of the plural form: 0 for
the singular, 1 for the next form, and so on.  A language without a
registered rule uses the two-form default of `yeah-i18n--default-plural'.")

(defvar yeah-i18n--load-tried nil
  "The languages whose data file was already looked for.
A failed `require' is not cached by Emacs; without this list every
call of `yeah-tr' in an unregistered language would walk the
`load-path' again.")

(defun yeah-i18n-register (lang entries &optional plural-rule)
  "Merge ENTRIES into the catalog of LANG; install PLURAL-RULE when given.
ENTRIES is an alist (ENGLISH-TEXT . TRANSLATION); TRANSLATION is a
string, or a vector of plural forms.  Merging, not replacing: the
kernel data file and the mobile data file of one language add to the
same hash, and a later registration of one key wins."
  (let ((hash (or (cdr (assq lang yeah-i18n--catalogs))
                  (let ((h (make-hash-table :test 'equal)))
                    (push (cons lang h) yeah-i18n--catalogs)
                    h))))
    (dolist (entry entries)
      (puthash (car entry) (cdr entry) hash))
    (when plural-rule
      (setf (alist-get lang yeah-i18n--plural-rules) plural-rule))
    hash))

(defun yeah-i18n-language ()
  "Return `yeah-language' as a symbol; a string setting is interned.
The public accessor of the setting: the surfaces and the prompt clause
read the language through it, never through the raw variable."
  (if (stringp yeah-language) (intern yeah-language) yeah-language))

(defalias 'yeah-i18n--lang 'yeah-i18n-language)

(defconst yeah-i18n--language-names
  '((en . "English") (ru . "Russian"))
  "The English name of each answer language, as the prompt names it.
The prompt instruction is English on every road; the name it inserts
is the language the person reads.  A new language adds its name here
and its data file to the catalog; the mechanism itself does not
change.")

(defun yeah-i18n-language-name ()
  "Return the English name of the answer language of the person.
The setting of the person governs the answer, not the language of the
question (the owner's decision of 2026-12-29).  An unknown setting
answers English -- the default, never an error."
  (or (cdr (assq (yeah-i18n-language) yeah-i18n--language-names))
      "English"))

(defun yeah-i18n--catalog (lang)
  "Return the catalog hash of LANG, loading its data file once.
The data file of LANG is `yeah-i18n-LANG'; a language without a data
file answers nil, and the caller falls back to English."
  (or (cdr (assq lang yeah-i18n--catalogs))
      (unless (memq lang yeah-i18n--load-tried)
        (push lang yeah-i18n--load-tried)
        (require (intern (format "yeah-i18n-%s" lang)) nil t)
        (cdr (assq lang yeah-i18n--catalogs)))))

(defun yeah-i18n--default-plural (n)
  "The two-form plural index of N: 0 for one, 1 for the rest."
  (if (= n 1) 0 1))

(defun yeah-tr (key &rest args)
  "Translate KEY, the English source text, into `yeah-language'.
A key the catalog does not carry answers KEY itself -- the fallback is
the English text, never an error.  ARGS, when given, are the arguments
of `format' applied to the translated text.  A plural entry (a vector)
answers its first form; counted strings go through `yeah-trn'."
  (let* ((lang (yeah-i18n--lang))
         (entry (unless (eq lang 'en)
                  (when-let* ((catalog (yeah-i18n--catalog lang)))
                    (gethash key catalog))))
         (text (cond ((stringp entry) entry)
                     ((vectorp entry) (aref entry 0))
                     (t key))))
    (if args (apply #'format text args) text)))

(defun yeah-trn (one many n &rest args)
  "Translate the counted string of N: ONE for one, MANY for the rest.
The English pair is the key; the catalog of `yeah-language' may carry
a vector of plural forms under ONE, and the plural rule of the
language picks the form.  Without an entry the English pair answers
by the English rule (N = 1 picks ONE).  ARGS feed `format'."
  (let* ((lang (yeah-i18n--lang))
         (entry (unless (eq lang 'en)
                  (when-let* ((catalog (yeah-i18n--catalog lang)))
                    (gethash one catalog))))
         (text (cond
                ((vectorp entry)
                 (let* ((rule (or (cdr (assq lang yeah-i18n--plural-rules))
                                  #'yeah-i18n--default-plural))
                        (idx (funcall rule n)))
                   (aref entry (min idx (1- (length entry))))))
                ((stringp entry) entry)
                (t (if (= n 1) one many)))))
    (if args (apply #'format text args) text)))

(defun yeah-i18n--format-letters (text)
  "Return the conversion letters of the `format' specifiers of TEXT.
\"%%\" is a literal percent and carries no argument; the flags, the
width and the precision are free to differ between a key and its
translation, the letters and their order are not -- `format' of Elisp
has no positional arguments, so a reordering would feed the wrong
argument to the wrong verb."
  (let ((letters nil)
        (clean (replace-regexp-in-string "%%" "" text)))
    (with-temp-buffer
      (insert clean)
      (goto-char (point-min))
      (while (re-search-forward
              "%[-+ #0]*[0-9]*\\(?:\\.[0-9]+\\)?\\([a-zA-Z]\\)" nil t)
        (push (match-string 1) letters)))
    (nreverse letters)))

(defun yeah-i18n--walk-forms (form visit)
  "Call VISIT on every cons of FORM, skipping quoted data.
The walk is the reason the audit is not a regex: Elisp reads Elisp,
and a call inside a lambda, a let or a macro body is found where a
line scan would miss it."
  (cond
   ((consp form)
    ;; Quoted data is not code: a yeah-tr inside a quote is a datum,
    ;; not a call site.  A backquote is skipped whole -- its unquotes
    ;; live only inside it.  The backquote symbol is interned, not
    ;; written: the reader macro of the backquote would eat the list.
    (unless (memq (car form) (list 'quote 'function (intern "`")))
      (funcall visit form)
      (if (memq (car form) '(defun defmacro defsubst))
          ;; The tail of a definition is (NAME ARGLIST BODY...), not a
          ;; call of NAME: the mechanism's own (defun yeah-tr ...)
          ;; would read as a dynamic call of itself.  Walk the arglist
          ;; and each body form, never the tail as one form.
          (progn
            (yeah-i18n--walk-forms (caddr form) visit)
            (mapc (lambda (body)
                    (yeah-i18n--walk-forms body visit))
                  (cdddr form)))
        (yeah-i18n--walk-forms (car form) visit)
        (yeah-i18n--walk-forms (cdr form) visit))))
   ((vectorp form)
    (mapc (lambda (elt) (yeah-i18n--walk-forms elt visit)) form))))

(defun yeah-i18n--entry-letters-ok-p (key entry)
  "Non-nil when every form of ENTRY carries the format letters of KEY."
  (let ((want (yeah-i18n--format-letters key)))
    (if (vectorp entry)
        (cl-every (lambda (form)
                    (equal want (yeah-i18n--format-letters form)))
                  entry)
      (equal want (yeah-i18n--format-letters entry)))))

(defun yeah-i18n-audit (files lang)
  "Audit the catalog of LANG against the call sites in FILES.
Return a plist:
  :missing     the literal keys called but absent from the catalog;
  :dead        the catalog entries no call site of FILES names;
  :specs       the keys whose translation carries different `format'
               conversion letters than the key, or whose English
               `yeah-trn' pair differs within itself;
  :dynamic     the files holding a `yeah-tr'/`yeah-trn' call whose key
               is not a literal string;
  :unreadable  the files that did not read as Elisp.
  :call-sites  the number of distinct literal keys the files name --
               the vacuity guard: a report of zero call sites is a
               report about nothing, and a completeness check reads
               this number before it believes the empty lists.
For LANG `en' the English text is the key itself, so :missing, :dead
and the catalog side of :specs are empty; the call sites are still
walked, and a non-literal key or a broken English pair is named.  The
caller owns the scope: the audit of one repository passes the files of
that repository and the catalog its data files registered."
  (let ((catalog (unless (eq lang 'en) (yeah-i18n--catalog lang)))
        (keys (make-hash-table :test 'equal))
        (pairs nil) (dynamic nil) (unreadable nil))
    (dolist (file files)
      (with-temp-buffer
        (insert-file-contents file)
        (set-syntax-table emacs-lisp-mode-syntax-table)
        (goto-char (point-min))
        (let ((done nil))
          (while (not done)
            (let ((form (condition-case nil
                            (read (current-buffer))
                          (end-of-file
                           (setq done t)
                           ;; A clean end reads balanced; an end inside
                           ;; a form is a file that does not read -- the
                           ;; end-of-file condition alone cannot tell
                           ;; the two apart.  `scan-lists' over the
                           ;; Elisp syntax table asks the balance
                           ;; without the mark `check-parens' sets.
                           (unless (condition-case nil
                                       (progn (scan-lists (point-min) 1 0) t)
                                     (error nil))
                             (push file unreadable))
                           nil)
                          (error (push file unreadable) (setq done t) nil))))
              (when form
                (yeah-i18n--walk-forms
                 form
                 (lambda (form)
                   (when (memq (car form) '(yeah-tr yeah-trn))
                     (let ((key (cadr form)))
                       (if (not (stringp key))
                           (push file dynamic)
                         (puthash key t keys)
                         (when (eq (car form) 'yeah-trn)
                           (let ((many (nth 2 form)))
                             (if (not (stringp many))
                                 (push file dynamic)
                               (push (cons key many) pairs)))))))))))))))
    (let ((missing nil) (dead nil) (specs nil))
      (when catalog
        (maphash (lambda (key _value)
                   (unless (gethash key keys)
                     (push key dead)))
                 catalog)
        (maphash (lambda (key _value)
                   (let ((entry (gethash key catalog)))
                     (if (null entry)
                         (push key missing)
                       (unless (yeah-i18n--entry-letters-ok-p key entry)
                         (push key specs)))))
                 keys))
      (dolist (pair pairs)
        (unless (equal (yeah-i18n--format-letters (car pair))
                       (yeah-i18n--format-letters (cdr pair)))
          (push (car pair) specs)))
      (list :missing (nreverse missing)
            :dead (nreverse dead)
            :specs (delete-dups (nreverse specs))
            :dynamic (delete-dups (nreverse dynamic))
            :unreadable (delete-dups (nreverse unreadable))
            :call-sites (hash-table-count keys)))))

(defun yeah-i18n-skeleton (report)
  "Return the alist skeleton of the missing keys of REPORT.
The workflow of a new translation: paste the skeleton into the data
file of the language and fill the values; the audit turns green when
the last value is filled."
  (mapcar (lambda (key) (cons key "")) (plist-get report :missing)))

(provide 'yeah-i18n)
;;; yeah-i18n.el ends here
