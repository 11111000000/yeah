;;; test-yeah-grants-ui.el --- ERT tests for yeah-grants-ui -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Commentary:

;; The ledger of the standing grants is a visitor of the road of the
;; question, and its rows are pressed things: a phone has no keyboard,
;; and the first version drew plain lines there that only a keyboard
;; could walk.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'yeah-approval-ui)
(require 'yeah-grants-ui)
(require 'yeah-perm)

(defun yeah-grants-ui-test--temp-directory (name)
  "Return a fresh temporary directory named NAME."
  (make-temp-file name t))

(defmacro yeah-grants-ui-test--with-grants (var &rest body)
  "Run BODY with two grants standing, VAR bound to the directory of the user.
The grant of the file of the user and the grant of the file of the
project stand for one action and one resource: two grants, two rows.
The rules are reset before and after, so a rule never reaches the
machine of the person who runs the tests."
  (declare (indent 1))
  `(let* ((,var (yeah-grants-ui-test--temp-directory "yeah-grants-home"))
          (project (yeah-grants-ui-test--temp-directory "yeah-grants-project"))
          (yeah-perm-config-home ,var))
     (unwind-protect
         (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                    (lambda () (expand-file-name ".yeah/rules.json" project))))
           (yeah-perm-rules-reset-for-test)
           (yeah-perm-rule-store
            (yeah-perm-rule-make "bash" "shell" 'allow :global))
           (yeah-perm-rule-store
            (yeah-perm-rule-make "bash" "shell" 'allow :project))
           (yeah-perm-grants-invalidate)
           ,@body)
       (yeah-perm-rules-reset-for-test))))

(ert-deftest yeah-grants-ui-is-a-visitor-with-rows-of-one-grant ()
  "The ledger opens in a bottom window of its own, the main window is
not touched, and every grant stands as one pressed row: the action,
the resource and the carrier that holds it."
  (yeah-grants-ui-test--with-grants home
    (unwind-protect
        (let ((main (yeah-layout--main-window))
              (buffer (yeah-grants-ui-open))
              (window (yeah-layout-question-window)))
          ;; a visitor: a bottom window of its own, the layout untouched
          (should (window-live-p window))
          (should (eq (window-buffer window) buffer))
          (should (eq (window-parameter window 'window-side) 'bottom))
          (should-not (eq (window-buffer main) buffer))
          (with-current-buffer buffer
            (let ((text (buffer-string)))
              ;; two grants, two rows: one per carrier
              (should (string-match "bash  ·  shell  ·  global" text))
              (should (string-match "bash  ·  shell  ·  project" text))
              (dolist (origin '("global" "project"))
                (goto-char (point-min))
                (re-search-forward (format "shell  ·  %s" origin))
                ;; the row is a pressed thing, and it names one grant
                (should (eq (get-text-property (point) 'face)
                            'yeah-faces-press))
                (let ((grant (get-text-property (point) 'yeah-grant)))
                  (should (equal (plist-get grant :origin) origin))
                  (should (equal (plist-get (plist-get grant :rule) :action)
                                 "bash")))))))
      (yeah-layout-hide-question)
      (when (get-buffer yeah-grants-ui-buffer)
        (kill-buffer yeah-grants-ui-buffer)))))

(ert-deftest yeah-grants-ui-a-tap-takes-back-the-one-grant-of-its-row ()
  "A tap on a row takes back the grant of that row and no other: the
same action in another carrier stands.  The first version took the
rules of one action out of every carrier at once."
  (yeah-grants-ui-test--with-grants home
    (unwind-protect
        (progn
          (yeah-grants-ui-open)
          (with-current-buffer yeah-grants-ui-buffer
            (goto-char (point-min))
            (re-search-forward "shell  ·  project")
            ;; the event of a tap names its place; the finger does not
            ;; move point
            (let ((last-input-event
                   (list 'mouse-1 (list (selected-window) (point)))))
              (yeah-grants-ui-revoke-at-point)))
          (should (equal '("global")
                         (mapcar (lambda (grant) (plist-get grant :origin))
                                 (yeah-perm-grants))))
          ;; the row that was taken back left the ledger
          (with-current-buffer yeah-grants-ui-buffer
            (should-not (string-match-p "  ·  project"
                                        (buffer-string)))))
      (yeah-layout-hide-question)
      (when (get-buffer yeah-grants-ui-buffer)
        (kill-buffer yeah-grants-ui-buffer)))))

(ert-deftest yeah-grants-ui-q-gives-the-window-back-to-the-question ()
  "The ledger is a visitor in the window of the question: `q' gives
the window back to the question that waits, and no question waiting
takes the window away.  The first version wrote the variable of the
queue of another module to say the question was answered."
  (let ((answers nil))
    (unwind-protect
        (progn
          ;; a question waits: the ledger takes its window
          (yeah-approval-open
           (list :action "bash" :resource "first" :arguments '(:command "ls"))
           (lambda (reply) (push reply answers)))
          (yeah-grants-ui-test--with-grants home
            (yeah-grants-ui-open)
            (let ((window (yeah-layout-question-window)))
              (should (eq (window-buffer window)
                          (get-buffer yeah-grants-ui-buffer)))
              (with-current-buffer yeah-grants-ui-buffer
                (yeah-grants-ui-close))
              ;; the ledger is gone and the question is back, unanswered
              (should-not (get-buffer yeah-grants-ui-buffer))
              (should (eq (window-buffer window)
                          (get-buffer "*Yeah Approval*")))
              (should (= 1 (yeah-approval-ui-count)))
              (should (null answers)))))
      (setq yeah-approval-ui--current nil)
      (yeah-layout-hide-question)
      (dolist (name (list yeah-grants-ui-buffer "*Yeah Approval*"))
        (when (get-buffer name) (kill-buffer (get-buffer name)))))
    ;; no question waits: q takes the window away
    (yeah-grants-ui-test--with-grants home
      (unwind-protect
          (progn
            (yeah-grants-ui-open)
            (should (yeah-layout-question-window))
            (with-current-buffer yeah-grants-ui-buffer
              (yeah-grants-ui-close))
            (should-not (yeah-layout-question-window))
            (should-not (get-buffer yeah-grants-ui-buffer)))
        (yeah-layout-hide-question)
        (when (get-buffer yeah-grants-ui-buffer)
          (kill-buffer yeah-grants-ui-buffer))))))

(ert-deftest yeah-grants-ui-the-revoke-is-recorded-in-the-journal ()
  "The revoke is a decision of the person: the journal of the session
the ledger was opened from carries it.  A ledger opened outside a
journal writes nothing instead of choosing a journal for the person."
  (let ((written nil))
    (yeah-grants-ui-test--with-grants home
      (unwind-protect
          (cl-letf (((symbol-function 'yeah-events-write)
                     (lambda (&rest args) (push args written))))
            (yeah-grants-ui-open)
            ;; outside a journal: the record names no session
            (with-current-buffer yeah-grants-ui-buffer
              (should (null yeah-grants-ui--session))
              (goto-char (point-min))
              (re-search-forward "shell  ·  global")
              (yeah-grants-ui-revoke-at-point))
            (should (null written))
            ;; inside a journal: the record carries what was taken back
            (yeah-grants-ui-open)
            (with-current-buffer yeah-grants-ui-buffer
              (setq yeah-grants-ui--session "session-of-the-journal")
              (goto-char (point-min))
              (re-search-forward "shell  ·  project")
              (yeah-grants-ui-revoke-at-point))
            (should (equal (list "session-of-the-journal" "permission-revoke"
                                :action "bash" :count 1 :resource "shell")
                           (car written))))
        (yeah-layout-hide-question)
        (when (get-buffer yeah-grants-ui-buffer)
          (kill-buffer yeah-grants-ui-buffer))))))

(provide 'test-yeah-grants-ui)
;;; test-yeah-grants-ui.el ends here
