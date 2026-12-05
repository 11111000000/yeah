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

(provide 'test-yeah-journal-query)
;;; test-yeah-journal-query.el ends here
