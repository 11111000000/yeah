;;; yeah-verify.el --- what an effect verified, and what it did not -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; A verification layer answers one question: what was checked, and what
;; was not.  The answer is deliberately narrow.  A layer that ran says
;; what it ran and what it found; a layer that did not run says why.
;; Nothing here starts a server, compiles a file or evaluates the code of
;; the project: the text of the file is read, and the reading is the check.
;;
;; There are two layers, and both of them are named in the report:
;;
;;   syntax -- the text is checked by the reader of its language.  A file
;;             of Elisp is read by `read' with `read-eval-function' bound
;;             to nil, so nothing of the file is evaluated; every other
;;             language is parsed by the tree-sitter grammar of that
;;             language, when this Emacs has one;
;;   flymake -- the diagnostics that the buffer already carries.  Flymake
;;             is never started here: the layer reads the diagnostics that
;;             are already there, and says so when there are none.
;;
;; The result is a plist: the status of the whole verification, the layers
;; that passed, the layers that did not (with the reason), and the
;; diagnostics of the layers that failed.  `yeah-verify-report' turns it
;; into the two lines that the model reads.

;;; Code:

(require 'cl-lib)

(declare-function treesit-language-available-p "treesit.c")
(declare-function treesit-node-p "treesit.c")
(declare-function treesit-node-type "treesit.c")
(declare-function treesit-node-children "treesit.c")
(declare-function treesit-node-start "treesit.c")
(declare-function treesit-buffer-root-node "treesit")
(declare-function flymake-diagnostics "flymake")
(declare-function flymake-diagnostic-text "flymake")

(defgroup yeah-verify nil
  "Honest verification of the text of a file."
  :group 'yeah)

(defcustom yeah-verify-max-bytes (* 1024 1024)
  "The largest text that is verified at all.
A file larger than this is not checked: the report says so and names the
size.  The limit keeps the check of an edit bounded, and a file that big
is rare in a source tree."
  :type 'integer
  :group 'yeah-verify)

(defconst yeah-verify--languages
  '(("el" . elisp)
    ("py" . python) ("pyi" . python)
    ("js" . javascript) ("mjs" . javascript) ("cjs" . javascript)
    ("jsx" . javascript) ("ts" . typescript) ("tsx" . typescript)
    ("c" . c) ("h" . c)
    ("cc" . cpp) ("cpp" . cpp) ("cxx" . cpp) ("hpp" . cpp)
    ("rs" . rust) ("go" . go) ("rb" . ruby) ("lua" . lua)
    ("hs" . haskell) ("sh" . shellscript) ("bash" . shellscript)
    ("json" . json) ("yaml" . yaml) ("yml" . yaml) ("toml" . toml)
    ("md" . markdown) ("sql" . sql)
    ("html" . html) ("htm" . html) ("css" . css))
  "The tree-sitter language of the extension of a file.")

(defun yeah-verify--extension (file)
  "Return the lower-case extension of FILE, or nil."
  (when (stringp file)
    (let ((extension (file-name-extension file)))
      (and (stringp extension)
           (> (length extension) 0)
           (downcase extension)))))

(defun yeah-verify--language (file)
  "Return the tree-sitter language of FILE, or nil when it is unknown."
  (let ((extension (yeah-verify--extension file)))
    (and extension (cdr (assoc extension yeah-verify--languages)))))

(defun yeah-verify--elisp-p (file)
  "Return non-nil when FILE is a file of Elisp source."
  (eq (yeah-verify--language file) 'elisp))

(defun yeah-verify--layer (layer status detail)
  "Return the layer plist of LAYER with STATUS and DETAIL."
  (list :layer layer :status status :detail detail))

(defun yeah-verify--verdict (status detail)
  "Return the verdict of a layer: the cons cell of STATUS and DETAIL."
  (cons status detail))

(defconst yeah-verify--marker 'yeah-verify--the-end-of-the-file
  "The form that ends the text that is read as Elisp.
The reader cannot tell a file that ends with a comment from a file whose
last form is not closed: both end in the middle of the reader.  A form
of its own after the text tells the two apart.")

(defun yeah-verify--elisp-read (text)
  "Return the verdict of reading TEXT as Elisp.
The verdict is the cons cell of a status (`verified', `failed' or
`skipped') and the detail that names it.  Nothing of the text is
evaluated: `read-eval-function' is bound to nil, so the `#.' form of the
reader does not run."
  (with-temp-buffer
    (insert text)
    ;; The marker is a form of its own at the end of the text: when the
    ;; reader reads it, the text before it was read whole.
    (goto-char (point-max))
    (insert "\n" (symbol-name yeah-verify--marker))
    ;; Emacs skips a shebang line when it loads a file, and the reader of
    ;; the harness must read the same file that Emacs would load.
    (goto-char (point-min))
    (when (looking-at "#!")
      (forward-line 1))
    (let ((read-eval-function nil)
          (forms 0)
          (marker-read nil))
      ;; The reader of the harness must not evaluate: the `#.' form of the
      ;; reader runs code at read time, and the text of the file is the
      ;; input of an untrusted project.
      (when read-eval-function
        (error "Yeah-verify: the reader of this Emacs evaluates while reading"))
      (condition-case err
          (progn
            (while (and (not marker-read) (not (eobp)))
              (let ((form (read (current-buffer))))
                (if (eq form yeah-verify--marker)
                    (setq marker-read t)
                  (setq forms (1+ forms)))))
            (if marker-read
                (yeah-verify--verdict
                 'verified
                 (format "the file is readable Elisp (%d form%s)"
                         forms (if (= forms 1) "" "s")))
              (yeah-verify--verdict
               'failed "the file could not be read to its end")))
        (end-of-file
         (yeah-verify--verdict
          'failed
          "the file ends inside a form (a form is not closed)"))
        (error
         (yeah-verify--verdict
          'failed
          ;; The message of the reader is not one message across the
          ;; Emacses: Emacs 29 says "Invalid read syntax", a newer Emacs
          ;; names the `#.' in its words.  The form itself is the same
          ;; form in the text, and the text is what the refusal names.
          (if (and (eq (car-safe err) 'invalid-read-syntax)
                   (string-match-p "#\\." text))
              "the file uses the reader form #., which the harness does not evaluate"
            (format "the file cannot be read as Elisp: %s"
                    (error-message-string err)))))))))

