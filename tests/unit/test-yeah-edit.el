;;; test-yeah-edit.el --- ERT tests for yeah-edit -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;; Guarded edit and explicit write tests through the in-process registry.

;;; Code:

(require 'ert)
(require 'yeah-edit)
(require 'yeah-files)
(require 'yeah-tools)
(require 'yeah-version)

(defmacro yeah-edit-test--with-tools (&rest body)
  "Register the edit tools around BODY and restore the test registry."
  (declare (indent 0) (debug t))
  `(unwind-protect
       (progn
         (yeah-tools-reset-for-test)
         (yeah-tools-unregister "edit")
         (yeah-tools-unregister "write")
         (dolist (spec (yeah-edit-tools))
           (yeah-tools-register spec))
         ,@body)
     (yeah-tools-reset-for-test)))

(defun yeah-edit-test--cleanup (path)
  "Delete PATH and kill its visiting buffer without saving."
  (let ((buffer (find-buffer-visiting path)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (set-buffer-modified-p nil))
      (kill-buffer buffer)))
  (when (file-exists-p path)
    (delete-file path)))

(defun yeah-edit-test--file-contents (path)
  "Return PATH decoded as UTF-8."
  (with-temp-buffer
    (let ((coding-system-for-read 'utf-8))
      (insert-file-contents path))
    (buffer-string)))

(ert-deftest yeah-edit-unique-edit-updates-buffer-and-saves ()
  "A unique match is replaced in memory and the file is saved."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-unique-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "alpha beta gamma"))
            (let* ((buffer (find-file-noselect path))
                   (old-tick (with-current-buffer buffer
                               (buffer-chars-modified-tick)))
                   (undo-before (yeah-undo-list-size buffer))
                   (result (yeah-tools-call
                            "edit" (list path "beta" "omega" old-tick)))
                   (metadata (plist-get result :metadata)))
              (should (yeah-result-success-p result))
              (should (= 1 (plist-get metadata :changed)))
              (should (equal (expand-file-name path)
                             (plist-get metadata :path)))
              (should (> (plist-get metadata :tick) old-tick))
              (should (eq t (plist-get metadata :saved)))
              (should-not (plist-get metadata :modified))
              (should (equal "alpha omega gamma"
                             (with-current-buffer buffer (buffer-string))))
              (should (> (yeah-undo-list-size buffer) undo-before))
              (should (equal "alpha omega gamma"
                             (yeah-edit-test--file-contents path)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-stale-tick-refuses-without-mutation ()
  "A stale tick returns an error without changing text or undo history."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-stale-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "before after"))
            (let* ((buffer (find-file-noselect path))
                   (stale-tick (with-current-buffer buffer
                                 (buffer-chars-modified-tick))))
              (with-current-buffer buffer
                (goto-char (point-max))
                (insert " user"))
              (let ((expected "before after user")
                    (expected-tick (with-current-buffer buffer
                                     (buffer-chars-modified-tick)))
                    (undo-before (yeah-undo-list-size buffer)))
                (let ((result (yeah-tools-call
                               "edit"
                               (list path "before" "changed" stale-tick))))
                  (should-not (yeah-result-success-p result))
                  (should (string-match-p "stale tick"
                                          (plist-get result :error)))
                  (should (= expected-tick
                             (plist-get (plist-get result :metadata) :tick)))
                  (should (equal expected
                                 (with-current-buffer buffer (buffer-string))))
                  (should (= expected-tick
                             (with-current-buffer buffer
                               (buffer-chars-modified-tick))))
                  (should (= undo-before (yeah-undo-list-size buffer)))
                  (should (equal "before after"
                                 (yeah-edit-test--file-contents path)))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-guessed-tick-does-not-refuse-an-unchanged-file ()
  "An edit of a file that no buffer visits is not refused for a guessed tick."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-guessed-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "before after"))
            ;; Nobody has the file open, so the model had no tick to read.
            ;; The tick of a fresh buffer of Emacs is never zero, so a tick
            ;; of zero is a guess and not the tick of any buffer.
            (should-not (find-buffer-visiting path))
            (let ((result (yeah-tools-call
                           "edit" (list path "before" "changed" 0))))
              (should (yeah-result-success-p result))
              (should (equal "changed after"
                             (yeah-edit-test--file-contents path)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-nonunique-old-str-is-refused ()
  "Without replace_all, more than one exact match is refused."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-nonunique-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "same and same"))
            (let* ((buffer (find-file-noselect path))
                   (tick (with-current-buffer buffer
                           (buffer-chars-modified-tick)))
                   (undo-before (yeah-undo-list-size buffer))
                   (result (yeah-tools-call
                            "edit" (list path "same" "different" tick))))
              (should-not (yeah-result-success-p result))
              (should (string-match-p "exactly once"
                                      (plist-get result :error)))
              (should (equal "same and same"
                             (with-current-buffer buffer (buffer-string))))
              (should (= tick (with-current-buffer buffer
                                (buffer-chars-modified-tick))))
              (should (= undo-before (yeah-undo-list-size buffer)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-no-op-has-no-undo-history ()
  "Replacing text with itself succeeds without a tick or undo change."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-noop-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "alpha beta"))
            (let* ((buffer (find-file-noselect path))
                   (tick (with-current-buffer buffer
                           (buffer-chars-modified-tick)))
                   (undo-before (yeah-undo-list-size buffer))
                   (result (yeah-tools-call
                            "edit" (list path "alpha" "alpha" tick)))
                   (metadata (plist-get result :metadata)))
              (should (yeah-result-success-p result))
              (should (= 0 (plist-get metadata :changed)))
              (should (= tick (plist-get metadata :tick)))
              (should-not (plist-get metadata :modified))
              (should (= undo-before (yeah-undo-list-size buffer)))
              (should (equal "alpha beta"
                             (with-current-buffer buffer (buffer-string))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-replace-all-is-one-undo-step ()
  "replace_all changes every match bottom-up in one logical edit."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-all-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "one two one three one"))
            (let* ((buffer (find-file-noselect path))
                   (tick (with-current-buffer buffer
                           (buffer-chars-modified-tick)))
                   (result (yeah-tools-call
                            "edit" (list path "one" "1" tick t)))
                   (metadata (plist-get result :metadata)))
              (should (yeah-result-success-p result))
              (should (= 3 (plist-get metadata :changed)))
              (should (equal "1 two 1 three 1"
                             (with-current-buffer buffer (buffer-string))))
              (with-current-buffer buffer
                (undo)
                (should (equal "one two one three one" (buffer-string))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-write-refuses-overwrite-by-default ()
  "Write preserves an existing file unless overwrite is explicitly true."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-write-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "original"))
            (let ((refused (yeah-tools-call "write" (list path "replacement"))))
              (should-not (yeah-result-success-p refused))
              (should (string-match-p "file exists"
                                      (plist-get refused :error)))
              (should (equal "original"
                             (yeah-edit-test--file-contents path))))
            (let* ((content "replacement λ\n")
                   (written (yeah-tools-call
                             "write" (list path content t)))
                   (metadata (plist-get written :metadata)))
              (should (yeah-result-success-p written))
              (should (equal content (yeah-edit-test--file-contents path)))
              (should (eq t (plist-get metadata :overwritten)))
              (should (= (length (encode-coding-string content 'utf-8))
                         (plist-get metadata :bytes)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-write-creates-new-utf8-file ()
  "Write creates a missing file without requiring overwrite."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-create-" nil ".txt")))
      (delete-file path)
      (unwind-protect
          (let ((result (yeah-tools-call "write" (list path "new λ\n"))))
            (should (yeah-result-success-p result))
            (should (file-exists-p path))
            (should (equal "new λ\n" (yeah-edit-test--file-contents path)))
            (should-not (plist-get (plist-get result :metadata) :overwritten)))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-stale-version-is-refused ()
  "An edit that presents the version of an earlier read is refused when the
file changed after that read, and the file keeps the text it has now."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-stale-version-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "alpha beta"))
            (let* ((version (plist-get (plist-get (yeah-files--read path)
                                                 :metadata)
                                       :version)))
              (should (stringp version))
              ;; The file changes under the model after the read.
              (with-temp-file path (insert "gamma delta"))
              (let ((refused (yeah-tools-call
                              "edit" (list path "gamma" "omega" nil nil version))))
                (should-not (yeah-result-success-p refused))
                (should (string-match-p "stale version"
                                        (plist-get refused :error)))
                (should (equal "gamma delta"
                               (yeah-edit-test--file-contents path))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-current-version-is-accepted ()
  "An edit that presents the version of the read it follows is applied, and
the result carries the version of the file it left behind."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-version-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "alpha beta"))
            (let* ((version (plist-get (plist-get (yeah-files--read path)
                                                 :metadata)
                                       :version))
                   (result (yeah-tools-call
                            "edit" (list path "beta" "omega" nil nil version))))
              (should (yeah-result-success-p result))
              (should (equal "alpha omega"
                             (yeah-edit-test--file-contents path)))
              (should (equal (yeah-version-file path)
                             (plist-get (plist-get result :metadata) :version)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-version-is-refused-when-the-file-has-unsaved-changes ()
  "An edit that presents a version is refused when Emacs holds unsaved changes
of the file, because a read of the file cannot show them."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-unsaved-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "alpha beta"))
            (let* ((version (plist-get (plist-get (yeah-files--read path)
                                                 :metadata)
                                       :version))
                   (buffer (find-file-noselect path)))
              (with-current-buffer buffer
                (goto-char (point-max))
                (insert " gamma"))
              (let ((refused (yeah-tools-call
                              "edit" (list path "beta" "omega" nil nil version))))
                (should-not (yeah-result-success-p refused))
                (should (string-match-p "unsaved changes"
                                        (plist-get refused :error)))
                (should (equal "alpha beta gamma"
                               (with-current-buffer buffer (buffer-string)))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-reports-what-landed-on-the-disk ()
  "The result of an edit says that the file on disk holds the text of the
edit: the text of the edit is compared with the file on disk and not with
the buffer of the edit."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-disk-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "alpha beta"))
            (let* ((result (yeah-tools-call "edit" (list path "beta" "omega")))
                   (metadata (plist-get result :metadata))
                   (text (yeah-result-model-text result)))
              (should (yeah-result-success-p result))
              (should (eq t (plist-get metadata :landed)))
              (should (string-match-p "holds the text of the edit" text))
              (should (equal "alpha omega"
                             (yeah-edit-test--file-contents path)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-reports-a-file-on-disk-that-does-not-hold-the-edit ()
  "An edit whose file was written by something else after the save says
that the file on disk does not hold the text of the edit."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-race-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "alpha beta"))
            ;; Something else writes the file right after the save of the
            ;; edit: the file on disk holds another text, and the result
            ;; has to say so.
            (let ((after-save-hook
                   (list (lambda ()
                           (when (equal buffer-file-name path)
                             (with-temp-file path
                               (insert "someone else")))))))
              (let* ((result (yeah-tools-call "edit" (list path "beta" "omega")))
                     (metadata (plist-get result :metadata))
                     (text (yeah-result-model-text result)))
                (should (yeah-result-success-p result))
                (should-not (plist-get metadata :landed))
                (should (string-match-p "does not hold the text of the edit" text))
                (should (equal "someone else"
                               (yeah-edit-test--file-contents path))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-verifies-the-file-on-disk-and-not-the-buffer-of-the-edit ()
  "The verification of an edit describes the file on disk: the file on disk
holds readable Elisp.  Wave i162: an edit of Elisp lands only balanced --
an edit that would leave the file unbalanced is refused at the boundary --
and the verification still reads the file on disk, even when someone else
wrote it after the save."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-verify-disk-" nil ".el")))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "(defun add (a b)\n  (+ a b))\n"))
            ;; The edit lands balanced, and something else writes the file
            ;; right after the save: the file on disk holds other readable
            ;; Elisp, and the verification describes that file, not the
            ;; text the edit produced.
            (let ((after-save-hook
                   (list (lambda ()
                           (when (equal buffer-file-name path)
                             (with-temp-file path
                               (insert "(defun add (a b)\n  (+ a b 2))\n")))))))
              (let* ((result (yeah-tools-call
                              "edit" (list path "  (+ a b))\n" "  (+ a b 1))\n")))
                     (metadata (plist-get result :metadata))
                     (text (yeah-result-model-text result)))
                (should (yeah-result-success-p result))
                (should-not (plist-get metadata :landed))
                (should (string-match-p "does not hold the text of the edit" text))
                (should (string-match-p "readable Elisp" text))
                )))))))

(ert-deftest yeah-edit-compares-the-file-on-disk-and-not-the-buffer ()
  "An edit of a file that is not UTF-8 says that the file holds the text of
the edit: the bytes of the file are read the way they were written, and a
file that holds the text is not called a file that does not."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-latin1-" nil ".txt")))
      (unwind-protect
          (progn
            ;; The file holds the bytes of another coding system, and the
            ;; harness reads every file as UTF-8.
            (let ((coding-system-for-write 'latin-1))
              (with-temp-file path
                (insert "café sum\n")))
            (should-not (equal "café sum\n"
                               (yeah-edit-test--file-contents path)))
            (let* ((result (yeah-tools-call "edit" (list path "sum" "total")))
                   (metadata (plist-get result :metadata))
                   (text (yeah-result-model-text result)))
              (should (yeah-result-success-p result))
              (should (eq t (plist-get metadata :landed)))
              (should (string-match-p "holds the text of the edit" text))
              (should (string-match-p "latin" text))
              ;; The file on disk holds the text of the edit, in the coding
              ;; of the file.
              (should (equal "café total\n"
                             (with-temp-buffer
                               (let ((coding-system-for-read 'latin-1))
                                 (insert-file-contents path))
                               (buffer-string))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-says-that-the-file-was-not-written-when-the-save-is-off ()
  "With the save turned off the result says that the edit is in the buffer
and that the file on disk was not written."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-nosave-" nil ".txt"))
          (yeah-edit-save-after-edit nil))
      (unwind-protect
          (progn
            (with-temp-file path
              (insert "alpha beta"))
            (let* ((result (yeah-tools-call "edit" (list path "beta" "omega")))
                   (metadata (plist-get result :metadata))
                   (text (yeah-result-model-text result)))
              (should (yeah-result-success-p result))
              (should-not (plist-get metadata :saved))
              (should-not (plist-get metadata :landed))
              (should (string-match-p "the file on disk was not written" text))
              (should (equal "alpha beta"
                             (yeah-edit-test--file-contents path)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-write-returns-the-version-it-wrote ()
  "A successful write answers with the version of the file it wrote, so a
second overwrite by the same author lands without a stale refusal."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-write-version-" nil ".txt")))
      (delete-file path)
      (unwind-protect
          (let* ((first (yeah-tools-call "write" (list path "first\n")))
                 (version (plist-get (plist-get first :metadata) :version)))
            (should (yeah-result-success-p first))
            (should (stringp version))
            (should (> (length version) 0))
            (should (equal (yeah-version-file path) version))
            ;; The model-facing text carries the token by itself; a
            ;; result that hides it is the defect of 2026-12-31 (D5):
            ;; the only token the model held came from a stale refusal.
            (should (string-match-p "\\[version: "
                                    (yeah-result-model-text first)))
            ;; The token the write reported is the token the next write
            ;; presents -- the second overwrite must land.
            (let ((second (yeah-tools-call
                           "write" (list path "second\n" t version))))
              (should (yeah-result-success-p second))
              (should (equal "second\n"
                             (yeah-edit-test--file-contents path)))
              (should (string-match-p "\\[version: "
                                      (yeah-result-model-text second)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-stale-version-retry-lands-without-a-read ()
  "The stale version refusal carries the version and tick of the file now,
and an edit that re-presents that version as retry_version lands against the
file as it is now, without a fresh read."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-retry-version-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "alpha beta"))
            (let* ((version (plist-get (plist-get (yeah-files--read path)
                                                 :metadata)
                                       :version)))
              (should (stringp version))
              ;; The file changes under the model after the read.
              (with-temp-file path (insert "gamma delta"))
              (let ((refused (yeah-tools-call
                              "edit" (list path "gamma" "omega" nil nil version))))
                (should-not (yeah-result-success-p refused))
                (let ((metadata (plist-get refused :metadata)))
                  ;; The refusal hands the state the retry needs.
                  (should (equal (yeah-version-file path)
                                 (plist-get metadata :version)))
                  (should (integerp (plist-get metadata :tick))))
                ;; The retry: the version the refusal returned, and no
                ;; fresh read.
                (let* ((retry-version
                        (plist-get (plist-get refused :metadata) :version))
                       (result (yeah-tools-call
                                "edit" (list path "gamma" "omega" nil nil
                                             version retry-version))))
                  (should (yeah-result-success-p result))
                  (should (eq t (plist-get (plist-get result :metadata)
                                           :retry)))
                  (should (equal "omega delta"
                                 (yeah-edit-test--file-contents path)))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-stale-tick-retry-lands-without-a-read ()
  "The stale tick refusal carries the version and tick of the file now, and
an edit that re-presents that version as retry_version lands despite the tick
the buffer has left behind."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-retry-tick-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "first word"))
            (let* ((buffer (find-file-noselect path))
                   (stale-tick (with-current-buffer buffer
                                 (buffer-chars-modified-tick))))
              ;; One successful edit moves the tick of the buffer.
              (let ((first (yeah-tools-call "edit" (list path "first" "second"))))
                (should (yeah-result-success-p first)))
              ;; The tick before that edit is stale now.
              (let ((refused (yeah-tools-call
                              "edit" (list path "second" "third" stale-tick))))
                (should-not (yeah-result-success-p refused))
                (should (string-match-p "stale tick"
                                        (plist-get refused :error)))
                (let ((metadata (plist-get refused :metadata)))
                  ;; The refusal carries the tick of the file now, not
                  ;; the stale tick the model presented.
                  (should (and (integerp (plist-get metadata :tick))
                               (/= stale-tick (plist-get metadata :tick))))
                  (should (equal (yeah-version-file path)
                                 (plist-get metadata :version))))
                ;; The retry presents the version the refusal returned; the
                ;; stale tick itself is not held against it.
                (let* ((retry-version
                        (plist-get (plist-get refused :metadata) :version))
                       (result (yeah-tools-call
                                "edit" (list path "second" "third" stale-tick
                                             nil nil retry-version))))
                  (should (yeah-result-success-p result))
                  (should (eq t (plist-get (plist-get result :metadata)
                                           :retry)))
                  (should (equal "third word"
                                 (yeah-edit-test--file-contents path)))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-second-stale-failure-is-refused ()
  "A retry_version that is not the version of the file now is a second stale
failure: the retry is spent, and the file keeps the text it has now."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-retry-spent-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "alpha beta"))
            (let* ((version (plist-get (plist-get (yeah-files--read path)
                                                 :metadata)
                                       :version)))
              (with-temp-file path (insert "gamma delta"))
              (let ((refused (yeah-tools-call
                              "edit" (list path "gamma" "omega" nil nil version))))
                (should-not (yeah-result-success-p refused))
                ;; The retry presents a version the file has left behind.
                (let ((spent (yeah-tools-call
                              "edit" (list path "gamma" "omega" nil nil
                                           version "wrong-token"))))
                  (should-not (yeah-result-success-p spent))
                  (should (string-match-p "the retry is spent"
                                          (plist-get spent :error)))
                  (should (equal (yeah-version-file path)
                                 (plist-get (plist-get spent :metadata)
                                            :version))))
                (should (equal "gamma delta"
                               (yeah-edit-test--file-contents path))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-batch-applies-all-pairs-in-order ()
  "The pairs of a batch apply in order against one read, and the success
carries a diff of the whole change in the text the model reads."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-batch-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "one two three"))
            (let* ((version (yeah-version-file path))
                   (result (yeah-tools-call
                            "edit"
                            (list path nil nil nil nil nil nil
                                  (list (list "two" "TWO")
                                        (list "TWO" "deux")
                                        (list "deux" "2")))))
                   (metadata (plist-get result :metadata)))
              (should (yeah-result-success-p result))
              (should (= 3 (plist-get metadata :changed)))
              ;; Pair 2 matches what pair 1 left and pair 3 what pair 2
              ;; left: the pairs ran in order, not against the text the
              ;; read saw.
              (should (equal "one 2 three"
                             (yeah-edit-test--file-contents path)))
              ;; The success carries :version and :tick as today: the
              ;; version of the file now, after the save.
              (should (stringp (plist-get metadata :version)))
              (should-not (equal version (plist-get metadata :version)))
              (should (integerp (plist-get metadata :tick)))
              (should (eq t (plist-get metadata :saved)))
              (should (string-match-p "@@ -1" (plist-get result :content)))
              (should (string-match-p "^-one two three"
                                      (plist-get result :content)))
              (should (string-match-p "^+one 2 three"
                                      (plist-get result :content)))
              ;; The diff is the batch's: a singular edit carries none.
              (let ((single (yeah-tools-call "edit" (list path "2" "deux"))))
                (should (yeah-result-success-p single))
                (should-not (string-match-p "@@ -"
                                            (plist-get single :content))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-failing-batch-pair-refuses-the-whole-batch ()
  "A pair that does not match refuses the whole batch: nothing is applied,
the refusal names the failing pair and carries the version and tick of
the file now."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-batch-miss-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "one two three"))
            (let ((result (yeah-tools-call
                           "edit"
                           (list path nil nil nil nil nil nil
                                 (list (list "two" "TWO")
                                       (list "absent" "ghost"))))))
              (should-not (yeah-result-success-p result))
              (should (string-match-p "batch pair 2 of 2"
                                      (plist-get result :error)))
              (should (string-match-p "the whole batch was refused"
                                      (plist-get result :error)))
              (let ((metadata (plist-get result :metadata)))
                (should (= 2 (plist-get metadata :pair)))
                (should (= 2 (plist-get metadata :pairs)))
                (should (integerp (plist-get metadata :tick)))
                (should (equal (yeah-version-file path)
                               (plist-get metadata :version))))
              ;; The first pair did not land either: the batch refused
              ;; whole.
              (should (equal "one two three"
                             (yeah-edit-test--file-contents path)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-stale-batch-retry-applies-the-whole-batch ()
  "A stale version refusal of a batch carries the version and tick of the
file now, a retry that re-presents that version applies the whole batch
against the file as it is now, and a second stale failure is refused."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-batch-retry-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "alpha beta"))
            (let ((stale (yeah-version-file path)))
              (with-temp-file path (insert "gamma delta"))
              (let ((refused (yeah-tools-call
                              "edit"
                              (list path nil nil nil nil stale nil
                                    (list (list "gamma" "gamma2")
                                          (list "delta" "delta2"))))))
                (should-not (yeah-result-success-p refused))
                (should (string-match-p "stale version"
                                        (plist-get refused :error)))
                (let ((metadata (plist-get refused :metadata)))
                  (should (equal (yeah-version-file path)
                                 (plist-get metadata :version)))
                  (should (integerp (plist-get metadata :tick))))
                (let ((retried (yeah-tools-call
                                "edit"
                                (list path nil nil nil nil nil
                                      (plist-get (plist-get refused :metadata)
                                                 :version)
                                      (list (list "gamma" "gamma2")
                                            (list "delta" "delta2"))))))
                  (should (yeah-result-success-p retried))
                  (should (eq t (plist-get (plist-get retried :metadata)
                                           :retry)))
                  (should (equal "gamma2 delta2"
                                 (yeah-edit-test--file-contents path))))
                (let ((spent (yeah-tools-call
                              "edit"
                              (list path nil nil nil nil nil "wrong-token"
                                    (list (list "gamma2" "gamma3"))))))
                  (should-not (yeah-result-success-p spent))
                  (should (string-match-p "the retry is spent"
                                          (plist-get spent :error)))
                  (should (equal "gamma2 delta2"
                                 (yeah-edit-test--file-contents path)))))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-an-empty-edits-array-is-refused-by-name ()
  "An empty edits array is an input error that names the emptiness, and
the file keeps its text."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-batch-empty-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "one two"))
            (let ((refused (yeah-edit--edit path nil nil nil nil nil nil [])))
              (should-not (yeah-result-success-p refused))
              (should (string-match-p
                       "nonempty array of \\[old_str, new_str\\] pairs"
                       (plist-get refused :error))))
            (should (equal "one two" (yeah-edit-test--file-contents path))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-the-batch-and-singular-forms-are-exclusive ()
  "A call that names edits and old_str is refused by name."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-batch-both-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "one two"))
            (let ((refused (yeah-tools-call
                            "edit"
                            (list path "two" "deux" nil nil nil nil
                                  (list (list "one" "1"))))))
              (should-not (yeah-result-success-p refused))
              (should (string-match-p "not both"
                                      (plist-get refused :error))))
            (should (equal "one two" (yeah-edit-test--file-contents path))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-a-batch-that-unbalances-elisp-refuses-whole ()
  "A batch whose pairs would leave an Elisp file unbalanced is refused
with the place of the defect, and nothing reaches the disk."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-batch-elisp-" nil ".el")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "(progn (message \"hi\"))\n"))
            (let ((refused (yeah-tools-call
                            "edit"
                            (list path nil nil nil nil nil nil
                                  (list (list "(message \"hi\")"
                                              "(message \"hi\""))))))
              (should-not (yeah-result-success-p refused))
              (should (string-match-p "does not read as balanced Elisp"
                                      (plist-get refused :error)))
              (should (integerp (plist-get (plist-get refused :metadata)
                                           :line)))
              (should (equal "(progn (message \"hi\"))\n"
                             (yeah-edit-test--file-contents path)))))
        (yeah-edit-test--cleanup path)))))

(ert-deftest yeah-edit-batch-pairs-honor-the-singular-match-rule ()
  "Each pair keeps the singular rule: a pair that matches twice without
replace_all refuses by its index, and replace_all permits every
occurrence of that pair alone."
  (yeah-edit-test--with-tools
    (let ((path (make-temp-file "yeah-edit-batch-multi-" nil ".txt")))
      (unwind-protect
          (progn
            (with-temp-file path (insert "aa bb aa"))
            (let ((refused (yeah-tools-call
                            "edit"
                            (list path nil nil nil nil nil nil
                                  (list (list "aa" "cc"))))))
              (should-not (yeah-result-success-p refused))
              (should (string-match-p "batch pair 1 of 1"
                                      (plist-get refused :error)))
              (should (string-match-p "exactly once"
                                      (plist-get refused :error)))
              (should (equal "aa bb aa"
                             (yeah-edit-test--file-contents path))))
            (let ((result (yeah-tools-call
                           "edit"
                           (list path nil nil nil t nil nil
                                 (list (list "aa" "cc"))))))
              (should (yeah-result-success-p result))
              (should (= 2 (plist-get (plist-get result :metadata)
                                      :changed)))
              (should (equal "cc bb cc"
                             (yeah-edit-test--file-contents path)))))
        (yeah-edit-test--cleanup path)))))

(provide 'test-yeah-edit)
;;; test-yeah-edit.el ends here
