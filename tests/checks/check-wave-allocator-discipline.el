;;; check-wave-allocator-discipline.el --- a wave the agent made names its allocator -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The convention of AGENTS.md: before creating `waves/wave-iN.json' an
;; agent calls `./scripts/dev wave-next' and takes the number it names,
;; and the wave carries `"allocated_by": "wave-next"'.  The allocator
;; itself is guarded by check-the-wave-allocator-names-the-next-free-
;; wave.sh; this check guards the discipline of the ones who call it.
;; The facts of 2026-12-18: wave-i145 and wave-i146 were written with
;; `made_by': "yeah" and carry no `allocated_by' -- the journals of the
;; sessions that wrote them never mention the allocator.
;;
;; The rule bites on waves written by the agent (`made_by' is "yeah")
;; greater than the last undisciplined wave (i147, the grandfather
;; clause: everything up to i147 predates the convention).
;; Such a wave must carry `allocated_by' equal to "wave-next" and a
;; number equal to its file name -- a wave that names a number its file
;; does not carry is a collision looking for a place to happen.
;;
;; Control (must answer exit 1): copy waves/wave-i147.json to
;; waves/wave-i998.json with `made_by' "yeah" and no `allocated_by' --
;; an occupied number above the grandfather line, the exact mutation the
;; convention forbids.
;;
;; Exit codes: 0 -- every agent-made wave above the line names its
;; allocator; 1 -- one of them does not.

;;; Code:

(require 'json)

(defconst yeah-check--grandfather-wave 147
  "The last wave allowed to predate the allocator convention.")

(defun yeah-check--wave-number (file)
  "Return the wave number FILE carries, as an integer, or nil."
  (let ((id (cdr (assq 'id (json-read-file file)))))
    (when (and (stringp id)
               (string-match "\\`wave-i\\([0-9]+\\)\\'" id))
      (string-to-number (match-string 1 id)))))

(defun yeah-check--file-number (file)
  "Return the wave number the name of FILE carries, or nil."
  (let ((name (file-name-nondirectory file)))
    (when (string-match "\\`wave-i\\([0-9]+\\)\\.json\\'" name)
      (string-to-number (match-string 1 name)))))

(defun yeah-check--failures ()
  "Return the list of discipline failures over waves/wave-i*.json."
  (let ((failures nil))
    (dolist (file (directory-files (expand-file-name "waves")
                                   t "\\`wave-i[0-9]+\\.json\\'" t))
      (let* ((data (json-read-file file))
             (made-by (cdr (assq 'made_by data)))
             (allocated-by (cdr (assq 'allocated_by data)))
             (id-number (yeah-check--wave-number file))
             (file-number (yeah-check--file-number file)))
        (when (and (equal made-by "yeah")
                   (numberp id-number)
                   (> id-number yeah-check--grandfather-wave))
          (unless (equal allocated-by "wave-next")
            (push (format "%s: made_by=yeah, allocated_by=%S, not wave-next"
                          (file-name-nondirectory file)
                          allocated-by)
                  failures))
          (unless (and (numberp file-number) (= file-number id-number))
            (push (format "%s: the file names wave-i%s, the id says wave-i%s"
                          (file-name-nondirectory file)
                          file-number id-number)
                  failures)))))
    failures))

(defun yeah-check--main ()
  "Run the discipline check over the waves of the working tree."
  (let ((failures (yeah-check--failures)))
    (dolist (failure (nreverse failures))
      (message "wave-allocator-discipline: %s" failure))
    (if failures
        (kill-emacs 1)
      (kill-emacs 0))))

(yeah-check--main)

;;; check-wave-allocator-discipline.el ends here.
