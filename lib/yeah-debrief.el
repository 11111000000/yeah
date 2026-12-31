;;; yeah-debrief.el --- one report of what just happened -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The freeze reports of 2026-12-11 arrived as words: «повторилось,
;; висело ~N секунд».  The kernel held the evidence -- the spool of
;; the flight recorder, the stall records of the journal, the tail of
;; *Messages* -- but the person had no command that assembled it, and
;; the model had to ask for the pieces by hand.
;;
;; The debrief is that command.  `M-x yeah-debrief' writes one
;; report: the version of Emacs, the libraries that answer, the
;; environment, the last events in words, the tail of *Messages* and
;; what to do next.  The same text serves the model through the tool
;; `debrief_text', so the person and the agent read one report, not
;; two truths.
;;
;; The human report speaks Russian and carries no stack: its reader
;; is the person whose Emacs just froze.  The full detail -- the
;; frames of every trace -- is one argument away, and the model asks
;; for it itself.

;;; Code:

(require 'cl-lib)
(require 'yeah-i18n)
(require 'yeah-debug)
(require 'yeah-events)
(require 'yeah-journal-query)
(require 'yeah-result)
(require 'yeah-session)

(declare-function yeah-bridge-available-p "yeah-bridge" ())

(defgroup yeah-debrief nil
  "The debrief: one report of what just happened."
  :group 'yeah)

(defcustom yeah-debrief-file
  (expand-file-name "yeah-debrief.txt" temporary-file-directory)
  "Where `M-x yeah-debrief' writes its report for the person.
The file is written before any clipboard is asked to carry the
text: a half-alive Emacs still leaves the report on the disk."
  :type 'file
  :group 'yeah-debrief)

(defconst yeah-debrief--events-limit 3
  "How many events the human report names.
The full detail of every trace stays one argument away; the first
screen owes the person the shape of the evening, not the whole
stack.")

(defconst yeah-debrief--messages-cap 2048
  "Maximum characters of the *Messages* tail.
The tail is the road sentinel errors actually travel; it is cut at
the end and redacted with the rules of the flight recorder.")

(defconst yeah-debrief--human-cap 16384
  "Maximum characters of the human report.
A report past the cap is cut and says so: a first screen that
freezes the reader repeats the freeze it was asked to explain.")

(defconst yeah-debrief--full-cap 65536
  "Maximum characters of the full report the model reads.
The spool is already bounded by its ring; this cap keeps one
runaway journal or message tail from answering without bound.")

(defconst yeah-debrief--libraries '(yeah-debug yeah-debrief yeah-turn
                                               yeah-product)
  "The features the report names with the file that answered.
The staleness of byte-compiled files is the quiet defect of the
install: a merge that updates the source and leaves the old .elc
answers the defect the merge had already fixed.")

(defun yeah-debrief--source-of (file)
  "Return the source path of the loaded FILE, .el or .elc."
  (if (and (stringp file) (string-suffix-p ".elc" file))
      (substring file 0 -1)
    file))

(defun yeah-debrief--library-lines ()
  "Return the library lines of the report, one per loaded feature."
  (let ((lines nil))
    (dolist (feature yeah-debrief--libraries)
      (let* ((file (condition-case nil (symbol-file feature) (error nil)))
             (source (and file (yeah-debrief--source-of file)))
             (compiled (and source (concat source "c")))
             (stale
              (yeah-debrief--stale-bytecode-p source compiled)))
        (push (format "  %s: %s" feature (or file (yeah-tr "not loaded"))) lines)
        (when stale
          (push (format
                 (yeah-tr "  %s: WARNING: byte-code is older than the source (%s) — Emacs may load a stale .elc")
                 feature compiled)
                lines))))
    (nreverse lines)))

(defun yeah-debrief--stale-bytecode-p (source compiled)
  "Return non-nil when COMPILED is older than SOURCE.
A merge that updates the source and leaves the old byte code makes
the next load answer the defect the merge had already fixed: with
`load-prefer-newer' nil, the .elc wins and the warning names it."
  (and (stringp source)
       (stringp compiled)
       (file-exists-p source)
       (file-exists-p compiled)
       (> (float-time
           (file-attribute-modification-time (file-attributes source)))
          (float-time
           (file-attribute-modification-time (file-attributes compiled))))))

(defun yeah-debrief--data-home ()
  "Return the data home of the kernel, or nil when it is not set."
  (let ((home (and (boundp 'yeah-data-home) yeah-data-home)))
    (and (stringp home) (not (string-empty-p home)) home)))

(defun yeah-debrief--session-files (root)
  "Return the journal files under ROOT, or nil when there is no such dir."
  (let ((dir (expand-file-name "sessions"
                               (or root (yeah-session--default-root)))))
    (and (file-directory-p dir)
         (directory-files dir t "\\.jsonl\\'"))))

(defun yeah-debrief--journal-paths ()
  "Return the newest journal paths and the directories that were searched.
The current run names its own journal; outside a run the report
looks under the data home, the session root and the directory of
the process, and keeps the three newest files.  The answer is a
plist `(:paths .. :searched ..)'."
  (let* ((current (and (fboundp 'yeah-session-current)
                       (yeah-session-current)
                       (plist-get (yeah-session-current) :path)))
         (roots (delq nil
                      (list (yeah-debrief--data-home)
                            (condition-case nil
                                (yeah-session--default-root)
                              (error nil)))))
         (searched (delete-dups
                    (mapcar (lambda (root)
                              (expand-file-name "sessions" root))
                            (append roots (list default-directory)))))
         (files (delq nil
                      (append (and current (list current))
                              (mapcan #'yeah-debrief--session-files
                                      (append roots
                                              (list default-directory)))))))
    (list :paths
          (seq-take
           (sort (delete-dups files)
                 (lambda (a b)
                   (> (float-time
                       (file-attribute-modification-time
                        (file-attributes a)))
                      (float-time
                       (file-attribute-modification-time
                        (file-attributes b))))))
           3)
          :searched searched)))

(defun yeah-debrief--stall-events (paths)
  "Return the stall events of the journals at PATHS.
Each event is a plist with `:time', `:duration' and `:journal'."
  (let ((events nil))
    (dolist (path paths)
      (condition-case nil
          (dolist (record (yeah-journal-query--records path))
            (when (equal "main-thread-stall" (plist-get record :type))
              (push (list :time (plist-get record :timestamp)
                          :duration (plist-get record :duration_ms)
                          :journal path)
                    events)))
        (error nil)))
    events))

(defun yeah-debrief--error-events ()
  "Return the error events of the flight recorder spool.
Each event is a plist with `:time', `:symbol', `:data' and
`:count'; the spool is already bounded and redacted."
  (mapcar (lambda (trace)
            (list :time (plist-get trace :time)
                  :symbol (plist-get trace :symbol)
                  :data (plist-get trace :data)
                  :count (plist-get trace :count)))
          (yeah-debug-traces)))

(defun yeah-debrief--time-key (event)
  "Return the sort key of EVENT: its time, or an empty string."
  (let ((time (plist-get event :time)))
    (if (stringp time) time "")))

(defun yeah-debrief--events (paths)
  "Return the newest events of the journals at PATHS and the spool.
Errors and stalls share one list, newest first, cut at the events
limit of the human report."
  (seq-take
   (sort (append (yeah-debrief--error-events)
                 (yeah-debrief--stall-events paths))
         (lambda (a b)
           (string> (yeah-debrief--time-key a)
                    (yeah-debrief--time-key b))))
   yeah-debrief--events-limit))

(defun yeah-debrief--event-line (event)
  "Return EVENT as one human line: words, times, no stack."
  (if (plist-get event :duration)
      (yeah-tr "  Freeze, ~%.1f s, %s"
              (/ (plist-get event :duration) 1000.0)
              (yeah-debug--format-ago (plist-get event :time)))
    (yeah-tr "  Error %s, %s%s"
            (or (plist-get event :symbol) (yeah-tr "unknown symbol"))
            (yeah-debug--format-ago (plist-get event :time))
            (if (and (plist-get event :count) (> (plist-get event :count) 1))
                (yeah-tr " (repeated %d times)"
                        (plist-get event :count))
              ""))))

(defun yeah-debrief--messages-tail ()
  "Return the redacted tail of *Messages*, or nil when it is empty."
  (let ((buffer (get-buffer "*Messages*")))
    (when (and (buffer-live-p buffer) (> (buffer-size buffer) 0))
      (let* ((text (with-current-buffer buffer
                     (buffer-substring-no-properties (point-min)
                                                     (point-max))))
             (tail (if (> (length text) yeah-debrief--messages-cap)
                       (substring text (- (length text)
                                          yeah-debrief--messages-cap))
                     text)))
        (yeah-debug--redact tail)))))

(defun yeah-debrief--recorder-line ()
  "Return the state of the flight recorder as one human line."
  (if yeah-debug--armed
      (yeah-tr "  flight recorder armed (%s), traces: %d, spool: %s"
              (pcase yeah-debug--armed-origin
                ('env (yeah-tr "since startup, from the environment"))
                ('run (yeah-tr "for the run"))
                ('manual (yeah-tr "manually"))
                (_ (yeah-tr "origin unknown")))
              (length (yeah-debug--spool-files))
              (yeah-debug-directory))
    (yeah-tr "  flight recorder was never armed — no error history; to arm: ask the agent (debug_recorder arm) or YEAH_DEBUG_RECORD=1")))

(defun yeah-debrief--bridge-line ()
  "Return the state of the bridge of the attached placement."
  (cond
   ((not (fboundp 'yeah-bridge-available-p))
    (yeah-tr "  bridge: not loaded in this Emacs"))
   ((condition-case nil (yeah-bridge-available-p) (error nil))
    (yeah-tr "  bridge: available"))
   (t (yeah-tr "  bridge: unavailable"))))

(defun yeah-debrief--cut (text cap)
  "Return TEXT cut at CAP, naming the cut when it happened."
  (if (<= (length text) cap)
      text
    (concat (substring text 0 (- cap (length (yeah-tr "\n[... report truncated]\n"))))
            (yeah-tr "\n[... report truncated]\n"))))

(defun yeah-debrief--human-text ()
  "Return the human report: words, times, no stack."
  (let* ((journals (yeah-debrief--journal-paths))
         (paths (plist-get journals :paths))
         (searched (plist-get journals :searched))
         (events (yeah-debrief--events paths))
         (messages (yeah-debrief--messages-tail)))
    (with-temp-buffer
      (insert (yeah-tr "Yeah — debrief\n")
              (yeah-tr "time: %s\n"
                      (format-time-string "%Y-%m-%d %H:%M:%S"))
              (format "Emacs: %s, uptime: %s\n" emacs-version
                      (format-seconds
                       "%h:%m:%s"
                       (time-subtract nil before-init-time)))
              (yeah-tr "\nKernel:\n")
              (mapconcat #'identity (yeah-debrief--library-lines) "\n")
              (yeah-tr "\n\nEnvironment:\n")
              (yeah-debrief--bridge-line) "\n"
              (yeah-debrief--recorder-line) "\n"
              (if paths
                  (yeah-tr "  journals: %s" (mapconcat #'identity paths ", "))
                (yeah-tr "  journals not found: %s"
                        (mapconcat #'identity searched ", ")))
              (yeah-tr "\n\nEvents (latest, in words):\n")
              (if events
                  (mapconcat #'yeah-debrief--event-line events "\n")
                (yeah-tr "  no events"))
              (yeah-tr "\n\n*Messages* (last lines, redacted):\n")
              (or messages (yeah-tr "  empty"))
              (yeah-tr "\n\nWhat to do:\n")
              (yeah-tr "  1. Copy the whole report: M-x yeah-debrief-copy.\n")
              (yeah-tr "     The file is already written: %s\n" yeah-debrief-file)
              (yeah-tr "  2. Paste the report into the bot chat.\n")
              (yeah-tr "  3. Say: \"here is the debrief\".\n"))
      (yeah-debrief--cut (buffer-substring-no-properties
                           (point-min) (point-max))
                          yeah-debrief--human-cap))))

(defun yeah-debrief--full-text ()
  "Return the full report: every frame of every trace, in one text.
The text is English because its reader is the model; the spool is
bounded by its ring and redacted before this report sees it."
  (let* ((journals (yeah-debrief--journal-paths))
         (paths (plist-get journals :paths))
         (stalls (yeah-debrief--stall-events paths))
         (messages (yeah-debrief--messages-tail)))
    (concat
     "Yeah debrief (full detail)\n"
     (format "time: %s\n" (format-time-string "%Y-%m-%dT%H:%M:%SZ" nil t))
     (format "emacs: %s\n" emacs-version)
     "\n== flight recorder ==\n"
     (yeah-debug-traces-text)
     "\n== main-thread stalls ==\n"
     (if stalls
         (mapconcat
          (lambda (stall)
            (format "%s  duration: %s ms  journal: %s"
                    (or (plist-get stall :time) "?")
                    (plist-get stall :duration)
                    (plist-get stall :journal)))
          (sort stalls
                (lambda (a b)
                  (string> (or (plist-get a :time) "")
                           (or (plist-get b :time) ""))))
          "\n")
       "no stall records")
     "\n\n== *Messages* tail (redacted) ==\n"
     (or messages "empty")
     "\n")))

;;;###autoload
(defun yeah-debrief-text (&optional detail)
  "Return the debrief as one string.
DETAIL nil or \"human\" asks for the person's report: words, times
and no stack.  DETAIL \"full\" asks for every frame the spool
holds; the model reads that one, the person rarely needs it."
  (if (equal detail "full")
      (yeah-debrief--cut (yeah-debrief--full-text)
                         yeah-debrief--full-cap)
    (yeah-debrief--human-text)))

(defun yeah-debrief--write-file (text)
  "Write TEXT to `yeah-debrief-file' and return the path.
The write happens before any clipboard is asked: a half-alive
Emacs still leaves the report on the disk."
  (with-temp-buffer
    (insert text)
    (write-region (point-min) (point-max) yeah-debrief-file
                  nil 'no-message))
  yeah-debrief-file)

(defun yeah-debrief--write-tool-file (text)
  "Write the tool report TEXT to `yeah-debrief-file' and return the path.
The tool road of the debrief keeps the promise the report text
makes: the writer is one, and it runs before the answer travels."
  (yeah-debrief--write-file text))

;;;###autoload
(defun yeah-debrief-copy ()
  "Copy the debrief to the kill ring; the file is written first.
The file under `yeah-debrief-file' is written before the clipboard
is touched: when Emacs is half dead, the report is still on the
disk, and the message names the path."
  (interactive)
  (let* ((text (yeah-debrief-text))
         (path (yeah-debrief--write-file text)))
    (condition-case nil
        (kill-new text)
      (error nil))
    (message (yeah-tr "yeah-debrief: report in the clipboard and in the file: %s" path))
    path))

;;;###autoload
(defun yeah-debrief-copy-file ()
  "Write the debrief to its file and message the path.
For the person whose clipboard died with the freeze."
  (interactive)
  (let ((path (yeah-debrief--write-file (yeah-debrief-text))))
    (message (yeah-tr "yeah-debrief: report file: %s" path))
    path))

;;;###autoload
(defun yeah-debrief ()
  "Open the debrief: one report of what just happened.
The buffer carries the human report; `q' closes it.  The file is
written at once, and the model reads the same text through the
tool `debrief_text'."
  (interactive)
  (let* ((text (yeah-debrief-text))
         (path (yeah-debrief--write-file text))
         (buffer (get-buffer-create "*yeah-debrief*")))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert text))
      (special-mode)
      (goto-char (point-min)))
    (display-buffer buffer)
    (message
     (yeah-tr "yeah-debrief: report ready; copy: M-x yeah-debrief-copy; file: %s"
              path))
    path))

(defun yeah-debrief-tool (&optional detail)
  "Answer the run with the debrief at DETAIL.
The tool is the road of the model: it reads the same report the
person copies, so there are not two truths about one evening."
  ;; The empty string and nil are the default, not a refusal: the
  ;; model that calls with (""), as the live session of 2026-12-19
  ;; 04:13 UTC did, asked for the report and was refused for a value
  ;; that carries no opinion.  A detail that names something else is
  ;; still a user-error, by name.
  (when (or (null detail)
            (and (stringp detail)
                 (string-match-p "\\`[[:space:]]*\\'" detail)))
    (setq detail "human"))
  (unless (member detail '("human" "full"))
    (signal 'user-error
            (list "debrief_text: the detail must be human or full")))
  ;; The report the tool returns is the same text the person reads,
  ;; and that text promises «Файл уже записан» (the human report says
  ;; so).  A promise the tool road never kept is the lie the live
  ;; session of 2026-12-16 09:01 UTC paid for: debrief_text answered
  ;; with the promise, and the read of the same path answered «File
  ;; does not exist».  The write happens before the answer travels,
  ;; and the metadata names the path, so the promise and the action
  ;; are one step.
  (let* ((text (yeah-debrief-text detail))
         (path (yeah-debrief--write-tool-file text)))
    (yeah-result-ok text
                    (list :kind "debug" :detail (or detail "human")
                          :file path))))

(defun yeah-debrief-tools ()
  "Return the tool specification of the debrief."
  (list
   (list :name "debrief_text"
         :description
         "Return the debrief: the same one report the person copies with M-x yeah-debrief -- versions, the state of the flight recorder, the newest events and the tail of *Messages*, bounded and redacted. detail is \"human\" (the default) or \"full\"; ask for detail=full when the frames of the traces are needed."
         :input (list (list :name "detail" :type 'string))
         :kind "other"
         :risk "read"
         :resource "debrief"
         :handler #'yeah-debrief-tool)))

(provide 'yeah-debrief)
;;; yeah-debrief.el ends here
