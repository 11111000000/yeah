;;; check-a-read-of-a-binary-file-is-refused.el --- a read of a binary file is refused -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-10 (session-2-4ac805, turn 3) read a
;; 971 139-byte screenshot with `read', the tool returned the raw bytes
;; as text, the journal could write the result only as a stand-in, and
;; the unprotected serialization of the wire ended the run with
;; `json-value-p'.  A text tool owes the model a refusal, not bytes.
;;
;; Since wave i65 a read of a file that holds a NUL byte in its first
;; `yeah-files--binary-sniff-length' characters is refused before its
;; bytes reach the result, and a text file is read exactly as it was.
;;
;; Exit codes: 0 -- the refusal holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-files)
(require 'yeah-result)

(defun yeah-check--write-binary (path)
  "Write a small binary file at PATH and return PATH."
  (with-temp-buffer
    (set-buffer-multibyte nil)
    (insert "text before the byte")
    (insert (unibyte-string 0))
    (insert "text after the byte")
    (write-region (point-min) (point-max) path nil 'silent))
  path)

(let ((failures nil))
  ;; A read of a binary file is refused.
  (let* ((root (make-temp-file "yeah-read-binary" t))
         (binary (yeah-check--write-binary
                  (expand-file-name "screenshot.jpg" root)))
         (result nil))
    (condition-case err
        (setq result (yeah-files--read binary 1 40))
      (error
       (push (format "the read of a binary file crashed instead of refusing: %S"
                     (cdr err))
             failures)))
    (unless (and result (plist-get result :error))
      (push "the read of a binary file was not refused" failures))
    (unless (and result
                 (stringp (plist-get result :error))
                 (string-match-p "read reads text"
                                 (plist-get result :error))
                 (string-match-p "bytes that are not text"
                                 (plist-get result :error)))
      (push "the refusal of the binary read does not name text or bytes" failures))
    (ignore-errors (delete-directory root t)))
  ;; A text file is still read.
  (let* ((root (make-temp-file "yeah-read-text" t))
         (text (expand-file-name "notes.txt" root))
         (result nil))
    (with-temp-buffer
      (insert "the first line\nthe second line\n")
      (write-region (point-min) (point-max) text nil 'silent))
    (condition-case err
        (setq result (yeah-files--read text 1 1))
      (error
       (push (format "the read of a text file crashed: %S" (cdr err))
             failures)))
    (unless (and result (eq t (plist-get result :ok))
                 (string-equal "the first line\n"
                               (plist-get result :content)))
      (push "the read of a text file was refused or failed" failures))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "read-binary: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-a-read-of-a-binary-file-is-refused.el ends here.
