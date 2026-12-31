;;; check-journal-query-never-answers-a-false-empty.el --- an empty :type is an input error, never a successful «0 records of type :» -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The session of 2026-12-31 asked the journal for the usage records
;; with an empty :type and was answered with a successful «0 records
;; of type :» in the count and the records modes: a malformed question
;; answered as if it were a real one, and the session went to the
;; shell for a round it had already paid.  Since wave i320 an empty
;; :type in a typed mode is an input error -- «the type is empty; give
;; a record type or omit it» -- and one helper
;; (yeah-journal-query--optional) decides «an empty string is not
;; given» for every optional string of the tool (path, mode, turn),
;; so :mode "" answers the summary and :turn "" no longer filters.
;;
;; Exit codes: 0 -- the empty :type is refused by name in both typed
;; modes, a typed question with no matches keeps «0 records of type
;; service-exit», and the empty optional strings behave as absent;
;; 1 -- the false empty is answered, or an empty optional string is a
;; filter that matches nothing.
;;
;; Control -- the guard removed; THIS check answers exit 1 (the false
;; empty is answered again); the tree is restored byte-identical
;; (cmp-verified):
;;   cp lib/yeah-journal-query.el /tmp/check-false-empty-yeah-journal-query.bak
;;   sed -i '/(when (and (stringp type) (= (length type) 0))/,+2d' lib/yeah-journal-query.el
;;   ./scripts/dev check tests/checks/check-journal-query-never-answers-a-false-empty.el
;;   cp /tmp/check-false-empty-yeah-journal-query.bak lib/yeah-journal-query.el

;;; Code:

(require 'cl-lib)
(require 'yeah-journal-query)
(require 'yeah-result)

(defconst yeah-journal-query-check--lines
  '("{\"type\":\"header\",\"id\":0,\"session_id\":\"s\"}"
    "{\"type\":\"turn-start\",\"id\":1,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-31T10:00:00+0000\",\"prompt\":\"first\"}"
    "{\"type\":\"request-started\",\"id\":2,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-31T10:00:01+0000\"}"
    "{\"type\":\"usage\",\"id\":3,\"turn_id\":\"t1\",\"input\":100,\"output\":20,\"cached\":0,\"timestamp\":\"2026-12-31T10:00:02+0000\"}"
    "{\"type\":\"usage\",\"id\":4,\"turn_id\":\"t1\",\"input\":50,\"output\":7,\"cached\":0,\"timestamp\":\"2026-12-31T10:00:03+0000\"}"
    "{\"type\":\"turn-end\",\"id\":5,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-31T10:00:04+0000\",\"state\":\"completed\"}"))

(defun yeah-journal-query-check--write (path)
  "Write the fixture lines at PATH and return PATH."
  (with-temp-buffer
    (dolist (line yeah-journal-query-check--lines)
      (insert line)
      (insert "\n"))
    (write-region (point-min) (point-max) path nil 'silent))
  path)

(defun yeah-journal-query-check--refusal (path mode)
  "Require the empty :type of MODE to be refused by name.
Return the failure as a string, or nil when the refusal is right.
The failure travels as the return value, never as a push onto a
parameter: the check of wave i317 pushed onto its parameter and
the caller never collected the list that never grew."
  (let ((caught nil))
    (condition-case err
        (yeah-journal-query-tool path "" mode)
      (user-error
       (setq caught (error-message-string err))))
    (cond
     ((null caught)
      (format "the empty :type in the %s mode was answered (%s): the false empty is a success again"
              mode (or caught "no error signaled")))
     ((string-match-p "0 records of type" caught)
      (format "the refusal of the empty :type in the %s mode answers the false empty"
              mode))
     ((not (string-match-p
            "the type is empty; give a record type or omit it" caught))
      (format "the refusal of the empty :type in the %s mode does not name the input error: %s"
              mode caught))
     (t nil))))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-false-empty" t))
         (path (yeah-journal-query-check--write
                (expand-file-name "session.jsonl" root))))
    (unwind-protect
        (progn
          ;; The empty :type is an input error in both typed modes.
          (dolist (mode '("count" "records"))
            (let ((failure (yeah-journal-query-check--refusal
                            path mode)))
              (when failure (push failure failures))))
          ;; A typed question with no matches keeps its answer.
          (let ((empty (yeah-journal-query-tool path "service-exit" "count")))
            (unless (and (yeah-result-success-p empty)
                         (string-match-p "0 records of type service-exit"
                                         (plist-get empty :content)))
              (push "a real typed query with no matches lost its «0 records» text"
                    failures)))
          ;; A typed question with matches counts them.
          (let ((usage (yeah-journal-query-tool path "usage" "count")))
            (unless (and (yeah-result-success-p usage)
                         (string-match-p "2 records of type usage"
                                         (plist-get usage :content)))
              (push "the count of the usage records is wrong or lost" failures)))
          ;; Without a type the records mode answers records of every
          ;; type.
          (let ((all (yeah-journal-query-tool path nil "records")))
            (unless (and (yeah-result-success-p all)
                         (string-match-p "6 records" (plist-get all :content)))
              (push "the untyped records mode did not answer every record" failures)))
          ;; An empty :mode is not given: the summary answers.
          (let ((summary (yeah-journal-query-tool path "usage" "")))
            (unless (yeah-result-success-p summary)
              (push "an empty :mode was treated as a mode name and refused" failures)))
          ;; An empty :turn is not given: nothing is filtered.
          (let ((unturned (yeah-journal-query-tool
                           path nil "records" nil nil nil "")))
            (unless (and (yeah-result-success-p unturned)
                         (string-match-p "6 records" (plist-get unturned :content)))
              (push "an empty :turn filtered every record away" failures))))
      (ignore-errors (delete-directory root t))))
  (dolist (failure failures)
    (message "false-empty-check: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-journal-query-never-answers-a-false-empty.el ends here
