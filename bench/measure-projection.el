;;; measure-projection.el --- the cost of one projection pass -*- lexical-binding: t -*-

;;; Commentary:

;; The owner's question of 2026-12-16 (the reading of the live
;; interface, docs/PLAN.md §17.1): a real change still rebuilds the
;; view from all records -- is the incremental projection wave owed?
;; The number that decides is the wall clock of one pass of
;; `yeah-ui-view' over a real journal.
;;
;; The measure reads the biggest live journal of 2026-12-16 (the
;; self-knowledge session session-2-61c28a, 4422 records, the chain of
;; the day with handoffs and the quota walk) and runs the projection
;; five times, so the first (warm-up) and the median of the rest speak.
;;
;; Usage:
;;
;;   emacs -Q --batch -L lib -l bench/measure-projection.el
;;
;; The measure reads the journal its JOURNAL variable names and writes
;; the numbers to standard output.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'yeah-ui)
(require 'yeah-journal)

(defconst measure-projection-journal
  (expand-file-name
   "sessions/session-2-61c28a.jsonl"
   (expand-file-name
    "2fc80a2bfeda56cd771c563359c5b8ca5c54883bf93f275c9f6d5ac09e99171c"
    (file-name-as-directory
     (expand-file-name "projects" (or (getenv "YEAH_BENCH_DATA_HOME")
                                      yeah-data-home))))))

(defun measure-projection--records (path)
  "Return the records of the journal at PATH, the way the kernel reads them."
  (let ((records nil))
    (with-temp-buffer
      (insert-file-contents path)
      (goto-char (point-min))
      (while (not (eobp))
        (let ((line (buffer-substring-no-properties
                     (line-beginning-position) (line-end-position))))
          (when (> (length line) 2)
            (ignore-errors
              (push (json-parse-string line
                                       :object-type 'plist
                                       :array-type 'list)
                    records))))
        (forward-line 1)))
    (nreverse records)))

(defun measure-projection-run ()
  "Run the projection measure and print the numbers."
  (let* ((path measure-projection-journal)
         (records (measure-projection--records path))
         (times nil))
    (princ (format "projection measure: journal=%S records=%d\n"
                   (file-name-nondirectory path) (length records)))
    (dotimes (_ 5)
      (let ((start (float-time)))
        (yeah-ui-view records)
        (push (- (float-time) start) times)))
    (let ((sorted (sort times #'<)))
      (princ (format "projection measure: passes=%S\n" (reverse times)))
      (princ (format "projection measure: median=%.3fs warm-up=%.3fs best=%.3fs\n"
                     (nth 2 sorted) (nth 4 sorted) (nth 0 sorted))))))

(measure-projection-run)

;;; measure-projection.el ends here
