;;; test-yeah-handoff-normalizer.el --- one normalizer owns the handoff fields -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-30 (session-2-f9a4a8) succeeded at the
;; handoff tool and died at the journal write: the tool compacted the
;; oversized next step, the writer revalidated the raw arguments of the
;; call, and the run ended with "yeah-events: handoff :next_step exceeds
;; 1024 characters".  The normalizer is the one owner of the fields now:
;; the tool returns what it normalized, the writer writes those fields,
;; and the journal derives its limits from the same table.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-events)
(require 'yeah-handoff)

(defun yeah-handoff-normalizer--pointer-path (pointer)
  "Return the file path the POINTER sentence names."
  (should (string-match "to \\(.*\\) -- read" pointer))
  (match-string 1 pointer))

(ert-deftest yeah-handoff-normalizer-keeps-valid-fields ()
  "Fields within their limits pass unchanged."
  (let ((fields (yeah-handoff--normalize-args
                 "the survey" "write the report" "the map" "none")))
    (should (equal "the survey" (plist-get fields :summary)))
    (should (equal "write the report" (plist-get fields :next_step)))
    (should (equal "the map" (plist-get fields :state)))
    (should (equal "none" (plist-get fields :remaining_risk)))))

(ert-deftest yeah-handoff-normalizer-compacts-an-oversized-state ()
  "An oversized state becomes a pointer to a file the kernel wrote."
  (let* ((directory (make-temp-file "yeah-handoff-dump-" t))
         (yeah-handoff--dump-directory directory)
         (state (make-string 5000 ?s))
         (fields (yeah-handoff--normalize-args
                  "the survey" "write the report" state "none"))
         (pointer (plist-get fields :state))
         (path (yeah-handoff-normalizer--pointer-path pointer)))
    (should (<= (length pointer) yeah-handoff--state-limit))
    (should (file-exists-p path))
    (with-temp-buffer
      (insert-file-contents path)
      (should (equal state (buffer-string))))))

(ert-deftest yeah-handoff-normalizer-refuses-an-oversized-next-step-when-live ()
  "Without the spent budget an oversized next step is a refusal."
  (let ((yeah-handoff--dump-directory (make-temp-file "yeah-handoff-live-" t)))
    (should-error
     (yeah-handoff--normalize-args
      "the survey" (make-string 1100 ?n) "the map" "none")
     :type 'user-error)))

(ert-deftest yeah-handoff-normalizer-compacts-an-oversized-next-step-when-spent ()
  "At the spent budget the next step is compacted and the handoff settles."
  (let* ((directory (make-temp-file "yeah-handoff-spent-" t))
         (yeah-handoff--dump-directory directory)
         (next (make-string 1100 ?n))
         (fields (yeah-handoff--normalize-args
                  "the survey" next "the map" "none" t))
         (pointer (plist-get fields :next_step))
         (path (yeah-handoff-normalizer--pointer-path pointer)))
    (should (<= (length pointer) yeah-handoff--next-step-limit))
    (should (file-exists-p path))
    (with-temp-buffer
      (insert-file-contents path)
      (should (equal next (buffer-string))))))

(ert-deftest yeah-handoff-normalizer-names-every-violation-in-one-error ()
  "Two broken fields produce one error that names both."
  (let ((data (should-error
               (yeah-handoff--normalize-args "" "" "the map" "none")
               :type 'user-error)))
    (should (string-match-p "summary" (error-message-string data)))
    (should (string-match-p "next_step" (error-message-string data)))))

(ert-deftest yeah-handoff-normalizer-events-limits-are-the-canonical-table ()
  "The journal derives its limits from the one table."
  (should (equal yeah-events--handoff-limits yeah-handoff--limits)))

(ert-deftest yeah-handoff-compact-state-pointer-names-the-file-it-wrote ()
  "The pointer names the path of the file, not a second dump path."
  (let* ((directory (make-temp-file "yeah-handoff-pointer-" t))
         (yeah-handoff--dump-directory directory)
         (state (make-string 5000 ?s))
         (result (yeah-handoff--compact-state state))
         (pointer (car result))
         (path (cdr result)))
    (should (string-match-p (regexp-quote path) pointer))
    (should (file-exists-p path))
    (with-temp-buffer
      (insert-file-contents path)
      (should (equal state (buffer-string))))))

(provide 'test-yeah-handoff-normalizer)
;;; test-yeah-handoff-normalizer.el ends here
