;;; check-an-edit-returns-what-it-verified.el --- the edit reports its verification -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The platform promise of Yeah is that every effect returns its own
;; verification: the model learns what the harness checked and what it
;; did not check, and it learns it from the result of the effect and not
;; from a rule it has to remember.
;;
;; The edit is the effect that carries this promise first.  Four things
;; are checked here, and they are checked on the result the model reads.
;;
;; 1. An edit of a file of Elisp that stays readable says so: the report
;;    names the layer that verified and the layer that did not run, and
;;    the layer that did not run says why it did not run.
;; 2. An edit that breaks the file says what is wrong with it: the layer
;;    that failed is named with what it found, and the file is not called
;;    verified.
;; 3. An edit of a file whose language the harness does not know says
;;    that too, and claims no verification of the syntax of that file.
;; 4. The verification is a report and not a veto: the edit that landed
;;    is the edit the model made, and the file on disk holds it.
;;
;; The control of the claim is the edit without the report: when the
;; report is removed from the result, the check must fail by its own
;; assertion.
;;
;; No network is touched and no model is called.
;;
;; Exit codes: 0 -- the edit names what it verified and what it did not;
;; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-result)
(require 'yeah-tools)

(defun yeah-check--edit (path old-str new-str)
  "Call the edit tool of the registry and return its result."
  (yeah-tools-dispatch "edit" (list path old-str new-str)))

(defun yeah-check--layers (entries)
  "Return the names of the layers of ENTRIES."
  (mapcar (lambda (entry) (plist-get entry :layer)) entries))

(defun yeah-check--file-text (path)
  "Return the text of the file PATH."
  (with-temp-buffer
    (insert-file-contents path)
    (buffer-string)))

(let* ((failures nil)
       (directory (make-temp-file "yeah-verify-check" t))
       (elisp-file (expand-file-name "calc.el" directory))
       (unknown-file (expand-file-name "notes.yeahcheck" directory)))
  (unwind-protect
      (progn
        ;; 1. An edit that keeps the file of Elisp readable.
        (with-temp-file elisp-file
          (insert "(defun add (a b)\n  (+ a b))\n"))
        (let* ((result (yeah-check--edit elisp-file "  (+ a b))\n" "  (+ a b)) ;; the sum\n"))
               (text (yeah-result-model-text result))
               (metadata (plist-get result :metadata)))
          (unless (string-match-p "Verified:" text)
            (push (format "the result the model reads names no verified layer: %S" text)
                  failures))
          (unless (string-match-p "Not verified:" text)
            (push (format "the result the model reads names no layer that was not verified: %S"
                          text)
                  failures))
          (unless (string-match-p "readable Elisp" text)
            (push (format "the result does not say that the file is readable Elisp: %S" text)
                  failures))
          (unless (member "syntax" (yeah-check--layers (plist-get metadata :verified)))
            (push (format "the metadata carries no verified syntax layer: %S" metadata)
                  failures))
          (unless (plist-get metadata :not-verified)
            (push "the metadata carries no layer that was not verified" failures))
          (dolist (entry (plist-get metadata :not-verified))
            (unless (and (plist-get entry :layer) (plist-get entry :reason))
              (push (format "a layer that was not verified names no reason: %S" entry)
                    failures)))
        ;; The edit that landed is the edit the model made.
        (unless (string-match-p "the sum" (yeah-check--file-text elisp-file))
          (push "the edit of the file of Elisp did not land on the disk" failures))
        ;; 2. An edit that breaks the file of Elisp.
        (let* ((result (yeah-check--edit elisp-file "  (+ a b)) ;; the sum\n" "  (+ a b)\n"))
               (text (yeah-result-model-text result))
               (metadata (plist-get result :metadata)))
          (unless (string-match-p "Not verified:" text)
            (push (format "the result of the broken edit names no layer that was not verified: %S"
                          text)
                  failures))
          (unless (string-match-p "ends inside a form\\|cannot be read as Elisp" text)
            (push (format "the result of the broken edit does not say what is wrong with the file: %S"
                          text)
                  failures))
          (when (member "syntax" (yeah-check--layers (plist-get metadata :verified)))
            (push (format "the broken file is called verified: %S" metadata) failures))
          (unless (plist-get metadata :not-verified)
            (push "the metadata of the broken edit carries no layer that was not verified"
                  failures))
          ;; The verification is a report and not a veto: the broken edit
          ;; landed on the disk as well.
          (let ((text (yeah-check--file-text elisp-file)))
            (when (string-match-p "the sum" text)
              (push "the broken edit did not land on the disk: the verification undid the edit"
                    failures))
            (unless (string-match-p (regexp-quote "  (+ a b)\n") text)
              (push (format "the file on disk does not hold the text of the broken edit: %S"
                            text)
                    failures))))
        ;; 3. A file whose language the harness does not know.
        (with-temp-file unknown-file
          (insert "the sum of two numbers\n"))
        (let* ((result (yeah-check--edit unknown-file "two numbers" "three numbers"))
               (text (yeah-result-model-text result))
               (metadata (plist-get result :metadata)))
          (unless (string-match-p "not known to the harness" text)
            (push (format "the result does not say that the language is unknown: %S" text)
                  failures))
          (when (member "syntax" (yeah-check--layers (plist-get metadata :verified)))
            (push (format "the syntax of a file of an unknown language is called verified: %S"
                          metadata)
                  failures)))
        )
    (ignore-errors (delete-directory directory t)))
  (dolist (failure failures)
    (message "edit verification: %s" failure))
  (kill-emacs (if failures 1 0))))

;;; check-an-edit-returns-what-it-verified.el ends here
