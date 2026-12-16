;;; yeah-exit-writer.el --- runs without a turn-end say their word -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The blind spot the self-knowledge cycle found: a run that a service
;; death left without a turn-end held no word in its journal -- 12
;; requests, no terminal record, no cost.  `yeah-exit-writer-close-runs'
;; closes such runs at the service exit: a usage summary of the run and
;; an `unfinished' that names the last event, abandoned when that event
;; was a permission answer the run never used.  A run with a turn-end is
;; not touched.

;;; Code:

(require 'cl-lib)
(require 'yeah-events)
(require 'yeah-session)

(defun yeah-exit-writer-close-runs (session)
  "Close the runs of SESSION that a service death left unterminated.
For every run that holds records but no turn-end this writes a usage
summary of the run and an `unfinished' that names the last event; a run
whose last event was a permission answer it never used is marked
abandoned.  A run with a turn-end is not touched."
  (let ((info (make-hash-table :test 'equal)))
    (dolist (r (yeah-session-records session))
      (let* ((run (plist-get r :run_id))
             (type (plist-get r :type))
             (entry (and run (gethash run info))))
        (when run
          (unless entry
            (setq entry (list :turn-end nil :in 0 :out 0 :last nil))
            (puthash run entry info))
          (cond
           ((equal type "turn-end")
            (plist-put entry :turn-end t))
           ((equal type "permission-decision")
            (plist-put entry :last "permission-decision"))
           (type
            (plist-put entry :last type)))
          (when (equal type "usage")
            (plist-put entry :in (+ (or (plist-get entry :in) 0)
                                    (or (plist-get r :input) 0)))
            (plist-put entry :out (+ (or (plist-get entry :out) 0)
                                     (or (plist-get r :output) 0)))))))
    (dolist (run (hash-table-keys info))
      (let ((entry (gethash run info)))
        (unless (plist-get entry :turn-end)
          (let ((last (or (plist-get entry :last) "none"))
                (abandoned (if (equal (plist-get entry :last)
                                      "permission-decision")
                               "; abandoned"
                             "")))
            (ignore-errors
              (yeah-events-write-with-context
               session "usage-summary"
               (list :run_id run)
               :turn_id run
               :input (or (plist-get entry :in) 0)
               :output (or (plist-get entry :out) 0)))
            (ignore-errors
              (yeah-events-write-with-context
               session "unfinished"
               (list :run_id run)
               :payload (format "closed without terminal record; last event %s%s"
                                last abandoned)
               :reason "the service died mid-turn"))))))))

(provide 'yeah-exit-writer)
;;; yeah-exit-writer.el ends here
