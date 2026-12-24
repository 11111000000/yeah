;;; test-yeah-perm.el --- ERT tests for yeah-perm -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; Positive and negative tests for `lib/yeah-perm.el'. The
;; positive tests exercise the happy paths (allow, wildcard,
;; last-matching-wins); the negative tests exercise the closest
;; plausible failure modes (deny raises, ask raises, no rule
;; defaults to ask).

;;; Code:

(require 'ert)
(require 'yeah-perm)
(require 'yeah-tools)

(ert-deftest yeah-perm-rule-make-returns-plist ()
  "`yeah-perm-rule-make' returns a plist with the three keys."
  (let ((rule (yeah-perm-rule-make "edit" "/tmp/foo.el" 'allow)))
    (should (consp rule))
    (should (string= "edit"        (plist-get rule :action)))
    (should (string= "/tmp/foo.el" (plist-get rule :resource)))
    (should (eq 'allow              (plist-get rule :effect)))))

(ert-deftest yeah-perm-rules-add-and-list ()
  "`yeah-perm-rules-add' appends; `yeah-perm-rules-list' returns
them in registration order."
  (yeah-perm-rules-reset-for-test)
  (let ((r1 (yeah-perm-rule-make "edit" "/tmp/foo.el" 'allow))
        (r2 (yeah-perm-rule-make "read" "/tmp/foo.el" 'ask))
        (r3 (yeah-perm-rule-make "shell" "*"             'deny)))
    (should (eq r1 (yeah-perm-rules-add r1)))
    (should (eq r2 (yeah-perm-rules-add r2)))
    (should (eq r3 (yeah-perm-rules-add r3)))
    (let ((got (yeah-perm-rules-list)))
      (should (= 3 (length got)))
      (should (eq r1 (nth 0 got)))
      (should (eq r2 (nth 1 got)))
      (should (eq r3 (nth 2 got))))))

(ert-deftest yeah-perm-evaluate-allow ()
  "`yeah-perm-evaluate' returns `:allow' when the last matching
rule has effect `allow'."
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "edit" "/tmp/foo.el" 'allow))
  (should (eq :allow (yeah-perm-evaluate "edit" "/tmp/foo.el"))))

(ert-deftest yeah-perm-evaluate-deny-errors ()
  "`yeah-perm-evaluate' raises `user-error' with message starting
\"deny: \" when the last matching rule has effect `deny'."
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "shell" "*" 'deny))
  (let ((err nil)
        (msg nil))
    (condition-case c
        (yeah-perm-evaluate "shell" "/bin/rm")
      (user-error
       (setq err t msg (cadr c))))
    (should err)
    (should (stringp msg))
    (should (string-prefix-p "deny: " msg))
    (should (string-match-p "shell"  msg))
    (should (string-match-p "/bin/rm" msg))))

(ert-deftest yeah-perm-evaluate-ask-errors ()
  "`yeah-perm-evaluate' raises `user-error' with message starting
\"ask: \" when the last matching rule has effect `ask'."
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "edit" "/tmp/foo.el" 'ask))
  (let ((err nil)
        (msg nil))
    (condition-case c
        (yeah-perm-evaluate "edit" "/tmp/foo.el")
      (user-error
       (setq err t msg (cadr c))))
    (should err)
    (should (stringp msg))
    (should (string-prefix-p "ask: " msg))
    (should (string-match-p "edit"         msg))
    (should (string-match-p "/tmp/foo.el"  msg))))

(ert-deftest yeah-perm-evaluate-wildcard-resource ()
  "A rule whose resource is `\"*\"' matches any resource for the
same action."
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "shell" "*" 'deny))
  (let ((err nil))
    (condition-case nil
        (yeah-perm-evaluate "shell" "/bin/ls")
      (user-error (setq err t)))
    (should err))
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "shell" "*" 'allow))
  (should (eq :allow (yeah-perm-evaluate "shell" "/bin/ls"))))

(ert-deftest yeah-perm-last-matching-rule-wins ()
  "When two rules match the same query, the one added **last**
wins (opencode v2 semantics)."
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "edit" "/tmp/foo.el" 'allow))
  (yeah-perm-rules-add (yeah-perm-rule-make "edit" "/tmp/foo.el" 'deny))
  (let ((err nil))
    (condition-case nil
        (yeah-perm-evaluate "edit" "/tmp/foo.el")
      (user-error (setq err t)))
    (should err))
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-rules-add (yeah-perm-rule-make "edit" "/tmp/foo.el" 'deny))
  (yeah-perm-rules-add (yeah-perm-rule-make "edit" "/tmp/foo.el" 'allow))
  (should (eq :allow (yeah-perm-evaluate "edit" "/tmp/foo.el"))))

(ert-deftest yeah-perm-no-rule-defaults-to-ask ()
  "When no rule matches, the default effect is `:ask'; the
evaluator raises `user-error'."
  (yeah-perm-rules-reset-for-test)
  (let ((err nil)
        (msg nil))
    (condition-case c
        (yeah-perm-evaluate "shell" "/bin/rm")
      (user-error
       (setq err t msg (cadr c))))
    (should err)
    (should (string-prefix-p "ask: " msg))))

(ert-deftest yeah-perm-profile-plan-denies-the-tools-that-change-the-world ()
  "The plan profile refuses the tools that change the world and allows
the tools of looking: the profile decides, and a plan mode in which
`read' or `todo_add' asks is a plan mode that plans nothing (wave 183)."
  (let ((rules (yeah-perm-profile "plan")))
    (should (eq 'deny (yeah-perm-effect "edit" "/tmp/x" rules)))
    (should (eq 'deny (yeah-perm-effect "bash" "/bin/ls" rules)))
    (should (eq 'allow (yeah-perm-effect "read" "/tmp/x" rules)))
    (should (eq 'allow (yeah-perm-effect "todo_add" "todo-list" rules)))))

(ert-deftest yeah-perm-profile-build-asks-for-the-tools-that-change-the-world ()
  "The build profile asks the person about the tools that change the
world and says nothing about the others."
  (let ((rules (yeah-perm-profile "build")))
    (should (eq 'ask (yeah-perm-effect "edit" "/tmp/x" rules)))
    (should (eq 'ask (yeah-perm-effect "read" "/tmp/x" rules)))))

(ert-deftest yeah-perm-profile-workspace-asks-for-the-tools-that-change-the-world ()
  "The workspace profile starts as ask-only; the route remembers the
person's workspace-wide answer."
  (let ((rules (yeah-perm-profile "workspace")))
    (should (eq 'ask (yeah-perm-effect "edit" "/tmp/x" rules)))
    (should (eq 'ask (yeah-perm-effect "read" "/tmp/x" rules)))))

(ert-deftest yeah-perm-profile-of-an-unknown-name-is-nil ()
  "A profile that does not exist is not a profile."
  (should-not (yeah-perm-profile "rewrite"))
	  (should (member "plan" (yeah-perm-profiles)))
	  (should (member "workspace" (yeah-perm-profiles)))
	  (should (member "build" (yeah-perm-profiles)))
  (should (member "auto" (yeah-perm-profiles))))

(ert-deftest yeah-perm-profile-auto-allows-everything ()
  "The auto profile allows every action: there is nobody to ask."
  (let ((rules (yeah-perm-profile "auto")))
    (should (eq 'allow (yeah-perm-effect "bash" "rm -rf /" rules)))
    (should (eq 'allow (yeah-perm-effect "edit" "/tmp/x" rules)))
    (should (eq 'allow (yeah-perm-effect "read" "/tmp/x" rules)))
    (should (eq 'allow (yeah-perm-effect "whatever" "whatever" rules)))))

(ert-deftest yeah-perm-a-rule-may-name-every-action ()
  "A rule with the wildcard action matches every action.
The rule of the profile that speaks about every action at once needs
the wildcard of the action, and the wildcard of the resource was
always there."
  (let ((rules (list (yeah-perm-rule-make "*" "*" 'allow))))
    (should (eq 'allow (yeah-perm-effect "bash" "anything" rules)))
    (should (eq 'allow (yeah-perm-effect "whatever" "anything" rules)))
    (should (eq 'ask (yeah-perm-effect "bash" "anything" nil)))))

(ert-deftest yeah-perm-profile-does-not-change-the-persistent-rules ()
  "A profile is a mode of work, not a policy of the person."
  (yeah-perm-rules-reset-for-test)
  (yeah-perm-profile "plan")
  (should (null (yeah-perm-rules-list))))

(ert-deftest yeah-perm-profile-asks-by-the-declaration-of-the-tool ()
  "The profile asks by the risk the tool declares and not by the name of the
tool: a tool that declares that it only looks is not named, a tool that
declares that it changes the world is named, and a tool that declares no
risk is named too, because a risk that is not known changes the world."
  (let (actions)
    (yeah-tools-register
     (list :name "tmp-only-looks"
           :description "A throwaway tool that declares that it only looks."
           :input nil
           :handler (lambda (&rest _args) nil)
           :risk "read"))
    (yeah-tools-register
     (list :name "tmp-changes-the-world"
           :description "A throwaway tool that declares that it changes the world."
           :input nil
           :handler (lambda (&rest _args) nil)
           :risk "write"))
    (yeah-tools-register
     (list :name "tmp-says-nothing"
           :description "A throwaway tool that declares no risk."
           :input nil
           :handler (lambda (&rest _args) nil)))
    (unwind-protect
        (setq actions (mapcar (lambda (rule) (plist-get rule :action))
                              (yeah-perm-profile "plan")))
      (yeah-tools-unregister "tmp-only-looks")
      (yeah-tools-unregister "tmp-changes-the-world")
      (yeah-tools-unregister "tmp-says-nothing"))
    ;; the profile decides both ways now: the tool of looking is named
    ;; with an allow, the world-changing tools with a deny (wave 183)
    (should (member "tmp-only-looks" actions))
    (should (member "tmp-changes-the-world" actions))
    (should (member "tmp-says-nothing" actions))))

(ert-deftest yeah-perm-asks-about-an-action-that-no-rule-names ()
  "A rule that names no action asks about it: the default of the rule is
`ask' and not `allow', and the refusal of the rule says so."
  (let ((rules (yeah-perm-profile "plan"))
        (err nil))
    (should (eq 'ask (yeah-perm-effect "tmp-no-such-tool" "*" rules)))
    (condition-case e
        (yeah-perm-evaluate "tmp-no-such-tool" "*" rules)
      (user-error (setq err e)))
    (should err)
    (should (string-prefix-p "ask: " (error-message-string err)))
    (should (eq 'ask (yeah-perm-effect "tmp-no-such-tool" "*" '())))))

(defun yeah-perm-test--temp-directory (prefix)
  "Return a fresh temporary directory whose name starts with PREFIX."
  (let* ((file (make-temp-file prefix))
         (directory (expand-file-name
                     (file-name-nondirectory file)
                     (file-name-directory file))))
    (delete-file file)
    (make-directory directory t)
    directory))

(ert-deftest yeah-perm-rules-retract-takes-back-allow-rules ()
  "The retract removes the allow rules of the action and keeps the rest."
  (let ((home (yeah-perm-test--temp-directory "yeah-perm-home"))
        (project (yeah-perm-test--temp-directory "yeah-perm-project"))
        (yeah-perm-config-home nil))
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                   (lambda () (expand-file-name ".yeah/rules.json" project))))
          (let ((yeah-perm-config-home home))
            (yeah-perm-rules-reset-for-test)
            (let ((kept (yeah-perm-rules-add
                         (yeah-perm-rule-make "edit" "/tmp/a" 'allow)))
                  (gone (yeah-perm-rules-add
                         (yeah-perm-rule-make "bash" "shell" 'allow)))
                  (refused (yeah-perm-rules-add
                            (yeah-perm-rule-make "bash" "shell" 'deny))))
              (let ((retracted (yeah-perm-rules-retract "bash")))
                (should (= 1 (length retracted)))
                (should (equal gone (plist-get (car retracted) :rule)))
                (should (equal "process" (plist-get (car retracted) :origin)))
                (should (equal (list kept refused) (yeah-perm-rules-list)))))))
      (yeah-perm-rules-reset-for-test))))

(ert-deftest yeah-perm-rules-retract-narrows-by-resource ()
  "A resource narrows the retract to the rules of that one resource."
  (let ((home (yeah-perm-test--temp-directory "yeah-perm-home"))
        (project (yeah-perm-test--temp-directory "yeah-perm-project"))
        (yeah-perm-config-home nil))
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                   (lambda () (expand-file-name ".yeah/rules.json" project))))
          (let ((yeah-perm-config-home home))
            (yeah-perm-rules-reset-for-test)
            (let ((one (yeah-perm-rules-add
                        (yeah-perm-rule-make "edit" "/tmp/one" 'allow)))
                  (two (yeah-perm-rules-add
                        (yeah-perm-rule-make "edit" "/tmp/two" 'allow))))
              (let ((retracted (yeah-perm-rules-retract "edit" "/tmp/one")))
                (should (= 1 (length retracted)))
                (should (equal one (plist-get (car retracted) :rule)))
                (should (equal (list two) (yeah-perm-rules-list)))))))
      (yeah-perm-rules-reset-for-test))))

(ert-deftest yeah-perm-rules-retract-rewrites-every-carrier ()
  "The retract takes the rules out of the files of every carrier."
  (let ((home (yeah-perm-test--temp-directory "yeah-perm-home"))
        (project (yeah-perm-test--temp-directory "yeah-perm-project"))
        (yeah-perm-config-home nil))
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                   (lambda () (expand-file-name ".yeah/rules.json" project))))
          (let ((yeah-perm-config-home home))
            (yeah-perm-rules-reset-for-test)
            (yeah-perm-rule-store
             (yeah-perm-rule-make "bash" "shell" 'allow :global))
            (yeah-perm-rule-store
             (yeah-perm-rule-make "bash" "shell" 'allow :project))
            (yeah-perm-rule-store
             (yeah-perm-rule-make "bash" "workspace:/tmp" 'allow :global))
            (yeah-perm-rules-add
             (yeah-perm-rule-make "bash" "shell" 'allow))
            (should (= 4 (length (yeah-perm-grants))))
            (let ((retracted (yeah-perm-rules-retract "bash")))
              (should (= 4 (length retracted)))
              (should (null (yeah-perm-grants)))
              (dolist (file (list (expand-file-name "yeah/rules.json" home)
                                  (expand-file-name ".yeah/rules.json" project)))
                (should (file-exists-p file))
                (should (null (seq-filter
                               (lambda (rule)
                                 (and (eq (plist-get rule :effect) 'allow)
                                      (equal "bash" (plist-get rule :action))))
                               (yeah-perm--read-rules-file file))))))))
      (yeah-perm-rules-reset-for-test))))

(ert-deftest yeah-perm-rules-retract-takes-from-the-one-carrier-named ()
  "ORIGIN narrows the retract to the one carrier it names.
The grant of the project and the grant of the user of one action are
two grants: the ledger shows them as two rows, and a row takes back
its own grant and no other.  The first version knew every carrier or
none."
  (let ((home (yeah-perm-test--temp-directory "yeah-perm-home"))
        (project (yeah-perm-test--temp-directory "yeah-perm-project"))
        (yeah-perm-config-home nil))
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                   (lambda () (expand-file-name ".yeah/rules.json" project))))
          (let ((yeah-perm-config-home home))
            (yeah-perm-rules-reset-for-test)
            (yeah-perm-rule-store
             (yeah-perm-rule-make "bash" "shell" 'allow :global))
            (yeah-perm-rule-store
             (yeah-perm-rule-make "bash" "shell" 'allow :project))
            (yeah-perm-rules-add (yeah-perm-rule-make "bash" "shell" 'allow))
            ;; the row of the project takes back the grant of the project
            (let ((retracted (yeah-perm-rules-retract "bash" "shell" "project")))
              (should (equal '("project")
                             (mapcar (lambda (grant) (plist-get grant :origin))
                                     retracted))))
            (should (equal '("global" "process")
                           (mapcar (lambda (grant) (plist-get grant :origin))
                                   (yeah-perm-grants))))
            ;; the row of the memory of this Emacs takes back its own
            (yeah-perm-rules-retract "bash" "shell" "process")
            (should (equal '("global")
                           (mapcar (lambda (grant) (plist-get grant :origin))
                                   (yeah-perm-grants))))
            ;; an origin no carrier answers to is refused by name
            (let ((err nil))
              (condition-case e
                  (yeah-perm-rules-retract "bash" "shell" "elsewhere")
                (user-error (setq err e)))
              (should err)
              (should (string-match-p "yeah-perm-rules-retract: ORIGIN"
                                      (error-message-string err))))
            (should (= 1 (length (yeah-perm-grants))))))
      (yeah-perm-rules-reset-for-test))))

(ert-deftest yeah-perm-grants-count-follows-the-rules ()
  "The count of the grants follows the rules and the retract drops it."
  (let ((home (yeah-perm-test--temp-directory "yeah-perm-home"))
        (project (yeah-perm-test--temp-directory "yeah-perm-project"))
        (yeah-perm-config-home nil))
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                   (lambda () (expand-file-name ".yeah/rules.json" project))))
          (let ((yeah-perm-config-home home))
            (yeah-perm-rules-reset-for-test)
            (yeah-perm-rules-add (yeah-perm-rule-make "bash" "shell" 'allow))
            (should (= 1 (yeah-perm-grants-count)))
            (yeah-perm-rules-retract "bash")
            (should (= 0 (yeah-perm-grants-count)))))
      (yeah-perm-rules-reset-for-test))))

(ert-deftest yeah-perm-rules-retract-refuses-a-wrong-action ()
  "The retract refuses an action that is not a string, by name."
  (let ((err nil))
    (condition-case e
        (yeah-perm-rules-retract 42)
      (user-error (setq err e)))
    (should err)
    (should (string-match-p "yeah-perm-rules-retract: ACTION"
                            (error-message-string err)))))

(ert-deftest yeah-perm-rules-retract-reads-before-it-moves ()
  "A broken rules file stops the retract before a single rule moves.
The first version of the retract emptied the rules of the process
before it read the first file: a broken file of the user left the
grant of the process gone and the grant of the file standing -- the
person asked for one thing and got half of it."
  (let* ((home (yeah-perm-test--temp-directory "yeah-perm-home"))
         (project (yeah-perm-test--temp-directory "yeah-perm-project"))
         (broken (expand-file-name "yeah/rules.json" home))
         (yeah-perm-config-home nil))
    (unwind-protect
        (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                   (lambda () (expand-file-name ".yeah/rules.json" project))))
          (let ((yeah-perm-config-home home))
            (yeah-perm-rules-reset-for-test)
            (yeah-perm-rules-add (yeah-perm-rule-make "bash" "shell" 'allow))
            ;; the file of the user is read first, and it is broken
            (make-directory (file-name-directory broken) t)
            (with-temp-file broken
              (insert "{not a list of rules"))
            (let ((err nil))
              (condition-case e
                  (yeah-perm-rules-retract "bash")
                (user-error (setq err e)))
              ;; the refusal names the file
              (should err)
              (should (string-match-p "is broken"
                                      (error-message-string err))))
            ;; and nothing moved: the rule of the process still stands
            (should (eq 'allow (yeah-perm-effect "bash" "shell"
                                                (yeah-perm-rules-list))))))
      (ignore-errors (delete-file broken))
      (yeah-perm-rules-reset-for-test))))

(provide 'test-yeah-perm)
;;; test-yeah-perm.el ends here
