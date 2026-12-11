;;; check-the-buffer-of-a-job-holds-its-tail.el --- the buffer of a job is its tail while it runs -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: it can be a a part of the terms of the
;; Apache License, Version 2.0.

;;; Commentary:
;;
;; The answer of a big output has been its tail since wave i61, but the
;; buffer that feeds the answer was not the tail: the filter of the two
;; pipes inserted every chunk and trimmed nothing, so the buffer of a
;; flooding command grew for as long as the command ran.  The audit of
;; 2026-12-11 measured the shape on this host: one hundred megabytes of
;; output held one hundred megabytes of buffer in one and a half
;; seconds, and a command that floods for the default life of a job
;; reaches the memory limit of the cgroup -- the whole orchestrator
;; stops answering while the buffer lives.  The tail bound of the
;; answer did not bound the memory of the run.
;;
;; The wave makes the buffer the tail while the job runs: the filter
;; that ingests the output counts the whole size and trims the buffer
;; as it inserts, and the metadata of the job names the whole size and
;; the cut, so the model reads what was kept and what was thrown away.
;;
;; Three things are checked here.
;;
;; 1. A synthetic flood of five megabytes in sixty-four-kilobyte
;;    chunks never lets the buffer pass twice the bound, counts the
;;    whole size, and answers with the tail.
;; 2. An output under the bound is kept whole and is not named cut.
;; 3. A real command that prints two megabytes settles with the whole
;;    size in its metadata and the cut named.
;;
;; The control of the claim is the trim taken out: when the delete of
;; the head of the buffer is disabled, the first leg must fail by its
;; own assertion of the bound.
;;
;; Exit codes: 0 -- the buffer of a job holds its tail; 1 -- it does
;; not.

;;; Code:

(require 'cl-lib)
(require 'yeah-process)
(require 'yeah-result)

(defun yeah-check--wait-for (predicate &optional timeout)
  "Wait until PREDICATE holds, at most TIMEOUT seconds."
  (let ((deadline (+ (float-time) (or timeout 20))))
    (while (and (not (funcall predicate))
                (< (float-time) deadline))
      (accept-process-output nil 0.05))
    (funcall predicate)))

(let ((failures nil)
      (tail yeah-process--output-tail))
  ;; 1. a synthetic flood: the buffer never passes twice the bound.
  (let* ((buffer (generate-new-buffer " *check-ingest*"))
         (job (yeah-process--make-job :id "check-ingest" :buffer buffer))
         (chunk (make-string 65536 ?x))
         (largest 0))
    (dotimes (_ 80)
      (yeah-process--ingest job buffer chunk)
      (setq largest (max largest (buffer-size buffer)))
      (when (> (buffer-size buffer) (* 2 tail))
        (push (format "the buffer passed %d characters, twice the bound, while the flood ran"
                      (buffer-size buffer))
              failures)))
    (let ((output (yeah-process--output job)))
      (unless (= (length output) tail)
        (push (format "the flood answers with %d characters and the tail is %d"
                      (length output) tail)
              failures))
      (unless (= (yeah-process--job-output-bytes job) 5242880)
        (push (format "the whole size of the flood is %d and the ingest saw 5242880"
                      (yeah-process--job-output-bytes job))
              failures))
      (let ((meta (yeah-process--metadata job)))
        (unless (eq (plist-get meta :output-cut) t)
          (push "the metadata of a five-megabyte flood says it was not cut" failures))
        (unless (= (plist-get meta :output-bytes) 5242880)
          (push "the metadata names a whole size the ingest did not count" failures))))
    (kill-buffer buffer)
    (when (> largest (* 2 tail))
      (push (format "the largest buffer of the flood was %d characters" largest)
            failures)))
  ;; 2. an output under the bound is kept whole and is not named cut.
  (let* ((buffer (generate-new-buffer " *check-small*"))
         (job (yeah-process--make-job :id "check-small" :buffer buffer))
         (small "the whole of a small output\n"))
    (yeah-process--ingest job buffer small)
    (let ((output (yeah-process--output job)))
      (unless (equal output small)
        (push "a small output was cut" failures))
      (unless (= (yeah-process--job-output-bytes job) (length small))
        (push "the whole size of a small output is wrong" failures)
        )
      (let ((meta (yeah-process--metadata job)))
        (unless (null (plist-get meta :output-cut))
          (push "the metadata names a cut where nothing was cut" failures)))))
  ;; 3. a real flood settles with the whole size and the cut named.
  (let* ((result nil))
    (yeah-process-bash '("yes | head -c 2000000" 10)
                       (lambda (value) (setq result value)))
    (yeah-check--wait-for (lambda () result))
    (let ((meta (and result (plist-get result :metadata))))
      (unless (plist-get result :ok)
        (push "the flood command did not answer ok" failures))
      (when (plist-get result :ok)
        (unless (= (length (plist-get result :content)) 32768)
          (push "the inline answer of the flood is not the bounded excerpt" failures))
        (unless (= (plist-get meta :output-bytes) 2000000)
          (push (format "the whole size of the flood is %S and the job printed 2000000"
                        (plist-get meta :output-bytes))
                failures))
        (unless (eq (plist-get meta :output-cut) t)
          (push "the metadata of the real flood says it was not cut" failures)))))
  (dolist (failure failures)
    (message "process-tail: %s" failure))
  (if failures
      (kill-emacs 1)
    (message "check: the buffer of a job holds its tail")
    (kill-emacs 0)))

;;; check-the-buffer-of-a-job-holds-its-tail.el ends here
