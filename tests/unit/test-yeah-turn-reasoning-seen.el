;;; test-yeah-turn-reasoning-seen.el --- the journal keeps the road once -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; A streamed request hands the run the road in pieces while the model
;; writes it, and hands it the whole road again at the end.  The run
;; remembers the text it has already written and writes only the tail,
;; so the journal keeps the road once and no client sees it twice.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-turn-reasoning-seen-test--records (session)
  "Return the reasoning payloads the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) "reasoning")
   collect (plist-get r :payload)))

(ert-deftest yeah-turn-reasoning-seen-keeps-the-road-once ()
  (let* ((root (make-temp-file "yeah-rseen-" t))
         (session (yeah-session-open "session-rseen" root))
         (turn (yeah-turn--make :session session :id "t1")))
    (unwind-protect
        (progn
          ;; Live pieces arrive while the model writes.
          (yeah-turn--write-reasoning-seen turn "the road begins, ")
          (yeah-turn--write-reasoning-seen turn "and continues.")
          ;; The end of the request hands the whole road again.
          (yeah-turn--write-reasoning-seen
           turn "the road begins, and continues.")
          ;; The fold flushes what the sentinel ends: one small road
          ;; lands as one record, not one record per word.
          (yeah-turn--flush-reasoning turn)
          (should (equal (yeah-turn-reasoning-seen-test--records session)
                         (list "the road begins, and continues."))))
      (delete-directory root t))))

(ert-deftest yeah-turn-reasoning-seen-handles-a-disjoint-road ()
  (let* ((root (make-temp-file "yeah-rseen2-" t))
         (session (yeah-session-open "session-rseen2" root))
         (turn (yeah-turn--make :session session :id "t2")))
    (unwind-protect
        (progn
          (yeah-turn--write-reasoning-seen turn "first road.")
          ;; A road that does not extend the seen text is written whole.
          (yeah-turn--write-reasoning-seen turn "a different road.")
          ;; And an end-of-request road that now extends what was
          ;; written still writes only its tail.
          (yeah-turn--write-reasoning-seen
           turn "a different road. plus the tail.")
          ;; The seen text is the road the journal holds, in order.
          (should (equal (yeah-turn-reasoning-seen turn)
                         "first road.a different road. plus the tail.")))
          (yeah-turn--flush-reasoning turn)
          (should (equal (yeah-turn-reasoning-seen-test--records session)
                         (list "first road.a different road. plus the tail.")))
      (delete-directory root t))))

(ert-deftest yeah-turn-reasoning-seen-bounds-every-record ()
  (let* ((root (make-temp-file "yeah-rseen3-" t))
         (session (yeah-session-open "session-rseen3" root))
         (turn (yeah-turn--make :session session :id "t3"))
         (yeah-turn-reasoning-limit 40)
         (yeah-turn-reasoning-fold-limit 40)
         (records nil))
    (unwind-protect
        (progn
          (yeah-turn--write-reasoning-seen turn (make-string 100 ?x))
          (yeah-turn--flush-reasoning turn)
          (setq records (yeah-turn-reasoning-seen-test--records session))
          ;; The fold writes the road in bounded slices, and the road
          ;; itself survives the fold whole.
          (should (= (length records) 3))
          (should (cl-every (lambda (slice) (<= (length slice) 40)) records))
          (should (equal (apply #'concat records) (make-string 100 ?x))))
      (delete-directory root t))))

(provide 'test-yeah-turn-reasoning-seen)
;;; test-yeah-turn-reasoning-seen.el ends here
