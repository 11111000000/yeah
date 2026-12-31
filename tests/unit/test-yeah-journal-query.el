;;; test-yeah-journal-query.el --- the journal answers by fields -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; A count taken from the fields of the schema is a count that tells the
;; truth; a count taken from the payload by words is a count that lies.
;; The live session of 2026-12-03 filtered a journal for "error" and
;; found 18 matches -- every one of them a word inside the read text.
;; This test holds the tool to the fields: a journal with known records
;; must answer counts, sums and samples that match it exactly.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-journal-query)
(require 'yeah-tools)

(defconst yeah-journal-query-test--lines
  '("{\"type\":\"header\",\"id\":0,\"session_id\":\"s\"}"
    "{\"type\":\"tool-request\",\"id\":1,\"tool\":\"bash\",\"session_id\":\"s\"}"
    "{\"type\":\"tool-end\",\"id\":2,\"tool\":\"bash\",\"ok\":false,\"payload\":\"x\"}"
    "{\"type\":\"usage\",\"id\":3,\"input\":100,\"output\":20,\"cached\":500,\"session_id\":\"s\"}"
    "{\"type\":\"usage\",\"id\":4,\"input\":30,\"output\":5,\"cached\":0,\"session_id\":\"s\"}"
    "{\"type\":\"permission-decision\",\"id\":5,\"effect\":\"deny\",\"action\":\"bash\",\"session_id\":\"s\"}"
    "{\"type\":\"permission-decision\",\"id\":6,\"effect\":\"allow\",\"action\":\"read\",\"session_id\":\"s\"}"
    "{\"type\":\"finish\",\"id\":7,\"summary\":\"done\",\"session_id\":\"s\"}")
  "A journal with a known shape.")

(defun yeah-journal-query-test--write ()
  "Write the known journal to a temporary file and return its path."
  (let ((path (make-temp-file "yeah-journal-query" nil ".jsonl")))
    (with-temp-buffer
      (dolist (line yeah-journal-query-test--lines)
        (insert line "\n"))
      (write-region (point-min) (point-max) path))
    path))

(ert-deftest yeah-journal-query-summary-counts-by-fields ()
  "The summary answers counts, usage sums and denials from the fields."
  (let* ((path (yeah-journal-query-test--write))
         (result (yeah-journal-query-tool path))
         (details (plist-get (yeah-result-details result) :metadata)))
    (should (= (plist-get details :records) 8))
    (should (= (plist-get (plist-get details :usage) :input) 130))
    (should (= (plist-get (plist-get details :usage) :output) 25))
    (should (= (plist-get (plist-get details :usage) :cached) 500))
    (should (= (plist-get details :denied) 1))
    (let ((counts (plist-get details :counts)))
      (should (= (plist-get counts :tool-end) 1))
      (should (= (plist-get counts :permission-decision) 2)))))

(ert-deftest yeah-journal-query-count-mode-filters-by-type ()
  "The count mode counts only the records of the type that was asked."
  (let* ((path (yeah-journal-query-test--write))
         (result (yeah-journal-query-tool path "usage" "count"))
         (details (plist-get (yeah-result-details result) :metadata)))
    (should (= (plist-get details :count) 2))))

(ert-deftest yeah-journal-query-records-mode-is-bounded ()
  "The records mode returns at most the bound, and the last ones first."
  (let* ((path (yeah-journal-query-test--write))
         (result (yeah-journal-query-tool path "usage" "records" 1))
         (text (yeah-result-model-text result)))
    (should (string-match-p "1 of 2 records" text))
    ;; the last usage record is id 4
    (should (string-match-p "\\\"id\\\":4" text))))

