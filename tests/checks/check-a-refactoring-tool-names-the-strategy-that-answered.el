;;; check-a-refactoring-tool-names-the-strategy-that-answered.el --- the strategy behind the name -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; A tool of the platform is named by what the model wants and not by the
;; technology that answers it.  The backend is a strategy behind the name:
;; the tool tries the strategies in order, and the result says which one
;; answered.  A tool that answered with nothing would leave the model
;; without the name of the thing that changed its files, and a refusal
;; without reasons would leave it without the name of the thing that could
;; have changed them.
;;
;; Four things are checked here.
;;
;; 1. A rename of a symbol that occurs in the code of two files renames the
;;    code occurrences, leaves the string and the comment alone (they are
;;    not code), and names the strategy that answered and the files that
;;    changed.
;; 2. A rename of a symbol that does not occur is a refusal, and the
;;    refusal names every strategy and the reason of every one of them.
;; 3. A format of a badly indented file indents it, and the result says
;;    that the indentation is the only thing that changed.
;; 4. A format of a file that is already indented says that nothing
;;    changed.
;;
;; The control of the claim is the refactoring without the strategy of the
;; occurrences: when that strategy cannot answer, the rename cannot happen,
;; and the check must fail by its own assertion.
;;
;; No network is touched, no model is called and no server is started.
;;
;; Exit codes: 0 -- the tools name the strategy that answered; 1 -- they do
;; not.

;;; Code:

(require 'cl-lib)
(require 'yeah-result)
(require 'yeah-tools)

(defun yeah-check--call (name args)
  "Call the tool NAME with ARGS and return its result."
  (yeah-tools-dispatch name args))

(defun yeah-check--text (path)
  "Return the text of the file PATH."
  (with-temp-buffer
    (insert-file-contents path)
    (buffer-string)))

(defun yeah-check--files (metadata)
  "Return the names of the files of METADATA."
  (mapcar #'file-name-nondirectory (plist-get metadata :files)))

(let* ((failures nil)
       (directory (make-temp-file "yeah-refactor-check" t))
       (first (expand-file-name "a.el" directory))
       (second (expand-file-name "b.el" directory))
       (messy (expand-file-name "messy.el" directory)))
  (unwind-protect
      (progn
        (with-temp-file first
          (insert "(defun old-name (x)\n"
                  "  ;; old-name in a comment\n"
                  "  (message \"old-name in a string\")\n"
                  "  (old-name x))\n"))
        (with-temp-file second
          (insert "(defun other ()\n  (old-name 1))\n"))
        ;; 1. A rename that a strategy can do.
        (let* ((result (yeah-check--call "rename-symbol"
                                         (list first "old-name" "new-name" directory)))
               (text (yeah-result-model-text result))
               (metadata (plist-get result :metadata)))
          (unless (string-match-p "occurrences" text)
            (push (format "the result names no strategy that answered: %S" text)
                  failures))
          (unless (member "a.el" (yeah-check--files metadata))
            (push (format "the result names no file that changed: %S" metadata)
                  failures))
          (unless (member "b.el" (yeah-check--files metadata))
            (push (format "the result names no second file that changed: %S" metadata)
                  failures))
          (let ((content (yeah-check--text first)))
            (unless (string-match-p "(new-name x)" content)
              (push (format "the code occurrence was not renamed: %S" content)
                    failures))
            (unless (string-match-p ";; old-name in a comment" content)
              (push (format "the comment was renamed: %S" content) failures))
            (unless (string-match-p "\"old-name in a string\"" content)
              (push (format "the string was renamed: %S" content) failures)))
          (let ((content (yeah-check--text second)))
            (unless (string-match-p "(new-name 1)" content)
              (push (format "the code occurrence of the second file was not renamed: %S"
                            content)
                    failures))))
        ;; 2. A rename that no strategy can do.
        (let* ((result (yeah-check--call "rename-symbol"
                                         (list first "no-such-symbol" "other" directory)))
               (text (yeah-result-model-text result)))
          (unless (string-match-p "eglot" text)
            (push (format "the refusal names no eglot strategy: %S" text) failures))
          (unless (string-match-p "occurrences" text)
            (push (format "the refusal names no occurrences strategy: %S" text) failures))
          (unless (string-match-p "does not occur" text)
            (push (format "the refusal does not say why the strategy did not answer: %S"
                          text)
                  failures)))
        ;; 3. A format of a badly indented file.
        (with-temp-file messy
          (insert "(defun messy (x)\n(let ((y 1))\ny))\n"))
        (let* ((result (yeah-check--call "format-buffer" (list messy)))
               (text (yeah-result-model-text result)))
          (unless (string-match-p "indent" text)
            (push (format "the result of the format names no strategy: %S" text)
                  failures))
          (let ((content (yeah-check--text messy)))
            (unless (string-match-p (regexp-quote "  (let ((y 1))") content)
              (push (format "the file was not indented: %S" content) failures))))
        ;; 4. A format of a file that is already indented.
        (let* ((result (yeah-check--call "format-buffer" (list messy)))
               (text (yeah-result-model-text result)))
          (unless (string-match-p "nothing changed" text)
            (push (format "the result of the second format does not say that nothing changed: %S"
                          text)
                  failures))))
    (ignore-errors (delete-directory directory t)))
  (dolist (failure failures)
    (message "refactoring: %s" failure))
  (kill-emacs (if failures 1 0)))

;;; check-a-refactoring-tool-names-the-strategy-that-answered.el ends here
