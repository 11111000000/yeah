;;; test-yeah-lease.el --- one writer per task -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live run of 2026-12-30 started a second session on the same
;; worktree while the first was active.  The lease is the claim: a second
;; writer of the same task is refused with the owner named, a dead owner
;; is swept, and the queued prompts of one session do not block each
;; other.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-lease)

(defun yeah-lease-test--owner (pid session)
  "Return an owner plist for PID and SESSION."
  (list :pid pid :session session))

(ert-deftest yeah-lease-key-is-the-worktree-and-the-prompt ()
  "Two launches of one task collide; a different prompt does not."
  (let ((key-1 (yeah-lease-key "/tmp/work" "do the task"))
        (key-2 (yeah-lease-key "/tmp/work" "do the task"))
        (key-3 (yeah-lease-key "/tmp/work" "do another task"))
        (key-4 (yeah-lease-key "/tmp/other" "do the task")))
    (should (equal key-1 key-2))
    (should-not (equal key-1 key-3))
    (should-not (equal key-1 key-4))))

(ert-deftest yeah-lease-refuses-a-second-writer ()
  "A live lease of another owner refuses the second writer by name."
  (let* ((root (make-temp-file "yeah-lease-" t))
         (yeah-data-home root)
         (key (yeah-lease-key "/tmp/work" "do the task"))
         (owner (yeah-lease-test--owner (emacs-pid) "session-a"))
         (lease (yeah-lease-acquire key owner)))
    (unwind-protect
        (progn
          (should lease)
          (should (file-exists-p (yeah-lease--path key)))
          (let ((data (should-error
                       (yeah-lease-acquire key
                                           (yeah-lease-test--owner
                                            (emacs-pid) "session-b"))
                       :type 'user-error)))
            (should (string-match-p "one writer per task"
                                    (error-message-string data)))))
      (yeah-lease-release lease)
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-lease-allows-the-same-session ()
  "The queued prompts of one session are not a second writer."
  (let* ((root (make-temp-file "yeah-lease-same-" t))
         (yeah-data-home root)
         (key (yeah-lease-key "/tmp/work" "do the task"))
         (owner (yeah-lease-test--owner (emacs-pid) "session-a"))
         (lease (yeah-lease-acquire key owner))
         (again (yeah-lease-acquire key owner)))
    (unwind-protect
        (progn
          (should lease)
          (should again)
          (should (equal (plist-get lease :pid) (plist-get again :pid)))
          (should (equal (plist-get lease :session)
                         (plist-get again :session))))
      (yeah-lease-release lease)
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-lease-release-opens-the-task ()
  "A released lease lets the next writer claim the task."
  (let* ((root (make-temp-file "yeah-lease-release-" t))
         (yeah-data-home root)
         (key (yeah-lease-key "/tmp/work" "do the task"))
         (owner (yeah-lease-test--owner (emacs-pid) "session-a"))
         (lease (yeah-lease-acquire key owner)))
    (unwind-protect
        (progn
          (yeah-lease-release lease)
          (should-not (file-exists-p (yeah-lease--path key)))
          (let ((next (yeah-lease-acquire
                       key (yeah-lease-test--owner (emacs-pid) "session-b"))))
            (should next)
            (yeah-lease-release next)))
      (ignore-errors (delete-directory root t)))))

(ert-deftest yeah-lease-sweeps-a-dead-owner ()
  "A lease whose owner died is swept and the next writer takes the task."
  (let* ((root (make-temp-file "yeah-lease-dead-" t))
         (yeah-data-home root)
         (key (yeah-lease-key "/tmp/work" "do the task"))
         (path (yeah-lease--path key))
         (dead (list :key key :pid 999999 :session "dead-session"
                     :timestamp (float-time)))
         (owner (yeah-lease-test--owner (emacs-pid) "session-a")))
    (unwind-protect
        (progn
          (yeah-lease--write path dead)
          (should (file-exists-p path))
          (let ((lease (yeah-lease-acquire key owner)))
            (should lease)
            (should (equal (emacs-pid) (plist-get lease :pid)))
            (yeah-lease-release lease)))
      (ignore-errors (delete-directory root t)))))

(provide 'test-yeah-lease)
;;; test-yeah-lease.el ends here