(ert-deftest yeah-journal-query-records-mode-keeps-non-ascii-words ()
  "The records mode returns the words of the journal as they were written,
and the bound of the record cuts characters and not bytes.
The live session of 2026-12-04 read its own journal and saw U+FFFD where
its Russian words were: `json-serialize' answers with the bytes of UTF-8,
and a bound that cut bytes cut the characters of those words in half."
  (let* ((path (make-temp-file "yeah-journal-query-cyr" nil ".jsonl"))
         (replacement (char-to-string #xfffd))
         (payload (concat "Изучи себя " (make-string 700 ?а)))
         (result nil)
         (text nil))
    (with-temp-buffer
      (insert (format
               "{\"type\":\"user-message\",\"payload\":\"%s\",\"id\":1,\"schema_version\":1,\"session_id\":\"s\"}\n"
               payload))
      (write-region (point-min) (point-max) path))
    (setq result (yeah-journal-query-tool path "user-message" "records" 1)
          text (yeah-result-model-text result))
    (should (string-match-p "Изучи себя" text))
    ;; The bound of one record is characters: a record of multibyte words
    ;; answers 500 characters and not 500 bytes.
    (should (equal (+ (length "1 records of type user-message:\n")
                      yeah-journal-query--record-chars)
                   (length text)))
    (should-not (string-match-p (regexp-quote replacement) text))))

(ert-deftest yeah-journal-query-skips-a-foreign-line ()
  "A line that is not a record does not end the answer."
  (let ((path (make-temp-file "yeah-journal-query" nil ".jsonl")))
    (with-temp-buffer
      (insert "{\"type\":\"header\",\"id\":0}\n")
      (insert "this is not json\n")
      (insert "{\"type\":\"finish\",\"id\":1}\n")
      (write-region (point-min) (point-max) path))
    (let* ((result (yeah-journal-query-tool path))
           (details (plist-get (yeah-result-details result) :metadata)))
      (should (= (plist-get details :records) 2)))))

(ert-deftest yeah-journal-query-counts-denied-not-the-word-error ()
  "The word `error' in a payload is not a denial; the field is."
  (let ((path (make-temp-file "yeah-journal-query" nil ".jsonl")))
    (with-temp-buffer
      (insert "{\"type\":\"tool-end\",\"id\":1,\"ok\":true,\"payload\":\"the error word sits here\"}\n")
      (insert "{\"type\":\"permission-decision\",\"id\":2,\"effect\":\"deny\",\"action\":\"bash\"}\n")
      (write-region (point-min) (point-max) path))
    (let* ((result (yeah-journal-query-tool path))
           (details (plist-get (yeah-result-details result) :metadata)))
      (should (= (plist-get details :denied) 1)))))

(defconst yeah-journal-query-test--turn-lines
  '("{\"type\":\"header\",\"id\":0,\"session_id\":\"s\"}"
    "{\"type\":\"turn-start\",\"id\":1,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-09T10:00:00+0000\",\"prompt\":\"first\"}"
    "{\"type\":\"request-started\",\"id\":2,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-09T10:00:01+0000\"}"
    "{\"type\":\"usage\",\"id\":3,\"turn_id\":\"t1\",\"input\":100,\"output\":20,\"cached\":0,\"timestamp\":\"2026-12-09T10:00:02+0000\"}"
    "{\"type\":\"turn-end\",\"id\":4,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-09T10:00:03+0000\",\"state\":\"completed\"}"
    "{\"type\":\"turn-start\",\"id\":5,\"turn_id\":\"t2\",\"timestamp\":\"2026-12-09T11:00:00+0000\",\"prompt\":\"second\"}"
    "{\"type\":\"request-started\",\"id\":6,\"turn_id\":\"t2\",\"timestamp\":\"2026-12-09T11:00:01+0000\"}"
    "{\"type\":\"usage\",\"id\":7,\"turn_id\":\"t2\",\"input\":50,\"output\":7,\"cached\":0,\"timestamp\":\"2026-12-09T11:00:02+0000\"}"
    "{\"type\":\"service-exit\",\"id\":8,\"timestamp\":\"2026-12-09T11:00:03+0000\",\"reason\":\"killed: a signal stopped the service while a client was connected\"}")
  "A journal with two turns: one finished, one the service ended.")

