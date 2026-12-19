;;; check-the-conventions-cut-names-its-next-section.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-19 read AGENTS.md cut by
;; `yeah-disciplines-conventions' at 8192 characters -- inside a
;; sentence of its own working rules: the last thing the model read
;; was half a thought, and the marker it got said only "read the
;; rest".  The cut now lands on the boundary of a whole line and the
;; marker names the section that follows the cut, so the model that
;; wants the rest knows where to read.
;;
;; Control: the sed that keeps the ragged tail instead of the whole
;; line
;;   sed -i 's/(substring clean 0 (1+ nl))/(progn (substring clean 0 (1+ nl)) clean)/' lib/yeah-disciplines.el
;; turns this check red: the kept text ends mid-line again, so the
;; boundary assertion fails and the named section stops matching the
;; line that really follows the cut.

;;; Code:

(require 'cl-lib)
(require 'yeah-disciplines)

(let* ((root (make-temp-file "yeah-conventions-cut" t))
       (path (expand-file-name "AGENTS.md" root))
       (failures nil))
  ;; A file long enough to be cut, with a recognizable section after
  ;; the filler: wherever the cut lands, the marker must name the line
  ;; that really follows it, and the kept text must end whole.
  (with-temp-buffer
    (insert "# Rules\n\nNever edit the generated file.\n\n")
    (dotimes (_ 300)
      (insert "A working rule that goes on and on and fills the file past the limit.\n"))
    (insert "## The next section\n\nThe section the cut hides.\n")
    (write-region (point-min) (point-max) path))
  (let ((text (yeah-disciplines-conventions root)))
    (unless (stringp text)
      (push "the conventions did not answer" failures))
    (unless (string-match-p "were cut at the limit" text)
      (push "the cut marker is gone" failures))
    (let ((kept nil)
          (named nil))
      (when (string-match ": \\([0-9]+\\) characters were kept" text)
        (setq kept (string-to-number (match-string 1 text))))
      (when (string-match "The next section is «\\([^\n]*\\)»" text)
        (setq named (match-string 1 text)))
      (unless (and kept (> kept 0))
        (push "the marker does not say how much was kept" failures))
      (unless named
        (push "the marker does not name the section that follows the cut"
              failures))
      (when (and kept named)
        ;; The number is the offset: the marker begins exactly where
        ;; the kept text ends.
        (let ((marker (string-match-p "[[]The conventions were cut" text)))
          (unless (eq kept marker)
            (push (format "the kept number %d is not the marker offset %d"
                          kept marker)
                  failures)))
        ;; The kept text ends on a boundary of a whole line.
        (unless (string-match-p "\n\\'" (substring text 0 kept))
          (push "the kept text ends mid-line" failures))
        ;; The named section is the first non-empty line after the
        ;; kept offset (the fixture is ASCII, so chars are bytes).
        (let ((rest (with-temp-buffer
                      (insert-file-contents path)
                      (buffer-substring-no-properties
                       (min (point-max) (1+ kept)) (point-max)))))
          (with-temp-buffer
            (insert rest)
            (goto-char (point-min))
            ;; The anchor of the line start is the whole point: a
            ;; pattern without backslash-backtick matches every line
            ;; (an empty match at the end of any string), the loop
            ;; walks to the end of the buffer and compares the named
            ;; section with an empty line -- the live bug this check
            ;; carried until 2026-12-19 06:00 UTC.
            (while (and (not (eobp))
                        (string-match-p "\\`[[:space:]]*\\'"
                                        (buffer-substring-no-properties
                                         (line-beginning-position)
                                         (line-end-position))))
              (forward-line 1))
            (let ((line (buffer-substring-no-properties
                         (line-beginning-position)
                         (line-end-position))))
              ;; The marker names the head of the line, bounded at 60
              ;; characters: the pointer must be a prefix of the line
              ;; the file really holds, not the whole line.
              (unless (and (> (length named) 0)
                           (<= (length named) (length line))
                           (equal named
                                  (substring line 0 (length named))))
                (push (format "the marker names «%s» but the file holds «%s»"
                              named line)
                      failures))))))))
  ;; A file that fits under the limit is answered whole, unmarked.
  (with-temp-buffer
    (insert "# Small\n\nAll of it fits.\n")
    (write-region (point-min) (point-max) path))
  (let ((small (yeah-disciplines-conventions root)))
    (unless (and (string-match-p "All of it fits" small)
                 (not (string-match-p "were cut at the limit" small)))
      (push "a file under the limit was cut or marked" failures)))
  (delete-directory root t)
  (dolist (failure failures)
    (message "conventions-cut: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-conventions-cut-names-its-next-section.el ends here
