;;; test-yeah-debug.el --- unit tests of the flight recorder -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'yeah-debug)

(ert-deftest yeah-debug-redact-replaces-secret-shaped-runs ()
  "A run shaped like a key is redacted; a short name survives."
  (should (equal "the key is [redacted] and nothing"
                 (yeah-debug--redact
                  "the key is sk-SECRET0123456789abcdef0123456789 and nothing")))
  (should (equal "the-ordinary-value"
                 (yeah-debug--redact "the-ordinary-value"))))

(ert-deftest yeah-debug-format-value-is-bounded-and-redacted ()
  "The printed value is capped and redacted before it is a trace."
  (let* ((long (make-string 2000 ?x))
         (text (yeah-debug--format-value
                (concat "sk-SECRET" long))))
    (should (<= (length text) (+ yeah-debug--data-cap 10)))
    (should (string-match-p (regexp-quote "[redacted]") text))
    (should-not (string-match-p "SECRET" text))))

(ert-deftest yeah-debug-record-on-and-off-own-the-hook ()
  "Arming installs the recorder; disarming restores what was there."
  (let ((signal-hook-function :the-previous-hook))
    ;; The value of `signal-hook-function' is read outside `should':
    ;; the ERT of Emacs 29 binds its own signal hook around a `should'
    ;; form, and reading the variable inside the form would read the
    ;; hook of ERT instead of the hook of the recorder.
    (unwind-protect
        (progn
          (yeah-debug-record-on)
          (let ((hook signal-hook-function)
                (armed yeah-debug--armed))
            (should (eq hook #'yeah-debug--on-signal))
            (should armed))
          (yeah-debug-record-off)
          (let ((hook signal-hook-function)
                (armed yeah-debug--armed))
            (should (eq hook :the-previous-hook))
            (should-not armed)
            (should (null yeah-debug--previous-hook))))
      ;; A failed `should' unwinds the test here: the recorder never
      ;; leaks its armed state into the test that runs after it.
      (yeah-debug-record-off))))

(ert-deftest yeah-debug-traces-parse-the-spool ()
  "A signal in a bound directory leaves a trace the parser reads."
  (let ((spool (make-temp-file "yeah-debug-unit" t)))
    (unwind-protect
        (let ((yeah-debug-directory spool))
          (yeah-debug-record-on)
          (condition-case nil
              (signal 'user-error (list "the unit error"))
            (user-error nil))
          (condition-case nil
              (signal 'user-error (list "the unit error"))
            (user-error nil))
          (yeah-debug-record-off)
          (let ((traces (yeah-debug-traces)))
            (should (= 1 (length traces)))
            (let ((trace (car traces)))
              (should (eq (plist-get trace :symbol) 'user-error))
              (should (= (plist-get trace :count) 2))
              (should (string-match-p "the unit error"
                                      (plist-get trace :data)))
              (should (string-match-p "signal"
                                      (plist-get trace :frames))))))
      (progn
        (yeah-debug-record-off)
        (ignore-errors (delete-directory spool t))))))

(ert-deftest yeah-debug-dump-writes-one-report ()
  "The dump writes one file that carries the header and the trace."
  (let ((spool (make-temp-file "yeah-debug-dump" t))
        (reports (make-temp-file "yeah-debug-dump-out" t))
        (report nil))
    (unwind-protect
        (progn
          (let ((yeah-debug-directory spool))
            (yeah-debug-record-on)
            (condition-case nil
                (signal 'error (list "the dump error"))
              (error nil))
            (yeah-debug-record-off)
            (setq report (yeah-debug-dump-traces reports)))
          (let ((text (yeah-debug--read-file report)))
            (should (string-match-p "Yeah flight recorder" text))
            (should (string-match-p "traces: 1" text))
            (should (string-match-p "the dump error" text))))
      (progn
        (yeah-debug-record-off)
        (ignore-errors (delete-directory spool t))
        (ignore-errors (delete-directory reports t))))))

(ert-deftest yeah-debug-traces-text-carries-the-report ()
  "The text road and the file road carry the same report."
  (let ((spool (make-temp-file "yeah-debug-text" t))
        (reports (make-temp-file "yeah-debug-text-out" t))
        (report nil)
        (text nil))
    (unwind-protect
        (progn
          (let ((yeah-debug-directory spool))
            (yeah-debug-record-on)
            (condition-case nil
                (signal 'error (list "the text road error"))
              (error nil))
            (yeah-debug-record-off)
            (setq text (yeah-debug-traces-text)
                  report (yeah-debug-dump-traces reports)))
          (let ((file-text (with-temp-buffer
                             (insert-file-contents report)
                             (buffer-substring-no-properties
                              (point-min) (point-max)))))
            (should (equal file-text text))
            (should (string-match-p "the text road error" text))
            (should (string-match-p "Yeah flight recorder" text))))
      (progn
        (yeah-debug-record-off)
        (ignore-errors (delete-directory spool t))
        (ignore-errors (delete-directory reports t))))))

(ert-deftest yeah-debug-recorder-tool-answers-the-run ()
  "The tool arms, answers the status and disarms the recorder."
  (let ((spool (make-temp-file "yeah-debug-tool" t)))
    (unwind-protect
        (let ((yeah-debug-directory spool))
          (let ((arm (yeah-debug-recorder-tool "arm")))
            (should (plist-get arm :ok))
            (should yeah-debug--armed))
          (condition-case nil
              (signal 'error (list "the tool unit error"))
            (error nil))
          (let ((status (yeah-debug-recorder-tool "status")))
            (should (plist-get status :ok))
            (should (string-match-p "armed" (plist-get status :content)))
            (should (string-match-p "1 trace" (plist-get status :content))))
          (let ((traces (yeah-debug-traces-tool)))
            (should (plist-get traces :ok))
            (should (string-match-p "the tool unit error"
                                    (plist-get traces :content))))
          (let ((off (yeah-debug-recorder-tool "off")))
            (should (plist-get off :ok))
            (should-not yeah-debug--armed))
          (should-error (yeah-debug-recorder-tool "bogus")))
      (progn
        (yeah-debug-record-off)
        (ignore-errors (delete-directory spool t))))))

(ert-deftest yeah-debug-tools-have-the-documented-shape ()
  "The debug tools carry their names, risks and handlers."
  (let* ((specs (yeah-debug-tools))
         (names (mapcar (lambda (spec) (plist-get spec :name)) specs)))
    (should (equal '("debug_recorder" "debug_traces") names))
    (dolist (spec specs)
      (should (stringp (plist-get spec :description)))
      (should (member (plist-get spec :risk) '("session" "read")))
      (should (functionp (plist-get spec :handler))))))

(provide 'test-yeah-debug)
;;; test-yeah-debug.el ends here
