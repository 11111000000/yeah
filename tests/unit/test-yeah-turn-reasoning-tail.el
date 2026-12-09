;;; test-yeah-turn-reasoning-tail.el --- the fold of the deltas -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-09 wrote 25,618 reasoning records of
;; 19.3 characters on average: 97% of one journal, one record per word.
;; The fold writes the same road in a few records of
;; `yeah-turn-reasoning-fold-limit' characters, and the road itself
;; survives whole -- no word lost at the folds.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-turn-reasoning-tail-test--records (session)
  "Return the reasoning payloads the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) "reasoning")
   collect (plist-get r :payload)))

(ert-deftest yeah-turn-reasoning-tail-folds-the-stream ()
  (let* ((root (make-temp-file "yeah-rtail-" t))
         (session (yeah-session-open "session-rtail" root))
         (turn (yeah-turn--make :session session :id "t1"))
         ;; The road is varied: a road of one repeated character would
          ;; make every delta a prefix of the next, and the dedup would
          ;; eat the stream -- not the shape the live session had.
         (pieces (cl-loop for i from 0 below 50
                          collect (format "%02d-%s" i (make-string 18 ?x))))
         (road (apply #'concat pieces)))
    (unwind-protect
        (progn
          ;; Fifty deltas of twenty-one characters: the shape of the
          ;; live session that drowned its own journal.
          (cl-loop for piece in pieces do
                   (yeah-turn--write-reasoning-seen turn piece))
          (yeah-turn--write-reasoning-seen turn t)
          (let ((records (yeah-turn-reasoning-tail-test--records session)))
            (should (>= (length records) 2))
            (should (<= (length records) 3))
            (should (equal (apply #'concat records) road))))
      (delete-directory root t))))

(ert-deftest yeah-turn-reasoning-tail-keeps-the-overlap-dedup ()
  (let* ((root (make-temp-file "yeah-rtail2-" t))
         (session (yeah-session-open "session-rtail2" root))
         (turn (yeah-turn--make :session session :id "t2")))
    (unwind-protect
        (progn
          (yeah-turn--write-reasoning-seen turn "the whole road once.")
          ;; The end-of-request road repeats what the fold holds: the
          ;; journal keeps the road once, folded.
          (yeah-turn--write-reasoning-seen turn "the whole road once.")
          (yeah-turn--flush-reasoning turn)
          (should (equal (yeah-turn-reasoning-tail-test--records session)
                         (list "the whole road once."))))
      (delete-directory root t))))

(provide 'test-yeah-turn-reasoning-tail)
;;; test-yeah-turn-reasoning-tail.el ends here
