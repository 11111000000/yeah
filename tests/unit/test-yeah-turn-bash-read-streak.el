;;; test-yeah-turn-bash-read-streak.el --- the run reads, it does not shell -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live run of 2026-12-08 10:57 (session-2-1c88d, turn 4) spent
;; thirteen requests and two minutes re-reading the same eight lines of
;; two files through bash one-liners: `sed' for one range, `awk' for the
;; same range, `python3' for it again.  The kernel now counts the run of
;; reading one-liners and refuses the batch that crosses it with the
;; word that names the `read' tool.
;;
;; The live run of 2026-12-16 (session-6-f3babf) then walked around the
;; first guard: twenty-three readings through `cd /tmp/aici && python3 -
;; <<'EOF'' -- the python stood behind the `cd', and the guard read only
;; the first word of the command.  The predicate now counts a python
;; one-liner wherever its command word stands.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(ert-deftest yeah-turn-reading-command-knows-the-one-liners ()
  (dolist (command '("sed -n '207,213p' lib/yeah-journal.el"
                     "awk 'NR>=207 && NR<=213' lib/yeah-journal.el"
                     "head -n 20 lib/yeah.el"
                     "tail -5 NOTES.md"
                     "cat README.md"
                     "grep -n -A12 'params' lib/yeah-journal.el"
                     "python3 - <<'EOF'
print(open('lib/yeah-journal.el').read().splitlines()[206:213])"
                     "python3 -c \"print(1)\""
                     "cd /tmp/aici && python3 - <<'EOF'
import re
text = open('docs/architecture/repo-map.org').read()"
                     "cat runs.jsonl | python3 -c 'import json,sys; print(json.load(sys.stdin))'"
                     "echo hi; sudo python3 -c 'print(1)'"
                     "sudo cat /etc/os-release"))
    (should (yeah-turn--reading-command-p command))))

(ert-deftest yeah-turn-reading-command-leaves-the-work-alone ()
  (dolist (command '("./scripts/dev gate-fast"
                     "git status --porcelain"
                     "make test"
                     "echo hello"
                     "python3 scripts/fixed-point-share"
                     "cd /tmp/aici && python3 scripts/fixed-point-share"
                     "echo x.json | python3 server.py"
                     "sh scripts/fixed-point-share"))
    (should-not (yeah-turn--reading-command-p command))))

(ert-deftest yeah-turn-bash-command-reads-both-shapes-of-args ()
  (should (equal (yeah-turn--bash-command
                  (list (list :name "bash") (list "sed -n '1,2p' x") nil))
                 "sed -n '1,2p' x"))
  (should (equal (yeah-turn--bash-command
                  (list (list :name "bash")
                        (list :command "sed -n '1,2p' x" :timeout 120) nil))
                 "sed -n '1,2p' x"))
  (should (equal (yeah-turn--bash-command
                  (list (list :name "bash")
                        "(\"sed -n '1,2p' x\" 120 \"/tmp\")" nil))
                 "sed -n '1,2p' x"))
  (should (null (yeah-turn--bash-command (list (list :name "read") (list "/x") nil)))))

(ert-deftest yeah-turn-note-reading-streak-grows-and-resets ()
  (let ((turn (yeah-turn--make)))
    (dotimes (_ 2)
      (yeah-turn--note-reading-streak
       turn (list (list (list :name "bash") (list "sed -n '1p' x") t))))
    (should (= (yeah-turn-bash-read-streak turn) 2))
    ;; The plist the transport delivers counts into the streak too:
    ;; the reader of the command converts it, idempotently (wave i317).
    (yeah-turn--note-reading-streak
     turn (list (list (list :name "bash")
                      (list :command "sed -n '1p' x") nil)))
    (should (= (yeah-turn-bash-read-streak turn) 3))
    ;; Any other call in the batch starts the streak over.
    (yeah-turn--note-reading-streak
     turn (list (list (list :name "read") (list "/x") nil)))
    (should (= (yeah-turn-bash-read-streak turn) 0))))

(ert-deftest yeah-turn-take-calls-refuses-the-batch-that-crosses-the-limit ()
  (let* ((root (make-temp-file "yeah-streak-" t))
         (session (yeah-session-open "session-2-streak" root))
         (turn (yeah-turn--make :session session :id "test-id"))
         (asks nil)
         (reading (lambda (n)
                    (list (list :name "bash")
                          (list (format "sed -n '%d,%dp' lib/yeah-journal.el"
                                        (1+ n) (+ 2 n)))
                          nil)))
         (limit yeah-turn-bash-read-limit)
         (journals nil))
    (unwind-protect
        (progn
          (setf (yeah-turn-state turn) 'deciding)
          (cl-letf (((symbol-function 'yeah-turn--ask)
                     (lambda (_turn prompt _transport _answerer)
                       (push prompt asks))))
            ;; The pure predicate crosses exactly at the limit and the
            ;; refusal resets the streak of the run.
            (let ((turn (yeah-turn--make)))
              (dotimes (n (1- limit))
                (yeah-turn--note-reading-streak
                 turn (list (list (list :name "bash")
                                  (list (format "sed -n '%dp' x" (1+ n)))
                                  t))))
              (should (= (yeah-turn-bash-read-streak turn) (1- limit)))
              (should-not (yeah-turn--micro-loop-p
                           turn (list (list (list :name "bash")
                                            (list "git status") nil))))
              (should (= (yeah-turn-bash-read-streak turn) 0))
              (dotimes (_ limit)
                (yeah-turn--note-reading-streak
                 turn (list (list (list :name "bash")
                                  (list "head -3 x") t))))
              (should (yeah-turn--micro-loop-p
                       turn (list (list (list :name "bash")
                                        (list "tail -1 x") nil))))
              ;; The predicate itself does not reset: the reset is the
              ;; guard's, together with the refusal.
              (should (= (yeah-turn-bash-read-streak turn)
                         (1+ limit))))
            ;; The guard of the run refuses the batch that crosses the
            ;; streak: the demand rides to the model, the refusal lands
            ;; in the journal, and the streak starts over.
            (setf (yeah-turn-bash-read-streak turn) (1- limit))
            (yeah-turn--take-calls turn nil nil
                                   (list (funcall reading 0)))
            (should (= (yeah-turn-bash-read-streak turn) 0))
            (should (= (length asks) 1))
            (should (string-match-p "read" (car asks))))
          ;; The refusal is in the journal where a reader can see it.
          (setq journals
                (mapcar #'yeah-session--parse-line
                        (split-string
                         (with-temp-buffer
                           (insert-file-contents (plist-get session :path))
                           (buffer-string))
                         "\n" t)))
          ;; The demand reaches the journal: as the payload of the
          ;; record that carries it to the model.
          (should (cl-find-if
                   (lambda (r)
                     (and (stringp (plist-get r :payload))
                          (string-match-p "use the `read' tool"
                                          (plist-get r :payload))))
                   journals)))
      (delete-directory root t))))

(provide 'test-yeah-turn-bash-read-streak)
;;; test-yeah-turn-bash-read-streak.el ends here