(defun yeah-journal-query-test--write-turns ()
  "Write the two-turn journal to a temporary file and return its path."
  (let ((path (make-temp-file "yeah-journal-turns" nil ".jsonl")))
    (with-temp-buffer
      (dolist (line yeah-journal-query-test--turn-lines)
        (insert line "\n"))
      (write-region (point-min) (point-max) path))
    path))

(ert-deftest yeah-journal-query-runs-names-the-turns ()
  (let* ((path (yeah-journal-query-test--write-turns))
         (result (yeah-journal-query-tool path nil "runs"))
         (entries (plist-get (plist-get result :metadata) :entries)))
    (unwind-protect
        (progn
          (should (= (length entries) 2))
          (should (equal (plist-get (nth 0 entries) :turn_id) "t1"))
          (should (equal (plist-get (nth 0 entries) :terminal) "completed"))
          (should (= (plist-get (nth 0 entries) :requests) 1))
          (should (= (plist-get (nth 0 entries) :input) 100))
          (should (= (plist-get (nth 0 entries) :output) 20))
          (should (equal (plist-get (nth 1 entries) :turn_id) "t2"))
          (should (equal (plist-get (nth 1 entries) :terminal)
                         "the service ended"))
          (should (string-match-p "the service ended"
                                  (plist-get result :content))))
      (delete-file path))))

(ert-deftest yeah-journal-query-window-skips-and-limits ()
  (let* ((path (yeah-journal-query-test--write-turns))
         (second (yeah-journal-query-tool path "usage" "records" nil 1 1))
         (beyond (yeah-journal-query-tool path "usage" "records" nil 9 3)))
    (unwind-protect
        (progn
          ;; The window skips the first usage and takes exactly one.
          (should (string-match-p "50" (plist-get second :content)))
          (should (not (string-match-p "100" (plist-get second :content))))
          ;; A skip past the end answers no records.
          (should (string-match-p "0 of 2 records" (plist-get beyond :content))))
      (delete-file path))))

(ert-deftest yeah-journal-query-exits-name-the-reasons ()
  (let* ((path (yeah-journal-query-test--write-turns))
         (result (yeah-journal-query-tool path nil "exits"))
         (metadata (plist-get result :metadata)))
    (unwind-protect
        (progn
          (should (= (plist-get metadata :count) 1))
          (should (string-match-p "killed: a signal stopped the service"
                                  (plist-get result :content))))
      (delete-file path))))

(ert-deftest yeah-journal-query-an-empty-number-takes-the-default ()
  ;; The rake the live session of 2026-12-09 stepped on twice: last=""
  ;; was refused by name.  The registry now treats an empty optional
  ;; number as absent, and the tool answers with its default.
  (let* ((path (yeah-journal-query-test--write-turns))
         (spec (car (yeah-journal-query-tools))))
    (unwind-protect
        (let ((result (yeah-tools--validate-and-apply
                       "journal-query" spec (list path "usage" "records" ""))))
          (should (plist-get result :ok))
          (should (string-match-p "records" (plist-get result :content))))
      (delete-file path))))

