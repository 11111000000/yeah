;;; check-the-model-reads-the-flight-recorder-through-tools.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The flight recorder of wave i92 captured the trace, and the person
;; of the live report still had to paste it by hand.  The wave i94
;; gives the model the road the other agents have: the tools
;; `debug_recorder' and `debug_traces' arm the recorder and read its
;; report without a question, and the bridge of the attached placement
;; carries the same report back with one expression --
;; `(yeah-debug-traces-text)' -- so the person answers a question
;; instead of becoming the courier of a debug log.

;; Four things are checked here.
;;
;; 1. The arm of the recorder answers a structured result and arms it.
;; 2. A signal between the arm and the read reaches the answer of
;;    `debug_traces' -- symbol, data and frames -- and the journal of
;;    the bound run holds the error event of the same signal.
;; 3. A bogus action of the arm is refused by name, not answered with
;;    success.
;; 4. The bridge road: a fake bridge program answers the evaluation
;;    of `(yeah-debug-traces-text)' with the printed report, and the
;;    decode of the bridge returns the text the model reads.

;; Exit codes: 0 -- the model reads the recorder; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-bridge)
(require 'yeah-debug)
(require 'yeah-session)
(require 'yeah-todo)

(defun yeah-check--bridge-script (path arguments log)
  "Write a fake bridge program at PATH that logs ARGUMENTS to LOG.
The program answers like an emacsclient that evaluated
`(yeah-debug-traces-text' in an attached Emacs: the printed string of
the report, quoted the way `yeah-bridge--decode' reads it back."
  (with-temp-file path
    (insert "#!/bin/sh\n"
            (format "printf '%%s\\n' \"$*\" > %s\n" log)
            "printf '\"Yeah flight recorder\\ntraces: 1\\n"
            "the bridge trace: (\"error\" \"the bridge road\")\\n\"'\n"))
  (set-file-modes path #o755))

(let* ((failures nil)
       (root (make-temp-file "yeah-debug-tools" t))
       (spool (make-temp-file "yeah-debug-tools-spool" t))
       (bridge-dir (make-temp-file "yeah-debug-bridge" t))
       (session nil)
       (records nil))
  (unwind-protect
      (let ((yeah-session--root root)
            (yeah-debug-directory spool))
        (setq session (yeah-session-open "debug-tools" root))
        (yeah-todo-with-run session "run-1"
          (let ((arm (yeah-debug-recorder-tool "arm")))
            (unless (plist-get arm :ok)
              (push "the arm of the recorder did not answer success"
                    failures))
            (unless yeah-debug--armed
              (push "the arm of the recorder did not arm it" failures))
            (condition-case nil
                (signal 'error (list "the tool road error"))
              (error nil))
            (let ((traces (yeah-debug-traces-tool)))
              (unless (plist-get traces :ok)
                (push "the traces tool did not answer success" failures))
              (let ((text (plist-get traces :content)))
                (unless (and (stringp text)
                             (string-match-p "the tool road error" text))
                  (push "the traces answer carries no trace" failures))
                (unless (and (stringp text)
                             (string-match-p "^frames:$" text))
                  (push "the traces answer carries no frames" failures))))
            (let ((status (yeah-debug-recorder-tool "status")))
              (unless (and (plist-get status :ok)
                           (string-match-p "armed"
                                           (plist-get status :content)))
                (push "the status of the recorder lied" failures)))
            (yeah-debug-recorder-tool "off")
            ;; The bogus action is asked after the off: a refused
            ;; action still signals, and the armed recorder would
            ;; journal that signal as a second error event of the run.
            (condition-case nil
                (progn
                  (yeah-debug-recorder-tool "bogus")
                  (push "a bogus action of the arm answered success"
                        failures))
              (user-error nil)
              (error
               (push "a bogus action of the arm signaled the wrong error"
                     failures)))
            )
         (setq records (yeah-session-records session)))
        ;; 4. The bridge road: the fake program answers the evaluation.
        (let* ((program (expand-file-name "fake-bridge" bridge-dir))
               (log (expand-file-name "arguments" bridge-dir))
               (yeah-bridge-program program))
          (yeah-check--bridge-script program nil log)
          (let ((answer (condition-case nil
                            (yeah-bridge-eval "(yeah-debug-traces-text)")
                          (error nil))))
            (unless (and (stringp answer)
                         (string-match-p "the bridge trace" answer))
              (push "the bridge road carried no report back" failures))
            (let ((arguments (yeah-debug--read-file log)))
              (unless (string-match-p
                       "(yeah-debug-traces-text)"
                       (or arguments ""))
                (push "the bridge was not asked for the traces text"
                      failures))))))
    (ignore-errors (delete-directory root t))
    (ignore-errors (delete-directory spool t))
    (ignore-errors (delete-directory bridge-dir t)))
  (let ((errors
         (cl-remove-if-not
          (lambda (record)
            (equal "error" (plist-get record :type)))
          records)))
    (unless (and (= 1 (length errors))
                 (string-match-p "the tool road error"
                                 (plist-get (car errors) :payload)))
      (push "the bound run journaled no error event of the signal"
            failures)))
  (dolist (failure failures)
    (message "debug-tools: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-model-reads-the-flight-recorder-through-tools.el ends here
