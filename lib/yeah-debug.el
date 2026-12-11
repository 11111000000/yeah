;;; yeah-debug.el --- the flight recorder of signaled errors -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:

;; The live report of 2026-12-11 (Igor Bykov) named the road the kernel
;; owes its person: after a command, *Messages* carried «error in
;; process sentinel: Selecting deleted buffer», and the answer of the
;; kernel lived in Messages, not in the records of the run.  Wave i90
;; closed one race of that shape, and the audit of the same day named
;; the sentinel of gptel as a suspect this repository cannot fix here.
;; The next live report needs the trace the person cannot paste by
;; hand: the frames of the error, bounded and redacted, on the disk
;; before the crash can eat them.
;;
;; The flight recorder is that trace.  `signal-hook-function' sees
;; every signaled error before any handler of it runs -- also the
;; error of a process sentinel, also an error a `condition-case' or a
;; `with-demoted-errors' would swallow silently.  The recorder answers
;; three demands with one road:
;;
;;   - it never swallows the error it observes: the signal continues
;;     to its handlers exactly as before, and a sentinel error that
;;     ends a batch Emacs still ends it with its own exit code;
;;   - it never signals itself: a hook that signals takes the whole
;;     Emacs down -- measured on 2026-12-11, Emacs 30.2 answered a
;;     signaling `signal-hook-function' with a segfault (exit 139) --
;;     so the whole body of the recorder is guarded, `quit' included;
;;   - it never grows without bound: the spool keeps the last twenty
;;     traces, one trace is eight kilobytes, and an error that repeats
;;     with the same frames counts instead of writing the same trace
;;     again.
;;
;; The spool is the store, not a cache: every capture is on the disk
;; before the recorder returns, so a crash cannot eat the black box.
;; When a run is bound around the signal (a synchronous error inside
;; the dispatch of a tool), the recorder also writes one `error' event
;; into the journal of that run -- the record the report of a later
;; wave reads.  An asynchronous error -- the sentinel of a process
;; that outlived its turn -- has no run to name, and the spool is its
;; whole road.

;;; Code:

