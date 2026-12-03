;;; test-yeah-turn-duration.el --- the journal carries the duration -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The duration of a call of a tool is a field of the journal, not a
;; number someone reconstructs from timestamps by a script.  The
;; vocabulary of the journal declares `duration_ms' among the optional
;; fields of `tool-end'; this test holds the normal path of completion
;; to writing it for a synchronous call.
;;
;; The transport below is a FAKE; the tool is a real registration that
;; sleeps long enough for the measure to be positive.  No network is
;; touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)

(defun yeah-turn-duration-test--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(ert-deftest yeah-turn-tool-end-carries-the-duration ()
  "A synchronous call writes duration_ms into its tool-end record."
  (let* ((root (make-temp-file "yeah-duration" t))
         (session (yeah-session-open "duration" root)))
    (yeah-tools-reset-for-test)
    (yeah-tools-register
     (list :name "slow-probe" :description "probe" :input nil
           :handler (lambda ()
                      (sit-for 0.05)
                      "the probe is done")))
    (let* ((asks 0)
           (transport
            (lambda (_prompt callback)
              (setq asks (1+ asks))
              (if (= asks 1)
                  (funcall callback
                           (list 'tool-call
                                 (list (list :name "slow-probe") (list)
                                       (lambda (_value)
                                         (funcall callback "the probe answered")))))
                (funcall callback "done"))))
           (answerer (lambda (_request)
                       (list :effect :allow :reply :once)))
           (turn (yeah-turn-run session "probe the timing" transport answerer)))
      (cl-loop until (yeah-turn-done turn)
               do (sit-for 0.05))
      (let* ((records (yeah-turn-duration-test--records root "duration"))
             (ends (cl-remove-if-not
                    (lambda (r)
                      (and (equal (plist-get r :type) "tool-end")
                           (equal (plist-get r :tool) "slow-probe")))
                    records))
             (end (car ends)))
        (should (= (length ends) 1))
        (should (integerp (plist-get end :duration_ms)))
        (should (>= (plist-get end :duration_ms) 40))))))

(provide 'test-yeah-turn-duration)
;;; test-yeah-turn-duration.el ends here
