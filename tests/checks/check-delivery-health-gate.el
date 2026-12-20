;;; check-delivery-health-gate.el --- the gate counts by construction -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live week of 2026-12-10 to 2026-12-19 answered 424 turns and
;; delivered 94 of them through the emergency road -- 22.2 percent,
;; a number nobody saw until the session of 2026-12-19 was read by
;; hand (wave i187).  Wave i189 makes the number a gate: the share of
;; the turns the kernel delivered through `from-thinking',
;; `from-summary' or an assisted finish, over the recent journals of
;; the data home, red above `yeah-delivery-health-red-above'.
;;
;; The verdict of this check is decided by construction, on fixtures
;; the check writes itself: ten turns with two emergency deliveries
;; answer exactly 20.0 and stand green at the threshold of 20; three
;; of ten answer 30.0 and stand red; a turn the window's edge leaves
;; behind is not counted.  The real data home, when this machine
;; holds one, is computed and reported -- a broken count must not be
;; able to hide behind an empty window.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(yeah-delivery-health--assisted-p entry)/nil/' lib/yeah-delivery-health.el
;;
;; Exit codes: 0 -- the gate counts honestly; 1 -- the count lies.

;;; Code:

(require 'cl-lib)
(require 'yeah-delivery-health)

(defun check-delivery-health--stamp (days-ago)
  "Return a journal timestamp DAYS-AGO days before now."
  (format-time-string "%Y-%m-%dT%H:%M:%S%z"
                      (time-subtract (current-time) (days-to-time days-ago))))

(defun check-delivery-health--write (home name lines)
  "Write the journal LINES under HOME as the session NAME."
  (let* ((project (expand-file-name "projects/deadbeef" home))
         (sessions (expand-file-name "sessions" project)))
    (make-directory sessions t)
    (with-temp-file (expand-file-name (concat name ".jsonl") sessions)
      (insert (mapconcat #'identity lines "\n"))
      (insert "\n"))))

(defun check-delivery-health--line (turn &optional days-ago assisted summary-assisted)
  "Return one journal line of the fixture.
TURN names the turn, DAYS-AGO the age of the record, ASSISTED the
emergency road of an assistant-message, SUMMARY-ASSISTED the road
of an assisted finish."
  (json-encode
   (append
    (list :type "assistant-message"
          :turn_id turn
          :timestamp (check-delivery-health--stamp (or days-ago 0)))
    (when assisted (list :from-thinking t))
    (when summary-assisted (list :from-summary t)))))

(defun check-delivery-health--fixture (home assisted-count)
  "Write ten turns into HOME, ASSISTED-COUNT of them emergency."
  (dotimes (i 10)
    (check-delivery-health--write
     home (format "fixture-%s-%d" assisted-count i)
     (list (check-delivery-health--line (format "turn-%d" i) 0 (< i assisted-count))))))

(defun check-delivery-health--share-of (home)
  "Return the share the module answers for the fixture HOME."
  (let ((health (yeah-delivery-health-share home 7)))
    (plist-get health :share)))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-delivery-green" t))
         (share (progn (check-delivery-health--fixture root 2)
                       (check-delivery-health--share-of root))))
    (unwind-protect
        (progn
          (unless (equal share 20.0)
            (push (format "ten turns with two rescues answer %S, not 20.0" share)
                  failures))
          (let ((verdict (yeah-delivery-health-verdict root 20.0 7)))
            (when (plist-get verdict :red)
              (push "the threshold of 20 redden a share of 20" failures))))
      (delete-directory root t)))
  (let* ((root (make-temp-file "yeah-delivery-red" t))
         (share (progn (check-delivery-health--fixture root 3)
                       (check-delivery-health--share-of root))))
    (unwind-protect
        (let ((verdict (yeah-delivery-health-verdict root 20.0 7)))
          (unless (equal share 30.0)
            (push (format "ten turns with three rescues answer %S, not 30.0" share)
                  failures))
          (unless (plist-get verdict :red)
            (push "the threshold of 20 did not redden a share of 30" failures)))
      (delete-directory root t)))
  ;; The window is honest: a rescue behind its edge is not counted.
  (let* ((root (make-temp-file "yeah-delivery-window" t))
         (share (progn
                  (check-delivery-health--fixture root 0)
                  (check-delivery-health--write root "fixture-old"
                    (list (check-delivery-health--line "turn-old" 30 t)))
                  (check-delivery-health--share-of root))))
    (unwind-protect
        (unless (equal share 0.0)
          (push (format "the thirty-days-old rescue was counted: %S" share)
                failures))
      (delete-directory root t)))
  ;; The real data home, when this machine holds one: the count must
  ;; answer and name what it counted -- reported, not judged.
  (let* ((home (and (boundp 'yeah-data-home) yeah-data-home))
         (health (and (stringp home) (file-directory-p home)
                      (yeah-delivery-health-share home))))
    (when health
      (unless (numberp (plist-get health :share))
        (push "the real data home holds turns yet answers no share" failures))
      (message "delivery-health: the real data home answers %d turns, %d assisted (%.1f%%)"
               (plist-get health :turns)
               (plist-get health :assisted)
               (plist-get health :share))))
  (dolist (failure failures)
    (message "delivery-health: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-delivery-health-gate.el ends here
