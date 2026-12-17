;;; yeah-service-log.el --- the chronology of the service deaths -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; A service that dies without an open session left no record anywhere:
;; the `service-exit' record could only be written into the journal of
;; an open session, so the two deaths of 2026-12-14 (16:10 and 17:53)
;; existed only as lines of the plugin log, and the kernel could not
;; say "the service died".  The service log is the word a death says
;; when no session holds it: one JSONL file, one line per exit.
;;
;; The file lives at the root of `yeah-data-home', named by
;; `yeah-service-log-file'.  This is the default and the owner may
;; change it.  The root is chosen because every service one person
;; runs shares one data home: one file is then one chronology of every
;; death of that person, and a reader who already knows where the
;; journals live learns nothing new to find the deaths.  (The
;; `exits' mode of the journal reader stays session-only; the known
;; limit is not lifted here.)
;;
;; The record carries the timestamp, the reason (and a signal or an
;; exit code when a caller knows one), the pid of the process, and the
;; count of the sessions that were open -- the count zero is the word
;; that no session held the death.

;;; Code:

(require 'json)
(require 'yeah-session)

(defgroup yeah-service-log nil
  "The log of the service exits."
  :group 'yeah)

(defcustom yeah-service-log-file "service-log.jsonl"
  "Name of the service log inside `yeah-data-home'.
Default, owner may change: the root of the data home keeps one
chronology for every service of one person."
  :type 'string
  :group 'yeah-service-log)

(defun yeah-service-log-path (&optional home)
  "Return the path of the service log under HOME.
HOME defaults to `yeah-data-home'; nil (no home bound) means the
log has no place, and the caller writes nothing."
  (let ((home (or home (and (boundp 'yeah-data-home) yeah-data-home))))
    (and home
         (expand-file-name yeah-service-log-file home))))

(defun yeah-service-log-exit (&optional reason extra)
  "Append one exit record to the service log and return its path.
REASON names the death.  EXTRA may carry :sessions-open, :signal
and :exit-code; the count of open sessions is the word that tells a
death with no session (zero) from one that had sessions to write
to.  A nil home means nowhere to write: return nil and change
nothing.  A death that cannot be logged must not stop the death
from being announced, so no error of this write ever raises."
  (let ((path (yeah-service-log-path)))
    (when path
      (let ((line (json-serialize
                   (append
                    (list :type "service-exit"
                          :timestamp (format-time-string "%Y-%m-%dT%H:%M:%S%z")
                          :pid (emacs-pid)
                          :reason (or reason "")
                          :sessions-open
                          (or (plist-get extra :sessions-open) 0))
                    ;; The client the service served: the id of the
                    ;; orchestrator's agent names itself in the death
                    ;; record too (the recommendation of the transport
                    ;; incident of 2026-12-14).
                    (when-let* ((client (plist-get extra :client)))
                      (list :client client))
                    (when (plist-get extra :signal)
                      (list :signal (plist-get extra :signal)))
                    (when (plist-get extra :exit-code)
                      (list :exit-code (plist-get extra :exit-code)))))))
        (ignore-errors (make-directory (directory-file-name
                                        (file-name-directory path))
                                       t))
        (ignore-errors (yeah-session--write-line path line))))
    path))

(provide 'yeah-service-log)
;;; yeah-service-log.el ends here