(defconst yeah-journal-query-test--prefix-lines
  '("{\"type\":\"header\",\"id\":0,\"session_id\":\"s\"}"
    "{\"type\":\"turn-start\",\"id\":1,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-29T10:00:00+0000\",\"prompt\":\"first\"}"
    "{\"type\":\"request-started\",\"id\":2,\"turn_id\":\"t1\",\"timestamp\":\"2026-12-29T10:00:01+0000\"}"
    "{\"type\":\"tool-request\",\"id\":3,\"turn_id\":\"t1\",\"tool\":\"read\",\"timestamp\":\"2026-12-29T10:00:02+0000\"}"
    "{\"type\":\"tool-end\",\"id\":4,\"turn_id\":\"t1\",\"tool\":\"read\",\"ok\":true,\"timestamp\":\"2026-12-29T10:00:02+0000\"}"
    "{\"type\":\"tool-request\",\"id\":5,\"turn_id\":\"t1\",\"tool\":\"edit\",\"timestamp\":\"2026-12-29T10:00:03+0000\"}"
    "{\"type\":\"tool-end\",\"id\":6,\"turn_id\":\"t1\",\"tool\":\"edit\",\"ok\":true,\"timestamp\":\"2026-12-29T10:00:03+0000\"}"
    "{\"type\":\"usage\",\"id\":7,\"turn_id\":\"t1\",\"input\":100,\"output\":20,\"cached\":0,\"timestamp\":\"2026-12-29T10:00:04+0000\"}"
    "{\"type\":\"turn-end\",\"id\":8,\"turn_id\":\"t1\",\"state\":\"completed\",\"timestamp\":\"2026-12-29T10:00:05+0000\"}"
    "{\"type\":\"turn-start\",\"id\":9,\"turn_id\":\"t10\",\"timestamp\":\"2026-12-29T11:00:00+0000\",\"prompt\":\"second\"}"
    "{\"type\":\"request-started\",\"id\":10,\"turn_id\":\"t10\",\"timestamp\":\"2026-12-29T11:00:01+0000\"}"
    "{\"type\":\"tool-request\",\"id\":11,\"turn_id\":\"t10\",\"tool\":\"read\",\"timestamp\":\"2026-12-29T11:00:02+0000\"}"
    "{\"type\":\"tool-end\",\"id\":12,\"turn_id\":\"t10\",\"tool\":\"read\",\"ok\":true,\"timestamp\":\"2026-12-29T11:00:02+0000\"}"
    "{\"type\":\"usage\",\"id\":13,\"turn_id\":\"t10\",\"input\":50,\"output\":7,\"cached\":0,\"timestamp\":\"2026-12-29T11:00:03+0000\"}"
    "{\"type\":\"turn-end\",\"id\":14,\"turn_id\":\"t10\",\"state\":\"completed\",\"timestamp\":\"2026-12-29T11:00:04+0000\"}")
  "Two turns whose ids collide as a bare prefix: t1 and t10.
The verification turn of 2026-12-29 grepped the raw journal for the
turn-id prefix its own grep commands carried and counted 18 calls
where 17 were real -- the neighbour turn t10 leaked into t1.  This
fixture holds that collision: t1 made two tool calls and t10 one, so a
substring filter over the same journal answers three.")

(defun yeah-journal-query-test--write-prefix ()
  "Write the prefix-collision journal to a temporary file."
  (let ((path (make-temp-file "yeah-journal-prefix" nil ".jsonl")))
    (with-temp-buffer
      (dolist (line yeah-journal-query-test--prefix-lines)
        (insert line "\n"))
      (write-region (point-min) (point-max) path))
    path))

(ert-deftest yeah-journal-query-turn-count-is-full-field-not-prefix ()
  "A turn filter counts the records whose turn_id EQUALS it.
The control: read the filter as a prefix or a substring and the count
of turn t1 rises from two to three, the self-contamination of the raw
grep this wave closes."
  (let ((path (yeah-journal-query-test--write-prefix)))
    (unwind-protect
        (let* ((t1 (yeah-journal-query-tool path "tool-request" "count"
                                            nil nil nil "t1"))
               (t10 (yeah-journal-query-tool path "tool-request" "count"
                                             nil nil nil "t10"))
               (all (yeah-journal-query-tool path "tool-request" "count"))
               (empty (yeah-journal-query-tool path "tool-request" "count"
                                               nil nil nil "")))
          (should (= (plist-get (plist-get (yeah-result-details t1) :metadata)
                                :count)
                     2))
          (should (= (plist-get (plist-get (yeah-result-details t10) :metadata)
                                :count)
                     1))
          ;; No turn given: the mode answers the whole journal, unchanged.
          (should (= (plist-get (plist-get (yeah-result-details all) :metadata)
                                :count)
                     3))
          ;; An empty turn is "not given", like an empty path.
          (should (= (plist-get (plist-get (yeah-result-details empty) :metadata)
                                :count)
                     3))
          (should (equal (plist-get (plist-get (yeah-result-details t1) :metadata)
                                    :turn)
                         "t1"))
          (should (string-match-p "turn t1" (plist-get t1 :content))))
      (delete-file path))))

