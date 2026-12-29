;;; check-the-journal-tick-renders-only-what-moved.el --- a tick renders only moved blocks -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C)  2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The responsiveness probe of 2026-12-29 measured a live journal tick
;; re-rendering every block of the transcript and rebuilding the whole
;; projection from every record: ~55 ms of prose typography plus ~25 ms
;; of projection per 0.5 s on a 1 MB session, and the GC pauses to match.
;; The tick now renders only the blocks whose source moved and continues
;; the projection from the tail of the append-only record list.
;;
;; Checked here, deterministically (the wall-clock number is evidence in
;; the wave, not the gate, because it depends on the machine):
;;
;; 1. apply-view renders only the changed block: a spy on
;;    `yeah-journal--render-block' counts one call when one block of many
;;    changes, not one call per block.  The control: removing the
;;    unchanged-block skip reddens this (the spy counts every block).
;; 2. yeah-ui-view-cached reuses the unchanged block objects (eq) across
;;    an append-only growth and answers a view equal to the pure one.
;; 3. yeah-ui-view-cached sees an in-place amendment of the last record
;;    (a full rebuild) and answers the amended text.
;; 4. session-append keeps the head of the record list eq and the ids
;;    monotonic, which is what the incremental projection reads.
;; 5. the Yeah UI turns on pixel-precision scrolling on a graphic display
;;    when the switch is on, and leaves it alone when the switch is off.
;;
;; Exit codes: 0 -- the tick renders only what moved; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-journal)
(require 'yeah-ui)
(require 'yeah-session)
(require 'yeah-presentation)

(defun check-tick--driver ()
  (list :capabilities '(:ask) :ask (lambda (&rest _) t)))

(defun check-tick--records (n)
  (cons (list :type "user-message" :id 0 :payload "start")
        (cl-loop for i from 1 to n collect
                 (list :type "assistant-message" :id i
                       :payload (format "answer number %d" i)))))

(let ((failures nil))
  ;; 1. apply-view renders only the changed block.
  (let* ((records (check-tick--records 12))
         (view-a (yeah-ui-view records))
         (journal (yeah-journal-open (check-tick--driver) view-a))
         (changed (copy-sequence records))
         (last (car (last changed))))
    (plist-put last :payload "a different answer altogether")
    (let* ((view-b (yeah-ui-view changed))
           (orig (symbol-function 'yeah-journal--render-block))
           (calls 0))
      (cl-letf (((symbol-function 'yeah-journal--render-block)
                 (lambda (block index)
                   (setq calls (1+ calls))
                   (funcall orig block index))))
        (yeah-journal--apply-view journal view-b))
      (unless (= calls 1)
        (push (format "one changed block of 13 rendered %d blocks, not 1"
                      calls)
              failures)))
    (yeah-journal-close journal))

  ;; 2. incremental projection reuses unchanged blocks and equals the pure view.
  (let* ((root (make-temp-file "yeah-tick-check" t))
         (session (yeah-session-open "tick" root root))
         (cache (make-hash-table :test 'eq)))
    (dotimes (i 8)
      (yeah-session-append session (list :type "assistant-message"
                                         :payload (format "line %d" i))))
    (let* ((records (yeah-session-records session))
           (head records)
           (view-1 (yeah-ui-view-cached records cache))
           (blocks-1 (plist-get view-1 :blocks)))
      (yeah-session-append session (list :type "assistant-message"
                                         :payload "a new line"))
      (let* ((view-2 (yeah-ui-view-cached (yeah-session-records session) cache))
             (blocks-2 (plist-get view-2 :blocks)))
        (unless (eq head (yeah-session-records session))
          (push "session-append did not keep the head of the record list eq"
                failures))
        (unless (equal view-2 (yeah-ui-view (yeah-session-records session)))
          (push "the incremental view differs from the pure view" failures))
        ;; the first block is unchanged and must be the same object
        (unless (eq (car blocks-1) (car blocks-2))
          (push "an unchanged block was rebuilt instead of reused" failures))
        ;; 3. an in-place amendment of the last record is seen.
        (plist-put (car (last (yeah-session-records session))) :payload "AMENDED")
        (let ((view-3 (yeah-ui-view-cached (yeah-session-records session) cache)))
          (unless (equal view-3 (yeah-ui-view (yeah-session-records session)))
            (push "the incremental view missed an in-place amendment" failures))
          (unless (string-match-p "AMENDED"
                                  (plist-get (car (last (plist-get view-3 :blocks)))
                                             :text))
            (push "the amended text did not reach the view" failures)))))
    (delete-directory root t))

  ;; 4. session-append ids are monotonic.
  (let* ((root (make-temp-file "yeah-tick-ids" t))
         (session (yeah-session-open "ids" root root))
         (ids (cl-loop repeat 5 collect
                       (yeah-session-append session
                                            (list :type "reasoning" :payload "x")))))
    (unless (apply #'< ids)
      (push (format "session-append ids are not monotonic: %S" ids) failures))
    (delete-directory root t))

  ;; 5. precision scroll setup obeys the switch and the display.
  (let ((called nil))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&optional _) t))
              ((symbol-function 'pixel-scroll-precision-mode)
               (lambda (&optional arg) (setq called arg))))
      (let ((yeah-presentation-precision-scroll t))
        (yeah-presentation-setup-scroll))
      (unless (equal called 1)
        (push "precision scroll was not enabled on a graphic display with the switch on"
              failures))
      (setq called nil)
      (let ((yeah-presentation-precision-scroll nil))
        (yeah-presentation-setup-scroll))
      (when called
        (push "precision scroll was enabled with the switch off" failures))))

  (dolist (failure failures)
    (message "journal-tick: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-journal-tick-renders-only-what-moved.el ends here