(defun yeah-verify--treesit-ready-p ()
  "Return non-nil when the tree-sitter of this Emacs can be used."
  (condition-case nil
      (progn (require 'treesit) t)
    (error nil)))

(defun yeah-verify--treesit-error-node (node depth)
  "Return the first error node under NODE, or nil.
DEPTH is the depth of NODE in the tree, and it bounds the walk."
  (cond
   ((not (treesit-node-p node)) nil)
   ((eq (treesit-node-type node) 'ERROR) node)
   ((> depth 128) nil)
   (t (cl-loop for child in (treesit-node-children node)
               do (let ((found (yeah-verify--treesit-error-node child (1+ depth))))
                    (when found (cl-return found)))))))

(defun yeah-verify--treesit-parse (text language)
  "Return the verdict of parsing TEXT with the grammar of LANGUAGE.
The verdict is the cons cell of a status and the detail that names it.
The grammar is used only when this Emacs has one: the layer never asks
for a grammar that is not there."
  (cond
   ((not (fboundp 'treesit-language-available-p))
    (yeah-verify--verdict 'skipped "this Emacs has no tree-sitter"))
   ((not (treesit-language-available-p language))
    (yeah-verify--verdict
     'skipped (format "this Emacs has no grammar for %s" language)))
   ((not (yeah-verify--treesit-ready-p))
    (yeah-verify--verdict
     'skipped "the tree-sitter of this Emacs could not be loaded"))
   (t
    (with-temp-buffer
      (insert text)
      (condition-case err
          (let* ((root (treesit-buffer-root-node language))
                 (node (and root (yeah-verify--treesit-error-node root 0))))
            (if node
                (yeah-verify--verdict
                 'failed
                 (format "the parse of %s has an error node at line %d"
                         language
                         (line-number-at-pos (treesit-node-start node))))
              (yeah-verify--verdict
               'verified
               (format "the file parses with the grammar of %s" language))))
        (error
         (yeah-verify--verdict
          'skipped
          (format "the grammar of %s could not be used: %s"
                  language (error-message-string err)))))))))

(defun yeah-verify--syntax (file text)
  "Return the layer plist of the syntax of TEXT, the text of FILE."
  (cond
   ((yeah-verify--elisp-p file)
    (let ((verdict (yeah-verify--elisp-read text)))
      (yeah-verify--layer "syntax" (car verdict) (cdr verdict))))
   ((null (yeah-verify--language file))
    (yeah-verify--layer
     "syntax" 'skipped
     (format "the language of %s is not known to the harness"
             (or (yeah-verify--extension file) "the file"))))
   (t
    (let ((verdict (yeah-verify--treesit-parse text (yeah-verify--language file))))
      (yeah-verify--layer "syntax" (car verdict) (cdr verdict))))))

(defun yeah-verify--diagnostic-text (diagnostic)
  "Return the text of DIAGNOSTIC."
  (if (fboundp 'flymake-diagnostic-text)
      (condition-case nil (flymake-diagnostic-text diagnostic) (error "a diagnostic"))
    (format "%S" diagnostic)))

(defun yeah-verify--flymake (buffer)
  "Return the layer plist of the diagnostics that BUFFER carries.
Flymake is never started here: the layer reads the diagnostics that the
buffer already has, and says that there are none when there are none."
  (if (not (buffer-live-p buffer))
      (yeah-verify--layer "flymake" 'skipped "the buffer is not there")
    (with-current-buffer buffer
      (if (not (bound-and-true-p flymake-mode))
          (yeah-verify--layer "flymake" 'skipped
                              "flymake is not enabled in the buffer")
        (let ((diagnostics (condition-case nil (flymake-diagnostics) (error nil))))
          (if (null diagnostics)
              (yeah-verify--layer
               "flymake" 'skipped
               "flymake is enabled and reports no diagnostic")
            (yeah-verify--layer
             "flymake" 'failed
             (format "flymake reports %d diagnostic%s: %s"
                     (length diagnostics)
                     (if (= (length diagnostics) 1) "" "s")
                     (mapconcat #'yeah-verify--diagnostic-text diagnostics "; ")))))))))

(defun yeah-verify--text-of (buffer)
  "Return the text of BUFFER.
The whole text of the buffer is taken and not the text that the
narrowing of the buffer lets one see: a file is not a window."
  (with-current-buffer buffer
    (save-restriction
      (widen)
      (buffer-substring-no-properties (point-min) (point-max)))))

(defun yeah-verify--run (buffer file text)
  "Return the verification of TEXT, the text of FILE.
BUFFER is the buffer the flymake layer reads; it may be nil when there
is no buffer to read."
  (let* ((bytes (string-bytes text)))
    (if (> bytes yeah-verify-max-bytes)
        (list :status 'unverified
              :verified nil
              :not-verified
              (list (list :layer "syntax"
                          :reason (format "the file is %d bytes and the limit of the verification is %d"
                                          bytes yeah-verify-max-bytes)))
              :diagnostics nil
              :layers nil)
      (let* ((layers (list (yeah-verify--syntax file text)
                            (yeah-verify--flymake buffer)))
             (verified (cl-remove-if-not
                        (lambda (layer) (eq (plist-get layer :status) 'verified))
                        layers))
             (not-verified (cl-remove-if
                            (lambda (layer) (eq (plist-get layer :status) 'verified))
                            layers))
             (failed (cl-remove-if-not
                      (lambda (layer) (eq (plist-get layer :status) 'failed))
                      layers)))
        (list :status (cond
                        (failed 'failed)
                        ((and verified not-verified) 'partial)
                        (verified 'verified)
                        (t 'unverified))
              :verified (mapcar (lambda (layer)
                                   (list :layer (plist-get layer :layer)
                                         :detail (plist-get layer :detail)))
                                 verified)
              :not-verified (mapcar (lambda (layer)
                                       (list :layer (plist-get layer :layer)
                                             :reason (plist-get layer :detail)))
                                     not-verified)
              :diagnostics (mapcar (lambda (layer) (plist-get layer :detail)) failed)
              :layers layers)))))

(defun yeah-verify-buffer (buffer &optional file)
  "Return the verification of BUFFER, the text of FILE.
FILE names the file that the text belongs to; it is what the language of
the text is taken from.  When it is nil, the file that the buffer visits
is used."
  (if (not (buffer-live-p buffer))
      (list :status 'unverified
            :verified nil
            :not-verified (list (list :layer "syntax"
                                      :reason "the buffer is not there"))
            :diagnostics nil
            :layers nil)
    (yeah-verify--run buffer (or file (buffer-file-name buffer))
                      (yeah-verify--text-of buffer))))

(defun yeah-verify-text (text file &optional buffer)
  "Return the verification of TEXT, the text of FILE.
FILE names the file that the text belongs to; it is what the language of
the text is taken from.  BUFFER is the buffer the flymake layer reads;
when it is nil, that layer says that it did not run.

This is the layer for the text that is on the disk: the text of a file
is read from the file and not from a buffer that may hold another
text."
  (yeah-verify--run buffer file text))

(defun yeah-verify-content (content file)
  "Return the verification of CONTENT, the text of FILE."
  (with-temp-buffer
    (insert content)
    (yeah-verify--run (current-buffer) file content)))

(defun yeah-verify-report (verification)
  "Return the report of VERIFICATION, as the model read it.
The report has two lines: what was verified and what was not.  Every
entry names its layer and says what it found or why it did not run."
  (let ((verified (plist-get verification :verified))
        (not-verified (plist-get verification :not-verified)))
    (format "Verified: %s.\nNot verified: %s."
            (if verified
                (mapconcat (lambda (entry)
                             (format "%s (%s)"
                                     (plist-get entry :layer)
                                     (plist-get entry :detail)))
                           verified "; ")
              "nothing")
            (if not-verified
                (mapconcat (lambda (entry)
                             (format "%s (%s)"
                                     (plist-get entry :layer)
                                     (plist-get entry :reason)))
                           not-verified "; ")
              "nothing"))))

(provide 'yeah-verify)
;;; yeah-verify.el ends here
