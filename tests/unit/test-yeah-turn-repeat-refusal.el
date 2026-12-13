;;; test-yeah-turn-repeat-refusal.el --- a repeat costs a word, not a budget -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The budget of the refusals counts the distinct tools: a model that
;; calls the same refused tool again hears the same refusal with a
;; stronger word, and the budget is not spent twice on one refusal.
;; The live session of 2026-12-03 spent three of its five refusals on
;; todo_add in one batch, and the run died of refusals that taught it
;; nothing new.
;;
;; The transport below is a FAKE that calls the refused probe twice and
;; then finishes.  No network is touched.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'json)
(require 'yeah-session)
(require 'yeah-turn)
(require 'yeah-tools)
(require 'yeah-perm)

(defun yeah-turn-repeat-test--records (root name)
  "Return the records of the log of session NAME under ROOT."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (format "sessions/%s.jsonl" name) root))
    (mapcar (lambda (line) (json-parse-string line :object-type 'plist))
            (split-string (buffer-string) "\n" t))))

(ert-deftest yeah-turn-a-repeat-of-a-refusal-costs-a-word-not-a-budget ()
  "Two calls of one refused tool count one refusal, and the second
refusal says it is a repeat."
  (yeah-tools-reset-for-test)
  (yeah-tools-register
   (list :name "probe" :description "probe" :input nil
         :handler (lambda () "the probe ran")))
  (let* ((root (make-temp-file "yeah-repeat" t))
         (session (yeah-session-open "repeat" root))
         (asks 0)
         (transport
          (lambda (_prompt callback)
            (setq asks (1+ asks))
            (cond
             ((= asks 1)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list)
                                   (lambda (_v)
                                     (funcall callback "next"))))))
             ((= asks 2)
              (funcall callback
                       (list 'tool-call
                             (list (list :name "probe") (list)
                                   (lambda (_v)
                                     (funcall callback "next"))))))
             (t
              (funcall callback
                       (list 'tool-call
                             (list (list :name "finish")
                                   (list "done")
                                   (lambda (_v)
                                     (funcall callback "done"))))
                       (list :yeah-streamed-text
                             "Вот полный ответ человеку, длиннее порога обрывков."))))))
         (answerer (lambda (_request)
                     (list :effect :deny :reply :reject
                           :reason "the probe is not allowed")))
         (turn (yeah-turn-run session "call the probe" transport answerer
                              nil nil nil nil nil nil nil nil nil 5)))
    (cl-loop until (yeah-turn-done turn) do (sit-for 0.05))
    ;; one refused tool: the budget holds one refusal, not two
    (should (= (yeah-turn-refusals turn) 1))
    (should (eq 'completed (yeah-turn-state turn)))
    ;; the second refusal names itself a repeat
    (let* ((records (yeah-turn-repeat-test--records root "repeat"))
           (refusal-ends (cl-remove-if-not
                          (lambda (r)
                            (and (equal (plist-get r :type) "tool-end")
                                 (equal (plist-get r :ok) :false)))
                          records))
           (texts (mapcar (lambda (r) (or (plist-get r :payload) ""))
                          refusal-ends)))
      (should (>= (length texts) 2))
      (should (string-match-p "the probe is not allowed" (nth 0 texts)))
      (should (string-match-p "was refused again" (nth 1 texts))))))

(provide 'test-yeah-turn-repeat-refusal)
;;; test-yeah-turn-repeat-refusal.el ends here
