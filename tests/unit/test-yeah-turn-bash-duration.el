;;; test-yeah-turn-bash-duration.el --- the duration of a job is a field -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The duration of a bash call is a field of the journal, not a number
;; someone sums with a script.  The settled job knows how long it ran;
;; the journal writes it as `duration_ms' next to the `exit_code' that
;; wave 184 put there.  The test runs a real `sh -c printf' through the
;; real kernel with a FAKE transport.  No network is touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)
(require 'yeah-builtins)

(defun yeah-turn-bash-duration-test--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(ert-deftest yeah-turn-bash-tool-end-carries-the-duration ()
  "A bash call that exits zero writes duration_ms into its tool-end."
  (let* ((root (make-temp-file "yeah-bash-duration" t))
         (session (yeah-session-open "bash-duration" root))
         (asks 0)
         (transport
          (lambda (_prompt callback)
            (setq asks (1+ asks))
            (if (= asks 1)
                (funcall callback
                         (list 'tool-call
                               (list (list :name "bash")
                                     (list "printf ok")
                                     (lambda (_value)
                                       (funcall callback "the command answered")))))
              (funcall callback "done"))))
         (answerer (lambda (_request) (list :effect :allow :reply :once)))
         (turn (yeah-turn-run session "run the command" transport answerer)))
    (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
    (let* ((records (yeah-turn-bash-duration-test--records root "bash-duration"))
           (ends (cl-remove-if-not
                  (lambda (r)
                    (and (equal (plist-get r :type) "tool-end")
                         (equal (plist-get r :tool) "bash")))
                  records))
           (end (car ends)))
      (should (= (length ends) 1))
      (should (eq (plist-get end :ok) t))
      (should (integerp (plist-get end :duration_ms)))
      (should (>= (plist-get end :duration_ms) 0))
      (should (integerp (plist-get end :exit_code))))))

(provide 'test-yeah-turn-bash-duration)
;;; test-yeah-turn-bash-duration.el ends here
