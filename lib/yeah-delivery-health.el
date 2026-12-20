;;; yeah-delivery-health.el --- the share of the emergency deliveries -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The delivery ladder of waves i75-i186 rescues the words the model
;; would otherwise lose, and the journal says honestly when the
;; rescue fired: an `assistant-message' marked `from-thinking' or
;; `from-summary', a `finish' marked `assisted'.  A rescue that
;; becomes the ordinary road is the defect the live session of
;; 2026-12-19 (session-10-65c5a) showed turn by turn -- and a defect
;; nobody measures is a defect nobody sees.  This module counts the
;; share of the turns the kernel delivered through the emergency road
;; over the recent journals of the data home, and answers the verdict
;; the gate reads: red above `yeah-delivery-health-red-above'
;; percent, unknown when the window holds no turns -- and unknown is
;; never pass (wave i48).
;;
;; The count reads the same journals the replay reads and nothing
;; else: no live state, no globals.  The same window answers the same
;; share, so the check decides its verdict by construction on a
;; fixture, and the real data home is reported, not judged.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-product)

(defcustom yeah-delivery-health-red-above 20.0
  "The share of emergency deliveries, in percent, above which the gate is red.
The live week of 2026-12-10 to 2026-12-19 measured 22.2 percent over
424 turns -- the gate at 20 would have been red six days of ten.  A
threshold nobody ever crosses is a lamp unplugged."
  :type 'number
  :group 'yeah-turn)

(defcustom yeah-delivery-health-window-days 7
  "How many days of journals the delivery health gate reads."
  :type 'integer
  :group 'yeah-turn)

(defun yeah-delivery-health--journals (home)
  "Return the session journal files under the data HOME, or nil."
  (let ((projects (expand-file-name "projects" home)))
    (when (file-directory-p projects)
      (let ((files nil))
        (dolist (project (directory-files projects t directory-files-no-dot-files-regexp))
          (let ((sessions (expand-file-name "sessions" project)))
            (when (file-directory-p sessions)
              (setq files
                    (append files
                            (directory-files sessions t "\\.jsonl\\'"))))))
        files))))

(defun yeah-delivery-health--timestamp (line)
  "Return the time of the journal LINE, or nil when it names none."
  (ignore-errors
    (let* ((object (json-parse-string line :object-type 'plist))
           (stamp (plist-get object :timestamp)))
      (and (stringp stamp)
           (parse-time-string stamp)
           (encode-time (parse-time-string stamp))))))

(defun yeah-delivery-health--assisted-p (entry)
  "Return non-nil when the journal ENTRY rode the emergency road."
  (or (plist-get entry :from-thinking)
      (plist-get entry :from-summary)
      (plist-get entry :assisted)))

(defun yeah-delivery-health-share (&optional home days)
  "Return the delivery health of the data HOME over the last DAYS days.
The answer is a plist `(:turns :delivered :assisted :share)': the
turns the window holds, the turns that delivered words, the turns
the kernel delivered through the emergency road, and the share of
those in percent -- nil when the window holds no turns.  A turn is
the distinct `turn_id' of one journal; a turn the window's edge cut
in half belongs to the day its records name."
  (let* ((home (or home
                   (and (boundp 'yeah-data-home) yeah-data-home)))
         (days (or days yeah-delivery-health-window-days))
         (cutoff (time-subtract (current-time) (days-to-time days)))
         (turns (make-hash-table :test #'equal))
         (files (yeah-delivery-health--journals home)))
    (dolist (file files)
      (with-temp-buffer
        (insert-file-contents file)
        (goto-char (point-min))
        (while (not (eobp))
          (let ((line (buffer-substring-no-properties
                       (line-beginning-position)
                       (line-end-position))))
            (when (> (length line) 2)
              (ignore-errors
                (let* ((entry (json-parse-string line :object-type 'plist))
                       (stamp (yeah-delivery-health--timestamp line))
                       (turn-id (plist-get entry :turn_id))
                       (type (plist-get entry :type)))
                  (when (and turn-id
                             (or (null stamp) (time-less-p cutoff stamp)))
                    (let ((turn (gethash (cons file turn-id) turns
                                         (list :delivered nil :assisted nil))))
                      (when (equal type "assistant-message")
                        (setq turn (plist-put turn :delivered t)))
                      (when (and (member type '("assistant-message" "finish"))
                                 (yeah-delivery-health--assisted-p entry))
                        (setq turn (plist-put turn :assisted t)))
                      (puthash (cons file turn-id) turn turns)))))))
          (forward-line 1))))
    (let ((n 0) (delivered 0) (assisted 0))
      (maphash (lambda (_turn flags)
                 (setq n (1+ n))
                 (when (plist-get flags :delivered)
                   (setq delivered (1+ delivered)))
                 (when (plist-get flags :assisted)
                   (setq assisted (1+ assisted))))
               turns)
      (list :turns n
            :delivered delivered
            :assisted assisted
            :share (and (> n 0)
                        (/ (* 100.0 assisted) (float n)))))))

(defun yeah-delivery-health-verdict (&optional home threshold days)
  "Return the gate verdict for HOME over the last DAYS days.
The answer is a plist `(:health :red)': the health plist of
`yeah-delivery-health-share' and the red flag -- t when the share
answers and stands above THRESHOLD, nil when the share answers and
stands at or below it, and nil when the window holds no turns, so
the caller can tell empty from green: unknown is never pass."
  (let* ((threshold (or threshold yeah-delivery-health-red-above))
         (health (yeah-delivery-health-share home days))
         (share (plist-get health :share)))
    (list :health health
          :red (and share (> share (float threshold))))))

(provide 'yeah-delivery-health)
;;; yeah-delivery-health.el ends here
