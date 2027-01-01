;;; check-a-journal-follows-the-end-it-shows.el --- the follow reads the window -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The walk of 2026-12-31: a finger that scrolled the journal to its
;; end left the point on the window's first row (the precision scroll
;; parks the point there), and the follow -- decided by the point --
;; read the window as not following, so the new output grew below the
;; screen.  And a window that did follow was pinned by logical lines,
;; so wrapped rows pushed the end past the window's bottom and
;; redisplay answered by centering it: the end of the journal in the
;; middle of the screen, the bottom half blank.
;;
;; The follow now reads what the window shows -- a window that sees
;; the end of the transcript is the window that follows -- and the
;; pin asks the display engine for the last row and keeps the start
;; the display really shows.  The pin is a watermark: a drag that
;; puts the window start under it -- one pixel of a finger (the
;; phone of 2027-01-02, where the finger could not leave the end at
;; all) -- disarms the follow until the view comes back to the end
;; or a jump arms it again.  Both answers live in real redisplay: a
;; batch run computes nothing of the kind.  The verifier therefore
;; runs this check on a text terminal, the one road this host can
;; afford; the phone walk confirms the glass.
;;
;;   TERM=vt200 script -qec "stty rows 30 cols 80; emacs -nw -Q -L lib \
;;     -l tests/checks/check-a-journal-follows-the-end-it-shows.el" /dev/null
;;
;; Exit 0 -- the end follows and lands on the last row; 1 -- a FAIL.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)

(defvar check-follow--failures nil)
(defconst check-follow--log "/tmp/follow-stages.txt"
  "The stage log of the check, read after a run that stops early.")

(defun check-follow--note (ok what)
  (unless ok
    (setq check-follow--failures (cons what check-follow--failures))
    (message "FAIL %s" what)))

