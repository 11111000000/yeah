;;; check-the-debrief-file-writes-without-a-tmp.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live report of 2026-12-22 04:41 (the phone): the run crashed,
;; the person asked for the debrief, and the debrief answered the error
;; of a file it could not write -- «/tmp/yeah-debrief.txt» is a road
;; that does not exist on Android, and the one report the person needed
;; after the crash was the report the crash made unwritable.

;; Since this wave the report goes where Emacs keeps its temporary
;; files (`temporary-file-directory'), which the platform makes
;; writable everywhere the kernel runs, and the dump of an oversized
;; handoff field follows the same road.

;; Control: the seds that return the hard /tmp
;;   sed -i 's|(expand-file-name "yeah-debrief.txt" temporary-file-directory)|"/tmp/yeah-debrief.txt"|' lib/yeah-debrief.el
;;   sed -i 's|(file-name-as-directory temporary-file-directory)|"/tmp"|' lib/yeah-builtins.el
;; turn this check red by its own assertion: the defaults point under
;; /tmp, and /tmp is not the temporary-file-directory the check bound.

;;; Code:

(require 'cl-lib)

(let* ((home (make-temp-file "yeah-debrief-no-tmp" t))
       ;; Bound BEFORE the libraries load: the defaults compute from it
       ;; at load time, the way the phone's Emacs computes its own.
       (temporary-file-directory (file-name-as-directory home))
       (failures nil))
  (require 'yeah-debrief)
  (require 'yeah-builtins)
  ;; 1. The default of the report lives under the platform's temporary
  ;;    directory, not under a hard /tmp.
  (setq yeah-debrief-file (default-value 'yeah-debrief-file))
  (unless (string-prefix-p
           (expand-file-name temporary-file-directory)
           (expand-file-name yeah-debrief-file))
    (push (format "the report default ignores the temporary directory: %S"
                  yeah-debrief-file)
          failures))
  ;; 2. The dump of the handoff follows the same road.
  (unless (string= (expand-file-name yeah-handoff--dump-directory)
                   (expand-file-name temporary-file-directory))
    (push (format "the handoff dump ignores the temporary directory: %S"
                  yeah-handoff--dump-directory)
          failures))
  ;; 3. The write the report promises lands, and holds what was given.
  (let ((path (condition-case err
                  ;; A named failure, never a signal: the negative
                  ;; control moves the report's road into a directory
                  ;; that may not exist, and the check answers red by
                  ;; its own word, not by a crash -- the run of the
                  ;; method answers a crashed verifier inconclusive,
                  ;; and inconclusive is not a wall.
                  (yeah-debrief--write-file "the probe of the debrief file")
                (error
                 (push (format "the promised write signaled: %S" (cdr err))
                       failures)
                 nil))))
    (when path
      (unless (file-exists-p path)
        (push "the promised report never landed" failures))
      (let ((body nil))
        (with-temp-buffer
          (insert-file-contents path)
          (setq body (buffer-string)))
        (unless (string= body "the probe of the debrief file")
          (push "the landed report holds another text" failures)))))
  (delete-directory home t)
  (dolist (failure failures)
    (message "debrief-no-tmp: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-debrief-file-writes-without-a-tmp.el ends here
