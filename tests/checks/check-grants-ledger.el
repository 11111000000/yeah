;;; check-grants-ledger.el --- canary for the grants ledger -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; A grant that was given can be taken back.  The check writes rules
;; into the process and into the files of two carriers, takes the
;; allow rules of one action back through `yeah-perm-rules-retract',
;; and verifies that every carrier lost them, that a deny rule of the
;; same action survived, that the count the mode line reads followed,
;; that the ledger renders what stands, that the record of the revoke
;; carries the action and the count, and that a wrong action is
;; refused by name.
;;
;; The check works in temporary directories: the configuration of the
;; user and the root of the project are bound to them, so the check
;; writes nothing into the machine of the person.
;;
;; Exit codes: 0 — the ledger behaves; 1 — it does not.

;;; Code:

(require 'yeah-events)
(require 'yeah-grants-ui)
(require 'yeah-mode-line)
(require 'yeah-perm)
(require 'yeah-session)

(defvar yeah-check--failures nil
  "The failures this check found.")

(defun yeah-check--note (ok what)
  "Record a failure named WHAT unless OK holds."
  (unless ok
    (push what yeah-check--failures)))

(defun yeah-check--temp-directory (prefix)
  "Return a fresh temporary directory whose name starts with PREFIX."
  (let* ((file (make-temp-file prefix))
         (directory (expand-file-name
                     (file-name-nondirectory file)
                     (file-name-directory file))))
    (delete-file file)
    (make-directory directory t)
    directory))

(let* ((home (yeah-check--temp-directory "yeah-check-home"))
       (project (yeah-check--temp-directory "yeah-check-project"))
       (sessions (yeah-check--temp-directory "yeah-check-sessions"))
       (yeah-perm-config-home home)
       (yeah-check--failures nil))
  (unwind-protect
      (cl-letf (((symbol-function 'yeah-perm--project-rules-file)
                 (lambda () (expand-file-name ".yeah/rules.json" project))))
        ;; Three carriers hold a grant of bash, and one of them holds a
        ;; refusal of bash as well: the refusal is a decision the person
        ;; made, and the retract must not take it.
        (yeah-perm-rules-reset-for-test)
        (yeah-perm-rule-store
         (yeah-perm-rule-make "bash" "shell" 'allow :global))
        (yeah-perm-rule-store
         (yeah-perm-rule-make "bash" "shell" 'allow :project))
        (yeah-perm-rule-store
         (yeah-perm-rule-make "bash" "shell" 'deny :global))
        (yeah-perm-rules-add (yeah-perm-rule-make "bash" "shell" 'allow))
        (yeah-check--note (= 3 (length (yeah-perm-grants)))
                          "the ledger does not name the three grants that stand")
        (yeah-check--note (= 3 (yeah-perm-grants-count))
                          "the count does not name the three grants that stand")
        (let ((retracted (yeah-perm-rules-retract "bash")))
          (yeah-check--note (= 3 (length retracted))
                            "the retract did not name the three rules it took back")
          (yeah-check--note (null (yeah-perm-grants))
                            "an allow rule survived the retract")
          (dolist (file (list (expand-file-name "yeah/rules.json" home)
                              (expand-file-name ".yeah/rules.json" project)))
            (yeah-check--note
             (and (file-exists-p file)
                  (null (seq-filter
                         (lambda (rule)
                           (and (eq (plist-get rule :effect) 'allow)
                                (equal "bash" (plist-get rule :action))))
                         (yeah-perm--read-rules-file file))))
             (format "an allow rule of bash survived in %s" file)))
          (yeah-check--note
           (and (file-exists-p (expand-file-name "yeah/rules.json" home))
                (= 1 (length (yeah-perm--read-rules-file
                              (expand-file-name "yeah/rules.json" home))))
                (eq 'deny (plist-get
                           (car (yeah-perm--read-rules-file
                                 (expand-file-name "yeah/rules.json" home)))
                           :effect)))
           "the retract took the deny rule of the same action")
          (yeah-check--note (= 0 (yeah-perm-grants-count))
                            "the count still names a rule after the retract"))
        ;; The ledger renders what stands: one grant, then none.
        (yeah-perm-rules-add (yeah-perm-rule-make "bash" "shell" 'allow))
        (let ((buffer (get-buffer-create "*Yeah Grants*")))
          (with-current-buffer buffer
            (yeah-grants-ui--render)
            (yeah-check--note
             (and (string-match-p "bash" (buffer-string))
                  (string-match-p "process" (buffer-string)))
             "the ledger does not render the grant that stands")
            (yeah-grants-ui--retract "bash")
            (yeah-check--note
             (string-match-p "No grant stands" (buffer-string))
             "the ledger does not render the empty state")))
        ;; The revoke is a record: the action and the count travel.
        (let* ((session (yeah-session-open "check-grants-ledger" sessions))
               (id (yeah-events-write session "permission-revoke"
                                      :action "bash" :count 3))
               (record (seq-find (lambda (candidate)
                                   (= id (plist-get candidate :id)))
                                 (yeah-session-records session))))
          (yeah-check--note
           (and record
                (equal "bash" (plist-get record :action))
                (= 3 (plist-get record :count)))
           "the revoke record lost the action or the count"))
        ;; The word of the mode line opens the ledger and stays quiet
        ;; when nothing stands.
        (let ((word (yeah-mode-line--grants 2)))
          (yeah-check--note
           (and word
                (string= "grant·2" word)
                (keymapp (get-text-property 0 'keymap word))
                (stringp (get-text-property 0 'help-echo word)))
           "the mode-line word does not open the ledger"))
        (yeah-check--note (null (yeah-mode-line--grants 0))
                          "the mode-line word names grants that do not stand")
        ;; A wrong action is refused by name.
        (let ((err nil))
          (condition-case e
              (yeah-perm-rules-retract 42)
            (user-error (setq err e)))
          (yeah-check--note
           (and err
                (string-match-p "yeah-perm-rules-retract: ACTION"
                                (error-message-string err)))
           "a wrong action is not refused by name")))
    (yeah-perm-rules-reset-for-test))
  (dolist (failure yeah-check--failures)
    (message "grants-ledger: %s" failure))
  (if yeah-check--failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-grants-ledger.el ends here