(ert-deftest yeah-journal-query-turn-records-never-leak-the-neighbour ()
  "The records mode with a turn shows no record of another turn."
  (let ((path (yeah-journal-query-test--write-prefix)))
    (unwind-protect
        (let* ((result (yeah-journal-query-tool path "tool-request" "records"
                                                nil nil nil "t1"))
               (text (yeah-result-model-text result)))
          (should (string-match-p "\"turn_id\":\"t1\"" text))
          (should-not (string-match-p "\"turn_id\":\"t10\"" text))
          (should (= (plist-get (plist-get (yeah-result-details result)
                                           :metadata)
                                :total)
                     2)))
      (delete-file path))))

(ert-deftest yeah-journal-query-runs-carry-per-turn-tool-counts ()
  "The runs entry of a turn names its tool calls by name and count."
  (let ((path (yeah-journal-query-test--write-prefix)))
    (unwind-protect
        (let* ((result (yeah-journal-query-tool path nil "runs"))
               (entries (plist-get (plist-get result :metadata) :entries))
               (first (nth 0 entries))
               (second (nth 1 entries)))
          (should (equal (plist-get first :turn_id) "t1"))
          (should (equal (plist-get (plist-get first :tools) :read) 1))
          (should (equal (plist-get (plist-get first :tools) :edit) 1))
          (should (equal (plist-get second :turn_id) "t10"))
          (should (equal (plist-get (plist-get second :tools) :read) 1))
          (should-not (plist-get (plist-get second :tools) :edit))
          (should (string-match-p "tools: read 1, edit 1"
                                  (plist-get result :content))))
      (delete-file path))))

(ert-deftest yeah-journal-query-empty-type-is-an-input-error ()
  ;; The session of 2026-12-31 sent :type "" and was answered with a
  ;; successful «0 records of type :» in the count and the records
  ;; modes -- a malformed question answered as if it were a real one.
  ;; The refusal names the defect; a call without :type still answers.
  (let* ((path (yeah-journal-query-test--write))
         (spec (car (yeah-journal-query-tools))))
    (unwind-protect
        (progn
          (dolist (mode '("count" "records"))
            (let ((err (should-error
                        (yeah-journal-query-tool path "" mode)
                        :type 'user-error)))
              (should (string-match-p
                       "the type is empty; give a record type or omit it"
                       (error-message-string err)))
              ;; The false empty is never the answer of a typed question.
              (should-not (string-match-p "0 records of type :"
                                          (error-message-string err)))))
          ;; A real typed query that finds nothing keeps its text, with
          ;; the type named.
          (let ((real (yeah-journal-query-tool path "service-exit" "count")))
            (should (plist-get real :ok))
            (should (string-match-p "0 records of type service-exit"
                                    (plist-get real :content))))
          ;; A call without :type answers records of every type.
          (let ((untyped (yeah-journal-query-tool path nil "records")))
            (should (plist-get untyped :ok))
            (should (string-match-p "8 records of type"
                                    (plist-get untyped :content)))
            (should-not (string-match-p "0 records of type :"
                                        (plist-get untyped :content)))))
      (delete-file path))))

(provide 'test-yeah-journal-query)
;;; test-yeah-journal-query.el ends here