(require 'cl-lib)
(require 'parse-time)
(require 'yeah-events)
(require 'yeah-result)
(require 'yeah-todo)

(defgroup yeah-debug nil
  "The flight recorder of the kernel."
  :group 'yeah)

(defcustom yeah-debug-directory nil
  "Directory where the flight recorder keeps its spool.
When nil, the spool lives under the data home of the kernel."
  :type '(choice (const :tag "Default" nil) directory)
  :group 'yeah-debug)

(defconst yeah-debug--ring-cap 20
  "Maximum number of traces the spool keeps.
The oldest trace is deleted when a new one arrives past the cap.")

(defconst yeah-debug--trace-cap 8192
  "Maximum characters of one trace.
The frames of a deep recursion are cut at this bound, and the cut is
named in the trace itself.")

(defconst yeah-debug--data-cap 512
  "Maximum characters of the printed data of one signal.")

(defconst yeah-debug--secret-runs "[A-Za-z0-9_-]\\{24,\\}"
  "Regular expression of a run that may be a key.
A key of a provider is a long run of token characters; a name of the
kernel is shorter.  The cap errs toward silence, not toward a leaked
key: a long identifier is redacted together with the key.")

(defconst yeah-debug--redaction-marker "[redacted]"
  "The marker that replaces a secret-shaped run.")

(defvar yeah-debug--armed nil
  "Whether the flight recorder is installed on `signal-hook-function'.")

(defvar yeah-debug--previous-hook nil
  "The value of `signal-hook-function' the recorder replaced.
The value is kept while the recorder is armed and restored when it is
disarmed; a hook of somebody else is not eaten.")

(defvar yeah-debug--recording nil
  "Whether the recorder is already capturing a signal.
A signal raised while the recorder writes a trace is the recorder's
own: capturing it would recurse into the signal machinery before any
handler unwinds, and the C stack dies of the recursion -- the guard
that catches the error does not stop the recursion itself.")

(defvar yeah-debug--armed-origin nil
  "Who asked the recorder to run: `manual', `env' or `run'.
The origin decides who may disarm: a run disarms only the arm it
owns, and a standing arm of the environment survives the runs that
came and went around it.")

(defvar yeah-debug--run-depth 0
  "How many kernel runs asked this recorder to observe them.
Nested runs share one process, so the arm of the outermost run lives
until the last of its runs is over.")

(defun yeah-debug--default-directory ()
  "Return the default directory of the spool."
  (let ((home (and (boundp 'yeah-data-home) yeah-data-home)))
    (expand-file-name
     "debug"
     (if (and (stringp home) (not (string-empty-p home)))
         home
       (expand-file-name "yeah" user-emacs-directory)))))

(defun yeah-debug-directory ()
  "Return the directory the spool of the flight recorder lives in."
  (or (and (stringp yeah-debug-directory) yeah-debug-directory)
      (yeah-debug--default-directory)))

(defun yeah-debug--redact-runs (text)
  "Substitute the redaction marker for the secret-shaped matches of TEXT."
  (replace-regexp-in-string
   yeah-debug--secret-runs yeah-debug--redaction-marker text))

(defun yeah-debug--redact (text)
  "Return TEXT with its secret-shaped matches redacted.
A value that is not a string passes through unchanged: the caller
owns its shape."
  (if (stringp text)
      (yeah-debug--redact-runs text)
    text))

(defun yeah-debug--format-value (value)
  "Return VALUE as one short, redacted, printable string.
The print is bounded in depth and length before it is redacted, and a
value that cannot be printed is named instead of signaled."
  (let* ((raw (condition-case nil
                  (let ((print-circle t)
                        (print-length 32)
                        (print-level 6))
                    (format "%S" value))
                (error "<unprintable>")))
         (capped (if (> (length raw) yeah-debug--data-cap)
                     (concat (substring raw 0 yeah-debug--data-cap)
                             " [...]")
                   raw)))
    (yeah-debug--redact capped)))

(defun yeah-debug--format-frames ()
  "Return the frames of the current backtrace, one function per line.
The arguments of a frame are not printed: a backtrace that carries
the arguments of every call carries the data of the person.  The
function of the frame is named, and nothing else."
  (mapconcat
   #'identity
   (delq nil
         (mapcar
          (lambda (frame)
            (let ((name (and (listp frame) (nth 1 frame))))
              (when name
                (yeah-debug--format-value name))))
          (backtrace-frames)))
   "\n"))

(defun yeah-debug--cap-trace (text)
  "Return TEXT cut at the trace cap, with the cut named."
  (if (<= (length text) yeah-debug--trace-cap)
      text
    (concat (substring text 0 (- yeah-debug--trace-cap 40))
            "\n[... cut at the trace cap]\n")))

(defun yeah-debug--entry-text (time symbol data count frames)
  "Return the text of one trace.
TIME is the timestamp line, SYMBOL the error symbol, DATA the printed
data, COUNT how many times this trace repeated and FRAMES the names
of the frames, one per line."
  (yeah-debug--cap-trace
   (concat "time: " time "\n"
           "symbol: " (format "%S" symbol) "\n"
           "count: " (number-to-string count) "\n"
           "data: " data "\n"
           "frames:\n"
           (if (or (not frames) (string-empty-p frames))
               "  (no frames)\n"
             frames)
           "\n")))

(defun yeah-debug--spool-files ()
  "Return the trace files of the spool, oldest first."
  (let ((directory (yeah-debug-directory)))
    (if (file-directory-p directory)
        (sort (directory-files
               directory t "\\`trace-[0-9]+\\.txt\\'")
              #'string<)
      nil)))

(defun yeah-debug--next-file ()
  "Return the path of the next trace file of the spool."
  (let* ((files (yeah-debug--spool-files))
         (last (and files (car (last files))))
         (n 0))
    (when (and last (string-match "trace-\\([0-9]+\\)\\.txt\\'" last))
      (setq n (1+ (string-to-number (match-string 1 last)))))
    (expand-file-name (format "trace-%09d.txt" (max 1 n))
                      (yeah-debug-directory))))

(defun yeah-debug--stable-text (text)
  "Return TEXT without its time and count lines.
Two traces of the same error differ only there; the rest is the trace."
  (replace-regexp-in-string
   "^\\(time\\|count\\): .*\n" "" text))

(defun yeah-debug--read-file (path)
  "Return the text of the file at PATH, or the empty string."
  (condition-case nil
      (with-temp-buffer
        (insert-file-contents path)
        (buffer-substring-no-properties (point-min) (point-max)))
    (error "")))

(defun yeah-debug--read-count (path)
  "Return the count the trace at PATH carries, or 1 when it names none."
  (let ((text (yeah-debug--read-file path)))
    (if (string-match "^count: \\([0-9]+\\)" text)
        (string-to-number (match-string 1 text))
      1)))

(defun yeah-debug--read-time (path)
  "Return the first time the trace at PATH names, or the empty string."
  (let ((text (yeah-debug--read-file path)))
    (if (string-match "^time: \\(.*\\)" text)
        (match-string 1 text)
      "")))

(defun yeah-debug--trim ()
  "Delete the oldest traces past the ring cap."
  (let ((files (yeah-debug--spool-files)))
    (dolist (file (butlast files yeah-debug--ring-cap))
      (condition-case nil
          (delete-file file)
        (error nil)))))

(defun yeah-debug--record (symbol data)
  "Write the trace of SYMBOL and DATA into the spool.
When a run is bound around the signal, also journal one error event
of the trace; a run that is not bound is not invented here."
  (let* ((time (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t))
         (formatted (yeah-debug--format-value data))
         (frames (yeah-debug--format-frames))
         (entry (yeah-debug--entry-text time symbol formatted 1 frames))
         (newest (car (last (yeah-debug--spool-files))))
         (summary (format "signaled %S: %s" symbol formatted)))
    (make-directory (yeah-debug-directory) t)
    (if (and newest
             (string= (yeah-debug--stable-text entry)
                      (yeah-debug--stable-text
                       (yeah-debug--read-file newest))))
        (with-temp-file newest
          (insert (yeah-debug--entry-text
                   (yeah-debug--read-time newest) symbol formatted
                   (1+ (yeah-debug--read-count newest)) frames)))
      (with-temp-file (yeah-debug--next-file)
        (insert entry))
      (yeah-debug--trim))
    (ignore-errors
      (let ((target (yeah-todo-current-journal)))
        (when (consp target)
          (yeah-events-write-with-context
           (car target) "error" (list :run_id (cdr target))
           :payload summary))))))

(defun yeah-debug--on-signal (symbol data)
  "Capture the error SYMBOL and DATA; never signal, never swallow.
`quit' is not an error of the kernel: the interrupt of the person
stays the interrupt of the person.  Everything else is captured.  The
guard catches `quit' too -- a hook that signals takes Emacs down (see
the commentary of this file), and a signal of the recorder itself is
not recorded twice: the recursion of the signal machinery is stopped
before it starts."
  (condition-case nil
      (progn
        (when (and yeah-debug--armed
                   (not yeah-debug--recording)
                   (not (eq symbol 'quit)))
          (let ((yeah-debug--recording t))
            (yeah-debug--record symbol data)))
        nil)
    (error nil)
    (quit nil)))

;;;###autoload
(defun yeah-debug-record-on ()
  "Arm the flight recorder: every signaled error is captured.
The recorder observes errors before their handlers run, so it also
sees the errors a handler would swallow silently.  It does not change
the answer of a handler and it never signals itself.  Return non-nil."
  (interactive)
  (unless yeah-debug--armed
    (setq yeah-debug--previous-hook signal-hook-function
          yeah-debug--armed t
          yeah-debug--armed-origin 'manual
          signal-hook-function #'yeah-debug--on-signal))
  (when (called-interactively-p 'interactive)
    (message "yeah-debug: the flight recorder is armed"))
  t)

;;;###autoload
(defun yeah-debug-record-off ()
  "Disarm the flight recorder.
Errors stop being captured; the spool keeps the traces it already
holds.  Return nil."
  (interactive)
  (when yeah-debug--armed
    (when (eq signal-hook-function #'yeah-debug--on-signal)
      (setq signal-hook-function yeah-debug--previous-hook))
    (setq yeah-debug--armed nil
          yeah-debug--previous-hook nil
          yeah-debug--armed-origin nil))
  (when (called-interactively-p 'interactive)
    (message "yeah-debug: the flight recorder is disarmed"))
  nil)

(defun yeah-debug--arm-for-run ()
  "Arm the recorder for one kernel run.
Nested runs share one arm: the depth counts them, and the arm of
the outermost run lives until the last of its runs is over.  Return
non-nil when the recorder is armed."
  (cl-incf yeah-debug--run-depth)
  (unless yeah-debug--armed
    (yeah-debug-record-on)
    (setq yeah-debug--armed-origin 'run))
  yeah-debug--armed)

(defun yeah-debug--disarm-for-run ()
  "Disarm the recorder of the runs when the last run is over.
The disarm belongs to the runs only: a standing arm of the
environment and a manual arm of the person survive the runs that
came and went around them.  Return non-nil when this call disarmed
the recorder."
  (when (> yeah-debug--run-depth 0)
    (cl-decf yeah-debug--run-depth))
  (when (and (zerop yeah-debug--run-depth)
             yeah-debug--armed
             (eq yeah-debug--armed-origin 'run))
    (yeah-debug-record-off)
    t))

(defconst yeah-debug--env-name "YEAH_DEBUG_RECORD"
  "The environment variable that asks for the standing recorder.")

(defconst yeah-debug--env-true-values '("1" "true" "on" "yes")
  "The values of `YEAH_DEBUG_RECORD' that arm the standing recorder.")

(defconst yeah-debug--env-false-values '("0" "false" "off" "no")
  "The values of `YEAH_DEBUG_RECORD' that leave the recorder off.")

;;;###autoload
(defun yeah-debug-maybe-arm-from-environment ()
  "Arm the recorder when `YEAH_DEBUG_RECORD' asks for it.
The standing recorder is an opt-in of the operator: `1', `true',
`on' and `yes' arm it, `0', `false', `off' and `no' leave it alone,
and an unset or empty variable means nothing was asked.  Any other
value is refused with the answers the variable accepts.  Return
non-nil when the recorder is armed after the call."
  (let ((value (getenv yeah-debug--env-name)))
    (cond
     ((or (null value) (string-empty-p value)) nil)
     ((member (downcase value) yeah-debug--env-true-values)
      (unless yeah-debug--armed
        (yeah-debug-record-on)
        (setq yeah-debug--armed-origin 'env))
      t)
     ((member (downcase value) yeah-debug--env-false-values) nil)
     (t (signal 'user-error
                (list (format
                       "yeah-debug: %s must be 1/true/on/yes or 0/false/off/no, got %s"
                       yeah-debug--env-name value)))))))

(defun yeah-debug--ru-form (n one few many)
  "Return the Russian plural form of N: ONE, FEW or MANY."
  (let ((ten (mod n 10))
        (hundred (mod n 100)))
    (cond
     ((and (>= hundred 11) (<= hundred 14)) many)
     ((= ten 1) one)
     ((memq ten '(2 3 4)) few)
     (t many))))

(defun yeah-debug--format-ago (time)
  "Return TIME in human words: «12 минут назад».
TIME is a time value or an ISO-8601 string; a time that does not
parse is «когда-то» rather than a lie.  The words are Russian
because the reader of the debrief is the person whose Emacs just
froze, not the machine that logged the event."
  (let ((seconds
         (condition-case nil
             (- (float-time)
                (float-time (if (stringp time)
                                (parse-iso8601-time-string time)
                              time)))
           (error nil))))
    (cond
     ((or (not (numberp seconds)) (< seconds 45)) "только что")
     ((< seconds 5400)
      (let ((minutes (max 1 (round (/ seconds 60)))))
        (format "%d %s назад" minutes
                (yeah-debug--ru-form minutes "минуту" "минуты" "минут"))))
     ((< seconds 129600)
      (let ((hours (max 1 (round (/ seconds 3600)))))
        (format "%d %s назад" hours
                (yeah-debug--ru-form hours "час" "часа" "часов"))))
     (t "несколько дней назад"))))

(defun yeah-debug--header-field (name)
  "Return the value of the header field NAME of the current buffer."
  (save-excursion
    (goto-char (point-min))
    (when (re-search-forward
           (concat "^" (regexp-quote name) ": \\(.*\\)$") nil t)
      (match-string 1))))

(defun yeah-debug--parse-file (path)
  "Return the trace plist of the trace file at PATH."
  (with-temp-buffer
    (insert-file-contents path)
    (let* ((time (yeah-debug--header-field "time"))
           (symbol (yeah-debug--header-field "symbol"))
           (count (yeah-debug--header-field "count"))
           (data (yeah-debug--header-field "data"))
           (frames ""))
      (when (re-search-forward "^frames:\n?" nil t)
        (setq frames
              (buffer-substring-no-properties (point) (point-max))))
      (list :file path
            :time (or time "")
            :symbol (and symbol (intern symbol))
            :count (if count (string-to-number count) 1)
            :data (or data "")
            :frames frames))))

;;;###autoload
(defun yeah-debug-traces ()
  "Return the traces of the spool, newest first.
Each trace is a plist with `:file', `:time', `:symbol', `:count',
`:data' and `:frames'."
  (mapcar #'yeah-debug--parse-file
          (reverse (yeah-debug--spool-files))))

(defun yeah-debug--report-text ()
  "Return the text of the report of every trace, newest first.
The header names the Emacs, the time, the count and the spool; the
traces follow it.  One builder serves two roads: the file the person
sends and the string the bridge carries back."
  (let ((traces (yeah-debug-traces)))
    (with-temp-buffer
      (insert "Yeah flight recorder\n"
              (format "emacs: %s\n" emacs-version)
              (format "time: %s\n"
                      (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t))
              (format "traces: %d\n" (length traces))
              (format "spool: %s\n" (yeah-debug-directory))
              "\n")
      (dolist (trace traces)
        (goto-char (point-max))
        (insert-file-contents (plist-get trace :file))
        (insert "\n"))
      (buffer-substring-no-properties (point-min) (point-max)))))

;;;###autoload
(defun yeah-debug-traces-text ()
  "Return the report of every trace as one string.
The bridge of the attached placement evaluates this one expression
and the whole report travels back as one answer: the person sends
nothing by hand, and the model reads the same text the file of
`yeah-debug-dump-traces' carries."
  (yeah-debug--report-text))

;;;###autoload
(defun yeah-debug-dump-traces (&optional directory)
  "Write one report of every trace into DIRECTORY and return its path.
DIRECTORY defaults to the spool directory.  The report carries the
version of Emacs, the time, the number of the traces and the traces
themselves: the person sends one file instead of a screenshot."
  (interactive)
  (let* ((target (or directory (yeah-debug-directory)))
         (path (expand-file-name
                (format-time-string "report-%Y%m%dT%H%M%SZ.txt" nil t)
                target))
         (text (yeah-debug--report-text)))
    (make-directory target t)
    (with-temp-file path
      (insert text))
    (when (called-interactively-p 'interactive)
      (message "yeah-debug: the report is at %s" path))
    path))


(defun yeah-debug-recorder-tool (action)
  "Arm or disarm the flight recorder by ACTION and answer the run.
ACTION is one of \"arm\", \"off\" or \"status\".  The tool is the road
of the model: it changes the observation of the session and nothing
else, so it needs no question of the person."
  (unless (member action '("arm" "off" "status"))
    (signal 'user-error
            (list "debug_recorder: the action must be arm, off or status")))
  (pcase action
    ("arm" (yeah-debug-record-on)
           (yeah-result-ok "The flight recorder is armed: every signaled
error of this Emacs is captured, bounded and redacted. Ask the person
to repeat what failed, then read the traces with debug_traces."
                            (list :kind "debug" :armed t)))
    ("off" (yeah-debug-record-off)
           (yeah-result-ok "The flight recorder is disarmed; the spool
keeps the traces it already holds."
                            (list :kind "debug")))
    ("status" (yeah-result-ok
               (format "The flight recorder is %s; the spool holds %d trace(s)."
                       (if yeah-debug--armed "armed" "disarmed")
                       (length (yeah-debug--spool-files)))
               (list :kind "debug"
                     :armed (if yeah-debug--armed t :false))))))

(defun yeah-debug-traces-tool ()
  "Return the report of every trace of the flight recorder.
The answer is the text of the report: the header and the traces,
redacted already.  The spool is bounded, so the answer is bounded."
  (yeah-result-ok (yeah-debug-traces-text)
                   (list :kind "debug")))

(defun yeah-debug-tools ()
  "Return the tool specifications of the flight recorder."
  (list
   (list :name "debug_recorder"
         :description
         "Arm, disarm or ask the status of the flight recorder of this Emacs. Arm it before asking the person to repeat a failure, then read what it captured with debug_traces. The recorder observes errors without swallowing them and changes nothing but its own bounded spool."
         :input (list (list :name "action" :type 'string))
         :kind "other"
         :risk "session"
         :resource "debug-recorder"
         :handler #'yeah-debug-recorder-tool)
   (list :name "debug_traces"
         :description
         "Return the report of the flight recorder: the header and every captured trace, newest first, redacted and bounded. Read it after the person repeated a failure with the recorder armed."
         :input nil
         :kind "other"
         :risk "read"
         :resource "debug-recorder"
         :handler #'yeah-debug-traces-tool)))

(provide 'yeah-debug)
;;; yeah-debug.el ends here
