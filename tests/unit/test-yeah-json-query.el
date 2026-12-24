;;; test-yeah-json-query.el --- JSON files answer by fields -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-17 (session-2-61c28a) spent thirty-one
;; python heredocs reading fields of spec.json: the schema version, the
;; claims by their ids, the claims whose checks touch a file.  The tool
;; `json-query' answers the same questions by fields, in one call, and
;; these tests ask of it exactly what that session asked of python.

;;; Code:

(require 'ert)
(require 'yeah-json-query)

(defun yeah-json-query--fixture ()
  "Return the path of a small JSON stand with two claims."
  (let ((path (make-temp-file "yeah-json-query-" nil ".json")))
    (with-temp-file path
      (insert "{\"schema_version\":7,\"claims\":[{\"id\":\"alpha\",\"scope\":[\"lib/a.el\"],\"text\":\"первый\"},{\"id\":\"beta\",\"scope\":[\"lib/b.el\"],\"text\":\"второй\"}]}"))
    path))

(ert-deftest json-query-reads-a-scalar-field ()
  (let* ((path (yeah-json-query--fixture))
         (answer (yeah-json-query-tool path "schema_version")))
    (unwind-protect
        (progn
          (should (plist-get answer :ok))
          (should (string-match-p "7" (plist-get answer :content)))
          (should (= (plist-get (plist-get answer :metadata) :count) 1)))
      (delete-file path))))

(ert-deftest json-query-walks-an-array ()
  (let* ((path (yeah-json-query--fixture))
         (answer (yeah-json-query-tool path "claims[].id")))
    (unwind-protect
        (progn
          (should (plist-get answer :ok))
          (should (string-match-p "alpha" (plist-get answer :content)))
          (should (string-match-p "beta" (plist-get answer :content)))
          (should (= (plist-get (plist-get answer :metadata) :count) 2)))
      (delete-file path))))

(ert-deftest json-query-filters-and-projects ()
  (let* ((path (yeah-json-query--fixture))
         (answer (yeah-json-query-tool path "claims[]" "b.el" "id")))
    (unwind-protect
        (progn
          (should (plist-get answer :ok))
          (should (string-match-p "beta" (plist-get answer :content)))
          (should-not (string-match-p "alpha" (plist-get answer :content)))
          (should (= (plist-get (plist-get answer :metadata) :count) 1)))
      (delete-file path))))

(ert-deftest json-query-takes-an-index ()
  (let* ((path (yeah-json-query--fixture))
         (answer (yeah-json-query-tool path "claims[1].id")))
    (unwind-protect
        (progn
          (should (plist-get answer :ok))
          (should (string-match-p "beta" (plist-get answer :content)))
          (should (string-match-p "1 element" (plist-get answer :content))))
      (delete-file path))))

(ert-deftest json-query-keeps-the-utf-8-of-the-words ()
  (let* ((path (yeah-json-query--fixture))
         (answer (yeah-json-query-tool path "claims[0].text")))
    (unwind-protect
        (progn
          (should (plist-get answer :ok))
          (should (string-match-p "первый" (plist-get answer :content)))
          (should-not (string-match-p "\uFFFD" (plist-get answer :content))))
      (delete-file path))))

(ert-deftest json-query-bounds-the-answer ()
  (let* ((path (yeah-json-query--fixture))
         (answer (yeah-json-query-tool path "claims[].id" nil nil 1)))
    (unwind-protect
        (progn
          (should (plist-get answer :ok))
          (should (= (plist-get (plist-get answer :metadata) :count) 1))
          (should (= (plist-get (plist-get answer :metadata) :total) 2))
          (should (string-match-p "1 of 2" (plist-get answer :content))))
      (delete-file path))))

(ert-deftest json-query-says-nothing-matched-a-missing-field ()
  (let* ((path (yeah-json-query--fixture))
         (answer (yeah-json-query-tool path "nope")))
    (unwind-protect
        (progn
          (should (plist-get answer :ok))
          (should (string-match-p "nothing matched"
                                  (plist-get answer :content))))
      (delete-file path))))

(ert-deftest json-query-refuses-the-honest-errors ()
  (let ((path (yeah-json-query--fixture)))
    (unwind-protect
        (progn
          (should-error (yeah-json-query-tool "/no/such/file.json" "x")
                        :type 'user-error)
          (should-error (yeah-json-query-tool path "schema_version[]")
                        :type 'user-error)
          (should-error (yeah-json-query-tool path "")
                        :type 'user-error))
      (delete-file path))))

(ert-deftest json-query-answers-the-spec-of-the-project ()
  (let* ((version (yeah-json-query-tool "spec.json" "schema_version"))
         (ids (yeah-json-query-tool "spec.json" "claims[].id"))
         ;; The tool must answer with the version the standing
         ;; specification actually carries.  The literal here went
         ;; stale when the format moved from 7 to 8 (the walk of
         ;; 2026-12-24) -- a literal goes stale at every move, so the
         ;; test reads the fact and compares the answer to it.
         (expected (number-to-string
                    (plist-get (yeah-json-query--read "spec.json")
                               :schema_version))))
    (should (plist-get version :ok))
    (should (string-match-p (regexp-quote expected)
                            (plist-get version :content)))
    (should (plist-get ids :ok))
    (should (>= (plist-get (plist-get ids :metadata) :total) 400))
    (should (= (plist-get (plist-get ids :metadata) :count) 20))))

(ert-deftest json-query-names-the-claims-that-touch-a-file ()
  (let ((answer (yeah-json-query-tool "spec.json" "claims[]"
                                       "lib/yeah-turn.el" "id")))
    (should (plist-get answer :ok))
    (should (string-match-p "finish-is-the-only-completion-path"
                            (plist-get answer :content)))))

(provide 'test-yeah-json-query)
;;; test-yeah-json-query.el ends here