(defun check-follow--log (what)
  "Append WHAT to the stage log of the check."
  (write-region (format "%s\n" what) nil check-follow--log 'append))

(check-follow--log "=== run starts")

(defun check-follow--records (count)
  "Return the records of COUNT long turns that wrap on 80 columns."
  (let ((records nil)
        (id 0))
    (dotimes (i count)
      (setq id (1+ id))
      (push (list :type "assistant-message" :id id
                  :payload (format "answer %03d: %s" i
                                   (make-string 180 ?x)))
            records)
      (setq id (1+ id))
      (push (list :type "user-message" :id id
                  :payload (format "question %03d: %s" i
                                   (make-string 90 ?y)))
            records))
    (nreverse records)))

(defun check-follow--view (count)
  "Return a view of COUNT long turns."
  (yeah-ui-view (check-follow--records count)))

(defun check-follow--open (name &optional count)
  "Open a journal of COUNT long turns (twenty) in a buffer named NAME."
  (let* ((buffer (get-buffer-create name))
         (journal (yeah-journal--make :buffer buffer :driver nil)))
    (with-current-buffer buffer
      (yeah-journal-mode)
      (let ((inhibit-read-only t))
        (erase-buffer))
      (setq yeah-journal--current journal)
      (yeah-journal-full-render journal (check-follow--view (or count 20))))
    buffer))

(defun check-follow--last-visible-p ()
  "Return non-nil when the last character of the journal is on screen."
  (pos-visible-in-window-p (1- (point-max)) (selected-window) t))

(defun check-follow--last-row ()
  "Return the display row of the last character of the journal."
  (let ((posn (posn-at-point (1- (point-max)))))
    (and posn (cdr (posn-col-row posn)))))

(condition-case err
    (let (buffer journal window)
      (check-follow--log "opening")
      (switch-to-buffer
       (setq buffer (check-follow--open "*Yeah check follows the end*")))
      (setq journal (with-current-buffer buffer yeah-journal--current)
            window (get-buffer-window buffer))
      (check-follow--log "opened")
      ;; The finger scrolled to the end and the precision scroll left
      ;; the point on the first row of the window: the view shows the
      ;; end.
      (goto-char (point-max))
      (check-follow--log "goto end")
      ;; The road a scroll to the end takes: the journal's own pin.
      (yeah-journal--scroll-window-to-end window)
      (check-follow--log "recentered")
      (goto-char (window-start window))
      (check-follow--log "point to top")
      (check-follow--note
       (check-follow--last-visible-p)
       "the setup does not show the end of the journal on the screen")
      ;; The saved state must read this window as one that follows, by
      ;; what it shows, not by its parked point.
      (let ((entry (car (plist-get (yeah-journal--save-window-state buffer)
                                   :windows))))
        (check-follow--note
         (nth 3 entry)
         "a window that shows the end is not read as one that follows"))
      (check-follow--log "state read")
      ;; New output arrives: the window follows and the new end lands
      ;; on the last row -- the whole window full of journal, nothing
      ;; blank.
      (yeah-journal-update journal (check-follow--view 24))
      (yeah-journal--flush-pending journal)
      (redisplay t)
      (check-follow--log "appended 1")
      (check-follow--log (format "diag: start=%S end=%S pmax=%S vscroll=%S lastvis=%S row=%S h=%S at-end=%S"
                                 (window-start window) (window-end window)
                                 (point-max) (window-vscroll window t)
                                 (check-follow--last-visible-p)
                                 (check-follow--last-row)
                                 (window-body-height window)
                                 (yeah-journal--window-at-end window)))
      (check-follow--note
       (check-follow--last-visible-p)
       "the window that followed lost the end of the journal")
      (let ((row (check-follow--last-row))
            (bottom (1- (window-body-height window))))
        (check-follow--note
         (and row (>= row (1- bottom)))
         (format "the end stands on row %S, not on the last row %S"
                 row bottom)))
      (check-follow--log "row read")
      ;; The finger scrolls up to read: the view leaves the end, and
      ;; the next output must not steal the row the person reads.
      (goto-char (point-max))
      (recenter -1)
      (set-window-start
       window
       (save-excursion (goto-char (point-max))
                       (vertical-motion
                        (- (+ 10 (window-body-height window))))
                       (point))
       t)
      (goto-char (window-start window))
      (redisplay t)
      (check-follow--log "scrolled up")
      (let ((entry (car (plist-get (yeah-journal--save-window-state buffer)
                                   :windows)))
            (start (window-start window)))
        (check-follow--note
         (not (nth 3 entry))
         "a window scrolled into the transcript is read as following")
        (yeah-journal-update journal (check-follow--view 28))
        (yeah-journal--flush-pending journal)
        (redisplay t)
        (check-follow--log "appended 2")
        (check-follow--note
         (= (window-start window) start)
         "the reading window was moved by output it did not follow")
        (check-follow--note
         (not (check-follow--last-visible-p))
         "the reading window jumped to the end it had left"))
      ;; The finger drags a few pixels toward the beginning while the
      ;; output streams: the follow disarms, and the next output must
      ;; not steal the row the person reads (the phone of 2027-01-02,
      ;; where every chunk dragged the view back to the end).
      (yeah-journal--scroll-window-to-end window)
      (redisplay t)
      ;; The read heals the watermark to the start the display really
      ;; keeps when its clamp moved the pin's start (the read below).
      (yeah-journal--window-at-end window)
      (let ((pin (window-parameter window 'yeah-journal-following-start))
            (drag-start nil))
        (check-follow--note
         (and (numberp pin) (= (window-start window) pin))
         "the pin does not name the start the display keeps")
        ;; The drag: a few pixels toward the beginning -- the start
        ;; walks under the watermark, the way one pixel of a finger
        ;; moves it on the glass.
        (setq drag-start
              (save-excursion (goto-char pin)
                              (vertical-motion -2)
                              (point)))
        (set-window-start window drag-start t)
        (goto-char (window-start window))
        (redisplay t)
        (check-follow--log "dragged a few pixels")
        (check-follow--note
         (not (yeah-journal--window-at-end window))
         "a window the finger dragged out of the end reads as following")
        (check-follow--note
         (null (window-parameter window 'yeah-journal-following))
         "a drag under the watermark did not disarm the follow")
        ;; The output arrives while the person reads: the row they
        ;; read stands still.
        (yeah-journal-update journal (check-follow--view 32))
        (yeah-journal--flush-pending journal)
        (redisplay t)
        (check-follow--log "appended 3")
        (check-follow--note
         (= (window-start window) drag-start)
         "the reading window was moved by output it did not follow")
        ;; The person scrolls back down to the end: the follow arms
        ;; again, and the output lands on the screen they watch.
        (yeah-journal--scroll-window-to-end window)
        (redisplay t)
        (yeah-journal-update journal (check-follow--view 34))
        (yeah-journal--flush-pending journal)
        (redisplay t)
        (check-follow--log "came back to the end")
        (check-follow--note
         (yeah-journal--window-at-end window)
         "a window the person dragged back to the end does not follow")
        (check-follow--note
         (check-follow--last-visible-p)
         "the follow the person came back to does not show the end"))
      (check-follow--log "escape and resume read")
      ;; A short journal pins to the end without a blank above it.
      (let ((short (check-follow--open "*Yeah check follows short*" 1)))
        (switch-to-buffer short)
        (yeah-journal--scroll-window-to-end (get-buffer-window short))
        (check-follow--note
         (= (window-start (get-buffer-window short))
            (with-current-buffer short (point-min)))
         "the pin of a short journal pushed a blank above its beginning")
        (kill-buffer short))
      (check-follow--log "short pinned")
      (kill-buffer buffer)
      (check-follow--log "done"))
  (error (check-follow--log (format "PROBE ERROR: %S" err)) (kill-emacs 1))
  (quit (check-follow--log "PROBE QUIT") (kill-emacs 1)))

(if check-follow--failures
    (progn
      (dolist (failure (nreverse check-follow--failures))
        (message "follows the end FAIL: %s" failure))
      (kill-emacs 1))
  (message "follows the end: the kernel window that shows the end follows, on the last row")
  (kill-emacs 0))

;;; check-journal-follows-the-end.el ends here
