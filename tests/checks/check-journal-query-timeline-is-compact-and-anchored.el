;;; check-journal-query-timeline-is-compact-and-anchored.el --- the timeline names the shape, the records ride compact, the anchor pages -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The session of 2026-12-31 spent 50 of its 138 tool calls reading
;; its own journal, 36 of them through the shell: the records mode
;; answered whole payloads it never needed and there was no cursor to
;; page around a record it had already read.  Since wave i322 the
;; timeline mode answers one line per record -- id, type, tool, the
;; length of the payload and the flags -- the records mode cuts every
;; record at `yeah-journal-query--payload-chars' characters with the
;; real length stated and answers it whole on :full t, and the anchor
;; is a record id: :direction around|before|after pages around it and
;; the anchor counts in the limit.
;;
;; Exit codes: 0 -- the timeline answers the shape of the journal and
;; no payload, the compact cut shows with its dots and the stated
;; length, :full t answers the whole payload, the anchor windows
;; around/before/after pick the right records, a missing anchor is
;; refused by name, and count :by tools answers the distribution;
;; 1 -- any of these is lost.
;;
;; Control -- the timeline clause removed; THIS check answers exit 1
;; (the timeline is answered as a whole records dump again); the tree
;; is restored byte-identical (cmp-verified):
;;   cp lib/yeah-journal-query.el /tmp/check-timeline-jq.bak
;;   sed -i '/("timeline" (yeah-journal-query--timeline-answer/d' lib/yeah-journal-query.el
;;   ./scripts/dev check tests/checks/check-journal-query-timeline-is-compact-and-anchored.el
;;   cp /tmp/check-timeline-jq.bak lib/yeah-journal-query.el
;;   cmp /tmp/check-timeline-jq.bak lib/yeah-journal-query.el

;;; Code:

(require 'cl-lib)
(require 'yeah-journal-query)
(require 'yeah-result)

(defconst yeah-journal-query-check--lines
  '("{\"type\":\"header\",\"id\":0,\"session_id\":\"s\"}"
    "{\"type\":\"turn-start\",\"id\":1,\"turn_id\":\"t1\",\"timestamp\":\"2027-01-05T10:00:00+0000\",\"prompt\":\"first\"}"
    "{\"type\":\"tool-request\",\"id\":2,\"turn_id\":\"t1\",\"tool\":\"bash\",\"args\":{\"command\":\"ls\"}}"
    "{\"type\":\"tool-end\",\"id\":3,\"turn_id\":\"t1\",\"tool\":\"bash\",\"ok\":false,\"payload\":\"boom\"}"
    "{\"type\":\"user-message\",\"id\":4,\"turn_id\":\"t1\",\"payload\":\"first word\"}"
    "{\"type\":\"turn-start\",\"id\":5,\"turn_id\":\"t2\",\"timestamp\":\"2027-01-05T11:00:00+0000\",\"prompt\":\"second\"}"
    "{\"type\":\"assistant-message\",\"id\":6,\"turn_id\":\"t2\",\"payload\":\"second word\",\"progress\":true,\"from_summary\":true}"
    "{\"type\":\"finish\",\"id\":7,\"summary\":\"done\",\"assisted\":true,\"from_thinking\":true}"
    "{\"type\":\"user-message\",\"id\":8,\"payload\":\"third word\"}")
  "Nine records: two turns, one tool call answered not ok, the flags
a turn carries, and three user-messages to page around with an
anchor.  A tenth record with a 300-character payload is appended by
the writer, so the compact cut has something real to cut.")

(defun yeah-journal-query-check--write (path)
  "Write the fixture lines plus one long record at PATH.
Return the length in characters of the long record, so the length
the compact head states is checked against it."
  (let ((long (format "{\"type\":\"user-message\",\"id\":9,\"payload\":\"%s\",\"session_id\":\"s\"}"
                      (make-string 300 ?a))))
    (with-temp-buffer
      (dolist (line (append yeah-journal-query-check--lines (list long)))
        (insert line)
        (insert "\n"))
      (write-region (point-min) (point-max) path nil 'silent))
    (length long)))

(defun yeah-journal-query-check--timeline-failures (path)
  "Require the timeline of PATH to answer the shape, never a payload.
Return the failures as a list of strings, or nil."
  (let ((failures nil)
        (result (yeah-journal-query-tool path nil "timeline"))
        (text nil)
        (lines nil))
    (setq text (plist-get result :content)
          lines (split-string (or text "") "\n"))
    (unless (yeah-result-success-p result)
      (push "the timeline mode did not answer at all" failures))
    (unless (and text (string-match-p "\\`10 records:" text))
      (push "the timeline head does not count the ten records" failures))
    (unless (= (length lines) 11)
      (push (format "the timeline answers %d lines, not one head plus one per record"
                    (length lines))
            failures))
    (dolist (line (cdr lines))
      (unless (and (string-match-p "\\`[0-9]+ [a-z-]+" line)
                   (string-match-p " [0-9]+ " line))
        (push (format "a timeline line lost its five fields: %s" line)
              failures)))
    (dolist (forbidden '("session_id" "turn_id" "schema_version"
                         "command" "boom" "first word" "second word"
                         "third word"))
      (when (and text (string-match-p (regexp-quote forbidden) text))
        (push (format "the timeline carries the payload %s" forbidden)
              failures)))
    (unless (and text (nth 7 lines)
                 (string-match-p "\\`6 assistant-message  [0-9]+ progress,from_summary\\'"
                                 (nth 7 lines)))
      (push "the timeline does not name the flags of record 6" failures))
    (unless (and text (nth 4 lines)
                 (string-match-p "\\`3 tool-end bash [0-9]+ !\\'"
                                 (nth 4 lines)))
      (push "the timeline does not name the not-ok tool-end" failures))
    failures))

