;;; check-the-flight-recorder-observes-a-fatal-sentinel.el -*- lexical-binding: t; no-byte-compile: t -*-
;; The flight recorder observes a fatal sentinel without swallowing it.
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live report of 2026-12-11 named the road the kernel owes its
;; person: «error in process sentinel: Selecting deleted buffer»
;; answered in *Messages*, and the person had no trace to paste.  The
;; flight recorder of wave i92 is that trace.

;; The check runs the real thing in a child Emacs: the recorder is
;; armed, a process sentinel signals an error that nothing catches,
;; and the child dies of it exactly as it would without the recorder.
;; The parent then reads what the child left on the disk.

;; Three things are checked here.
;;
;; 1. The child dies with the error's own exit code (255 in batch):
;;    the recorder did not swallow the error, and it did not take
;;    Emacs down itself (that would be exit 139, the segfault of a
;;    hook that signals).
;; 2. The spool holds the trace of the sentinel error: the symbol,
;;    the data and the frames, on the disk before the crash.
;; 3. The frames name the road of the error: the signal of the
;;    sentinel is in the trace the person sends.

;; Exit codes: 0 -- the fatal sentinel is observed, not swallowed;
;; 1 -- it is not.

;;; Code:

(require 'cl-lib)
(require 'yeah-debug)

(defconst yeah-check--sentinel-error "the-sentinel-signals"
  "The error the sentinel of the child Emacs signals.")

(defun yeah-check--child-path ()
  "Return the path of the child script of this check."
  (expand-file-name "flight-recorder-child.el"
                    (make-temp-file "yeah-debug-child" t)))

(defun yeah-check--write-child (path spool)
  "Write the child script at PATH with its spool at SPOOL."
  (with-temp-file path
    (insert
     (format
      "(require 'yeah-debug)\n\
(let ((yeah-debug-directory %S))\n\
  (yeah-debug-record-on)\n\
  (make-process\n\
   :name \"check-fatal-sentinel\"\n\
   :command (list \"true\")\n\
   :noquery t\n\
   :sentinel (lambda (_process _event)\n\
               (signal 'user-error (list %S))))\n\
  (let ((deadline (+ (float-time) 10)))\n\
    (while (< (float-time) deadline)\n\
      (accept-process-output nil 0.02))))\n"
      spool yeah-check--sentinel-error))))

(defun yeah-check--newest-text (spool)
  "Return the text of the newest trace of the spool at SPOOL."
  (let* ((yeah-debug-directory spool)
         (files (yeah-debug--spool-files)))
    (if files
        (yeah-debug--read-file (car (last files)))
      "")))

(let* ((spool (make-temp-file "yeah-debug-sentinel" t))
       (child (yeah-check--child-path))
       (failures nil)
       (exit nil)
       (trace nil))
  (yeah-check--write-child child spool)
  (setq exit
        (call-process (concat invocation-directory invocation-name)
                      nil nil nil
                      "-Q" "--batch"
                      "-L" (expand-file-name
                            "../../lib"
                            (file-name-directory
                             (or load-file-name default-directory)))
                      "-l" child))
  (setq trace (yeah-check--newest-text spool))
  (cond
   ((eq exit 0)
    (push "the recorder swallowed the fatal sentinel error" failures))
   ((eq exit 139)
    (push "the recorder itself took the child Emacs down (segfault)"
          failures))
   ((not (eq exit 255))
    (push (format "the child died with exit %s, not the error's 255"
                  exit)
          failures)))
  (when (string-empty-p trace)
    (push "the spool holds no trace of the sentinel error" failures))
  (unless (string-match-p "symbol: user-error" trace)
    (push "the trace names no user-error" failures))
  (unless (string-match-p (regexp-quote yeah-check--sentinel-error)
                          trace)
    (push "the trace does not carry the data of the sentinel error"
          failures))
  (unless (string-match-p "^frames:$" trace)
    (push "the trace carries no frames" failures))
  (unless (string-match-p "signal" trace)
    (push "the frames do not name the signal of the sentinel"
          failures))
  (dolist (failure failures)
    (message "flight-recorder-sentinel: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-flight-recorder-observes-a-fatal-sentinel.el ends here
