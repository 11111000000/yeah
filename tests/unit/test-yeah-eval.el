;;; test-yeah-eval.el --- tests for the living evaluation -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; The evaluation of the living Emacs is the meta-capability: no
;; wildcard opens it, only a rule that names the action exactly; the
;; handler evaluates the forms in order and answers with the printed
;; value of the last one, bounded; an error of the code is a failed
;; tool that names the error.

;;; Code:

(require 'ert)
(require 'yeah-eval)
(require 'yeah-perm)

(defun yeah-eval-test--temp-directory (prefix)
  "Return a fresh temporary directory whose name starts with PREFIX."
  (let* ((file (make-temp-file prefix))
         (directory (expand-file-name
                     (file-name-nondirectory file)
                     (file-name-directory file))))
    (delete-file file)
    (make-directory directory t)
    directory))

(ert-deftest yeah-eval-evaluates-and-answers-with-the-last-value ()
  "The forms evaluate in order and the answer carries the last value."
  (should (equal "3" (yeah-eval "(+ 1 2)")))
  (should (equal "(a b)" (yeah-eval "(setq x '(a b)) x"))))

(ert-deftest yeah-eval-an-error-is-a-failed-tool-that-names-it ()
  "An error of the code is refused by name, and the Emacs keeps living."
  (let ((err nil))
    (condition-case e
        (yeah-eval "(error \"boom\")")
      (user-error (setq err e)))
    (should err)
    (should (string-match-p "yeah-eval:" (error-message-string err)))
    (should (string-match-p "boom" (error-message-string err)))))

(ert-deftest yeah-eval-unreadable-code-is-refused ()
  "Code the reader cannot read is refused by name."
  (let ((err nil))
    (condition-case e
        (yeah-eval "(unclosed")
      (user-error (setq err e)))
    (should err)
    (should (string-match-p "does not read" (error-message-string err)))))

(ert-deftest yeah-eval-the-answer-is-bounded ()
  "A value that prints over the bound is truncated, never silent."
  (let ((printed (yeah-eval "(make-string 40000 ?x)")))
    (should (> (length printed) 30000))
    (should (string-match-p "truncated" printed))))

(ert-deftest yeah-eval-no-wildcard-opens-the-living-evaluation ()
  "The allow-everything of a person or of a profile never opens the
evaluation of the living Emacs: only a rule that names `eval'
exactly does."
  (let ((home (yeah-eval-test--temp-directory "yeah-eval-home"))
        (project (yeah-eval-test--temp-directory "yeah-eval-project"))
        (yeah-perm-config-home nil))
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                   (lambda () (expand-file-name ".yeah/rules.json" project))))
          (let ((yeah-perm-config-home home))
            (yeah-perm-rules-reset-for-test)
            ;; the allow-everything of a generous person opens every
            ;; other tool and never the living evaluation
            (yeah-perm-rule-store
             (yeah-perm-rule-make "*" "*" 'allow :global))
            (should (eq 'allow (yeah-perm-effect "read" "/tmp/x")))
            (should (eq 'ask (yeah-perm-effect "eval" "elisp")))
            ;; the auto profile is a wildcard of its own
            (should (eq 'ask (yeah-perm-effect
                              "eval" "elisp" (yeah-perm-profile "auto"))))
            (should (eq 'allow (yeah-perm-effect
                                "bash" "*"
                                (yeah-perm-profile "auto"))))
            ;; the exact grant of the person opens it
            (yeah-perm-rule-store
             (yeah-perm-rule-make "eval" "elisp" 'allow :global))
            (should (eq 'allow (yeah-perm-effect "eval" "elisp")))
            ;; and the plan profile denies it without a question
            (should (eq 'deny (yeah-perm-effect
                               "eval" "elisp" (yeah-perm-profile "plan")))))
      (yeah-perm-rules-reset-for-test)))))

(ert-deftest yeah-eval-a-wide-refusal-refuses-the-living-evaluation ()
  "A refusal stands however wide it is written.
The carve-out drops a wide allow and keeps every refusal: `deny * *'
-- the person who refused everything -- refuses the living Emacs too.
The first version of the filter kept only the rules that named `eval'
exactly, so the wide refusal was dropped and the call asked instead of
being refused."
  ;; the wide refusal alone
  (should (eq 'deny (yeah-perm-effect "eval" "elisp"
                                      (list (yeah-perm-rule-make "*" "*" 'deny)))))
  ;; a refusal of the resource alone stands as well
  (should (eq 'deny (yeah-perm-effect
                     "eval" "elisp"
                     (list (yeah-perm-rule-make "eval" "*" 'deny)))))
  ;; the exact grant opens it over an earlier wide refusal
  (should (eq 'allow (yeah-perm-effect
                      "eval" "elisp"
                      (list (yeah-perm-rule-make "*" "*" 'deny)
                            (yeah-perm-rule-make "eval" "elisp" 'allow)))))
  ;; and a later wide refusal closes it again: the last match wins
  (should (eq 'deny (yeah-perm-effect
                     "eval" "elisp"
                     (list (yeah-perm-rule-make "eval" "elisp" 'allow)
                           (yeah-perm-rule-make "*" "*" 'deny))))))


(provide 'test-yeah-eval)
;;; test-yeah-eval.el ends here