(defun yeah-journal-query-check--compact-failures (path long-len)
  "Require the records mode of PATH to answer compact and, on :full
t, whole.  LONG-LEN is the length of the long record.  Return the
failures as a list of strings, or nil."
  (let ((failures nil)
        (result (yeah-journal-query-tool path "user-message" "records" 1))
        (text nil))
    (setq text (plist-get result :content))
    (unless (yeah-result-success-p result)
      (push "the compact records mode did not answer" failures))
    (unless (and text (string-match-p
                       (format "user-message  %d  · " long-len) text))
      (push "the compact head does not state the real length of the record"
            failures))
    (unless (and text (string-match-p (make-string 100 ?a) text))
      (push "the compact cut lost the head of the long payload" failures))
    (when (and text (string-match-p (make-string 200 ?a) text))
      (push "the compact records mode answered more than the cut" failures))
    (unless (and text (string-match-p "\\.\\.\\." text))
      (push "the compact cut does not name itself with the dots" failures))
    (let ((whole (yeah-journal-query-tool
                  path "user-message" "records" 1
                  nil nil nil nil nil nil t)))
      (setq text (plist-get whole :content))
      (unless (and (yeah-result-success-p whole)
                   text (string-match-p (make-string 300 ?a) text))
        (push ":full t did not answer the whole payload" failures))
      (when (and text (string-match-p "\\.\\.\\." text))
        (push ":full t still names a cut with the dots" failures)))
    failures))

(defun yeah-journal-query-check--anchor-failures (path)
  "Require the anchor of PATH to page around, up to and after a record,
and a missing anchor to be refused by name.  Return the failures as
a list of strings, or nil."
  (let ((failures nil))
    ;; around: the anchor sits inside the window, which is three wide.
    (let ((text (plist-get (yeah-journal-query-tool
                            path nil "records" 3 nil nil nil "6" "around")
                           :content)))
      (unless (string-match-p "3 records around anchor 6:" text)
        (push "the around window does not name its shape" failures))
      (dolist (id '("5 turn-start" "6 assistant-message" "7 finish"))
        (unless (string-match-p (regexp-quote id) text)
          (push (format "the around window lost %s" id) failures)))
      (when (or (string-match-p "4 user-message" text)
                (string-match-p "8 user-message" text))
        (push "the around window is wider than its limit" failures)))
    ;; before: the window ends at the anchor.
    (let ((text (plist-get (yeah-journal-query-tool
                            path nil "records" 3 nil nil nil "6" "before")
                           :content)))
      (unless (string-match-p "3 records up to anchor 6:" text)
        (push "the before window does not name its shape" failures))
      (dolist (id '("4 user-message" "5 turn-start" "6 assistant-message"))
        (unless (string-match-p (regexp-quote id) text)
          (push (format "the before window lost %s" id) failures)))
      (when (string-match-p "7 finish" text)
        (push "the before window answers past its anchor" failures)))
    ;; after: the window starts one past the anchor.
    (let ((text (plist-get (yeah-journal-query-tool
                            path nil "records" 3 nil nil nil "6" "after")
                           :content)))
      (unless (string-match-p "3 records after anchor 6:" text)
        (push "the after window does not name its shape" failures))
      (dolist (id '("7 finish" "8 user-message" "9 user-message"))
        (unless (string-match-p (regexp-quote id) text)
          (push (format "the after window lost %s" id) failures)))
      (when (string-match-p "6 assistant-message" text)
        (push "the after window answers from its anchor" failures)))
    ;; An anchor no record carries is refused by name.
    (let ((caught nil))
      (condition-case err
          (yeah-journal-query-tool path nil "records" nil nil nil nil
                                   "99" "around")
        (user-error (setq caught (error-message-string err))))
      (unless (and caught (string-match-p "99" caught))
        (push "the missing anchor 99 was not refused by name" failures)))
    failures))

(defun yeah-journal-query-check--by-tools-failures (path)
  "Require the count mode with :by tools to answer the distribution.
Return the failures as a list of strings, or nil."
  (let ((failures nil)
        (t1 (yeah-journal-query-tool path nil "count" nil nil nil
                                     "t1" nil nil "tools")))
    (let ((text (plist-get t1 :content))
          (details (plist-get (yeah-result-details t1) :metadata)))
      (unless (and (yeah-result-success-p t1)
                   text (string-match-p "1 tool calls, turn t1" text)
                   (string-match-p "bash 1" text))
        (push "the count :by tools lost the distribution of turn t1"
              failures))
      (unless (and (= (plist-get details :count) 1)
                   (= (plist-get (plist-get details :tools) :bash) 1))
        (push "the count :by tools metadata lost the counts" failures)))
    (let ((text (plist-get (yeah-journal-query-tool
                            path nil "count" nil nil nil nil nil nil
                            "tools")
                           :content)))
      (unless (and text (string-match-p "1 tool calls in" text)
                   (string-match-p "bash 1" text))
        (push "the count :by tools lost the whole-journal distribution"
              failures)))
    failures))

(let ((failures nil))
  (let* ((root (make-temp-file "yeah-timeline-jq" t))
         (path (expand-file-name "session.jsonl" root))
         (long-len (yeah-journal-query-check--write path)))
    (unwind-protect
        (dolist (part (list (yeah-journal-query-check--timeline-failures
                             path)
                            (yeah-journal-query-check--compact-failures
                             path long-len)
                            (yeah-journal-query-check--anchor-failures
                             path)
                            (yeah-journal-query-check--by-tools-failures
                             path)))
          (dolist (failure part) (push failure failures)))
      (ignore-errors (delete-directory root t))))
  (dolist (failure failures)
    (message "timeline-jq-check: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-journal-query-timeline-is-compact-and-anchored.el ends here
