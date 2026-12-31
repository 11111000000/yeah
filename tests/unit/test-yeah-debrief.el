;;; test-yeah-debrief.el --- unit tests of the debrief -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Petr Kosov

;; This file is part of Yeah.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'yeah-debrief)

(ert-deftest yeah-debrief-ago-names-the-distance-in-words ()
  "Time is words in the language of the person, not an ISO string."
  (let ((yeah-language 'ru))
    (should (equal "только что"
                   (yeah-debug--format-ago (format-time-string
                                            "%Y-%m-%dT%H:%M:%SZ" nil t))))
    (should (equal "2 минуты назад"
                   (yeah-debug--format-ago
                    (format-time-string "%Y-%m-%dT%H:%M:%SZ"
                                        (time-subtract nil 125)))))
    (should (equal "5 минут назад"
                   (yeah-debug--format-ago
                    (format-time-string "%Y-%m-%dT%H:%M:%SZ"
                                        (time-subtract nil 295)))))
    (should (equal "3 часа назад"
                   (yeah-debug--format-ago
                    (format-time-string "%Y-%m-%dT%H:%M:%SZ"
                                        (time-subtract nil 10800))))))
  (let ((yeah-language 'en))
    (should (equal "just now"
                   (yeah-debug--format-ago (format-time-string
                                            "%Y-%m-%dT%H:%M:%SZ" nil t))))
    (should (equal "2 minutes ago"
                   (yeah-debug--format-ago
                    (format-time-string "%Y-%m-%dT%H:%M:%SZ"
                                        (time-subtract nil 125)))))
    (should (equal "3 hours ago"
                   (yeah-debug--format-ago
                    (format-time-string "%Y-%m-%dT%H:%M:%SZ"
                                        (time-subtract nil 10800)))))))

(ert-deftest yeah-debrief-names-what-it-does-not-know ()
  "An empty evening is named, not skipped."
  (let* ((home (make-temp-file "yeah-debrief-home" t))
         (default-directory (file-name-as-directory home))
         (yeah-data-home home)
         (yeah-debug-directory (expand-file-name "debug" home))
         (yeah-debug--armed nil)
         (yeah-debug--armed-origin nil)
         (yeah-language 'ru)
         (text nil))
    (with-current-buffer (get-buffer-create "*Messages*")
      (let ((inhibit-read-only t))
        (erase-buffer)))
    (setq text (yeah-debrief-text))
    (should (string-match-p "самописец не включался" text))
    (should (string-match-p "журналы не найдены" text))
    (should (string-match-p "событий нет" text))
    (should (string-match-p "пусто" text))
    (should (string-match-p "Что делать" text))))

(ert-deftest yeah-debrief-messages-tail-is-bounded-and-redacted ()
  "The tail of *Messages* is cut and redacted."
  (let ((secret "the-key-abcdefghijklmnopqrstuvwxyz0123456789")
        (filler (make-string 5000 ?x))
        (tail nil))
    (with-current-buffer (get-buffer-create "*Messages*")
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert filler "\nlast line " secret)))
    (unwind-protect
        (progn
          (setq tail (yeah-debrief--messages-tail))
          (should (<= (length tail) yeah-debrief--messages-cap))
          (should (not (string-match-p (regexp-quote secret) tail)))
          (should (string-match-p "\\[redacted\\]" tail)))
      (with-current-buffer "*Messages*"
        (let ((inhibit-read-only t))
          (erase-buffer))))))

(ert-deftest yeah-debrief-warns-of-stale-byte-code ()
  "A source newer than its .elc is named."
  (let ((dir (make-temp-file "yeah-debrief-stale" t))
        (source nil)
        (compiled nil))
    (setq source (expand-file-name "probe.el" dir)
          compiled (expand-file-name "probe.elc" dir))
    (with-temp-file source (insert "1"))
    (with-temp-file compiled (insert "1"))
    (should (not (yeah-debrief--stale-bytecode-p source compiled)))
    (sleep-for 0.01)
    (with-temp-file source (insert "2"))
    (should (yeah-debrief--stale-bytecode-p source compiled))))

(ert-deftest yeah-debrief-copy-writes-the-file-first ()
  "The file exists even when the clipboard is never asked."
  (let* ((home (make-temp-file "yeah-debrief-copy" t))
         (yeah-debrief-file (expand-file-name "report.txt" home))
         (default-directory (file-name-as-directory home))
         (yeah-data-home home)
         (yeah-debug-directory (expand-file-name "debug" home))
         (yeah-debug--armed nil)
         (yeah-debug--armed-origin nil)
         (path (yeah-debrief--write-file "the report")))
    (should (equal path yeah-debrief-file))
    (should (file-exists-p path))
    (should (equal "the report"
                   (with-temp-buffer
                     (insert-file-contents path)
                     (buffer-substring-no-properties
                      (point-min) (point-max)))))))

(ert-deftest yeah-debrief-the-report-is-bounded ()
  "A huge evening cannot freeze the reader of the debrief."
  (let ((text (make-string (* 2 yeah-debrief--human-cap) ?z))
        (yeah-language 'ru))
    (should (<= (length (yeah-debrief--cut text yeah-debrief--human-cap))
                yeah-debrief--human-cap))
    (should (string-match-p "отчёт сокращён"
                            (yeah-debrief--cut text
                                               yeah-debrief--human-cap))))
  (let ((text (make-string (* 2 yeah-debrief--human-cap) ?z))
        (yeah-language 'en))
    (should (string-match-p "report truncated"
                            (yeah-debrief--cut text
                                               yeah-debrief--human-cap)))))

(ert-deftest yeah-debug-the-run-arms-and-disarms-the-recorder ()
  "Nested runs share one arm; the last run turns it off."
  (let ((spool (make-temp-file "yeah-debug-run" t)))
    (let ((yeah-debug-directory spool))
      (unwind-protect
          (progn
            (yeah-debug--arm-for-run)
            (should yeah-debug--armed)
            (should (eq yeah-debug--armed-origin 'run))
            (should (= yeah-debug--run-depth 1))
            (yeah-debug--arm-for-run)
            (should (= yeah-debug--run-depth 2))
            (should (not (yeah-debug--disarm-for-run)))
            (should yeah-debug--armed)
            (should (yeah-debug--disarm-for-run))
            (should (not yeah-debug--armed))
            (should (not yeah-debug--armed-origin)))
        (yeah-debug-record-off)
        (setq yeah-debug--run-depth 0)))))

(ert-deftest yeah-debug-the-run-does-not-eat-the-standing-arm ()
  "A standing arm of the environment survives the runs."
  (let ((spool (make-temp-file "yeah-debug-env" t)))
    (let ((yeah-debug-directory spool))
      (unwind-protect
          (progn
            (setenv "YEAH_DEBUG_RECORD" "1")
            (should (yeah-debug-maybe-arm-from-environment))
            (should (eq yeah-debug--armed-origin 'env))
            (yeah-debug--arm-for-run)
            (should (eq yeah-debug--armed-origin 'env))
            (should (not (yeah-debug--disarm-for-run)))
            (should yeah-debug--armed)
            (should (eq yeah-debug--armed-origin 'env)))
        (ignore-errors (yeah-debug-record-off))
        (setenv "YEAH_DEBUG_RECORD" nil)
        (setq yeah-debug--run-depth 0)))))

(ert-deftest yeah-debug-the-environment-refuses-a-bogus-answer ()
  "An unknown value is refused with the answers the variable takes."
  (let ((spool (make-temp-file "yeah-debug-bogus" t)))
    (let ((yeah-debug-directory spool))
      (unwind-protect
          (progn
            (setenv "YEAH_DEBUG_RECORD" "maybe")
            (should-error (yeah-debug-maybe-arm-from-environment)
                          :type 'user-error))
        (setenv "YEAH_DEBUG_RECORD" nil)
        (ignore-errors (yeah-debug-record-off))))))

(ert-deftest yeah-debrief-the-tool-refuses-a-bogus-detail ()
  "The detail of the tool is human or full, nothing else."
  (should-error (yeah-debrief-tool "bogus") :type 'user-error))

(ert-deftest yeah-debrief-the-full-detail-carries-the-frames ()
  "The full report names its sections; the human one does not."
  (let* ((home (make-temp-file "yeah-debrief-detail" t))
         (default-directory (file-name-as-directory home))
         (yeah-data-home home)
         (yeah-debug-directory (expand-file-name "debug" home))
         (full (yeah-debrief-text "full"))
         (human (yeah-debrief-text)))
    (should (string-match-p "flight recorder" full))
    (should (string-match-p "main-thread stalls" full))
    (should (not (string-match-p "flight recorder ==" human)))))

(ert-deftest yeah-debrief-text-names-both-details ()
  "The description of debrief_text names both values of detail, so the
model knows \"human\" is a value and not only the word of an error text."
  (let ((description (plist-get (car (yeah-debrief-tools)) :description)))
    (should (string-match-p "human" description))
    (should (string-match-p "full" description))))

;;; test-yeah-debrief.el ends here
