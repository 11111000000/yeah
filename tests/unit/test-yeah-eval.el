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

(ert-deftest yeah-eval-a-giant-is-cut-while-it-prints ()
  "A giant is cut while it prints: the answer is bounded and says so,
and the Emacs never builds the printed giant as a string.
The first version printed the whole value into a string and cut the
string after: a list of a hundred thousand elements was built in the
memory of the person's Emacs only to be thrown away.  The characters
of the strings made since the call (`memory-use-counts', the fifth
counter) tell which of the two ran: a list makes no string, and the
print of the whole list makes three hundred thousand characters of
one."
  (let ((yeah-eval--result-limit 1000)
        (before (nth 4 (memory-use-counts))))
    (let ((printed (yeah-eval "(make-list 100000 -1)")))
      (should (string-prefix-p "(-1 -1 -1" printed))
      (should (string-match-p "truncated" printed))
      (should (< (length printed) 1100))
      (should (< (- (nth 4 (memory-use-counts)) before) 20000)))))

(ert-deftest yeah-eval-a-circle-prints-with-its-labels-and-ends ()
  "A circular value prints with its labels, and the print ends.
The first version printed without `print-circle' and answered a
circle of two with (1 2 1 2 . #2): a lie, and nothing said so.  A
print cut in the middle leaves the printer whole: the next circle
prints with its labels too."
  (should (equal "#1=(1 2 . #1#)"
                 (yeah-eval "(setq yeah-eval-test--circle (list 1 2))
 (setcdr (cdr yeah-eval-test--circle) yeah-eval-test--circle)
 yeah-eval-test--circle")))
  ;; the whole circle is fourteen characters: a limit of ten cuts it
  (let ((yeah-eval--result-limit 10))
    (should (equal "#1=(1 2 . \n[truncated: the value prints longer than 10 characters]"
                   (yeah-eval "yeah-eval-test--circle"))))
  (should (equal "#1=(1 2 . #1#)" (yeah-eval "yeah-eval-test--circle"))))

(ert-deftest yeah-eval-a-deep-value-prints ()
  "A value nested a thousand deep prints, and is cut at the limit.
The plain printer takes a deep structure for a circle and fails the
tool with \"Apparently circular structure being printed\"; the first
version failed so on a value the code makes in three lines."
  ;; the limit is bound before the call that reads it: the bindings of
  ;; one `let' are made together, and a call in a sibling binding
  ;; would run with the limit of the day
  (let ((yeah-eval--result-limit 100))
    (let ((printed (yeah-eval
                    "(setq yeah-eval-test--deep nil)
 (dotimes (_ 1000)
   (setq yeah-eval-test--deep (list yeah-eval-test--deep)))
 yeah-eval-test--deep")))
      ;; a hundred open parentheses, then the cut: the cut is where
      ;; the limit is, to the character
      (should (equal 100 (cl-count-if (lambda (char) (eq char ?\())
                                      printed)))
      (should (string-prefix-p "((((((((" printed))
      (should (string-match-p "truncated" printed)))))

(ert-deftest yeah-eval-whatever-the-last-value-is-the-answer ()
  "The last value is the answer, whatever it is: nil, a symbol, even
the symbol the first version used as its own marker of \"no forms\"."
  (should (equal "nil" (yeah-eval "nil")))
  (should (equal "yeah-eval--no-forms" (yeah-eval "'yeah-eval--no-forms")))
  (should (equal "(no forms: CODE held none)" (yeah-eval "  \n\t"))))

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
