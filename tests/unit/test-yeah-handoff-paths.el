;;; test-yeah-handoff-paths.el --- the handoff does not carry paths to nothing -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free for use under the Apache License, Version 2.0.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-builtins)

(ert-deftest yeah-handoff-missing-path-is-refused ()
  "A state that names a scratch file the run never wrote is refused
with the path named: the next micro-run must not read a lie."
  (let ((missing (make-temp-name "/tmp/yeah-handoff-probe-")))
    (unwind-protect
        (condition-case err
            (yeah-handoff-tool "did things"
                               (format "continue at %s" missing)
                               "state without paths"
                               "risk")
          (user-error
           (let ((text (format "%s" (cdr err))))
             (should (string-match-p "does not exist" text))
             (should (string-match-p (regexp-quote missing) text))
             (should (string-match-p "write the file before the handoff" text)))))
      (ignore-errors (delete-file missing)))))

(ert-deftest yeah-handoff-written-path-settles ()
  "A state that names a file the run wrote settles: the path exists."
  (let ((written (make-temp-file "yeah-handoff-probe-")))
    (unwind-protect
        (should (equal "The run handed its task to the next micro-run."
                       (yeah-result-model-text
                        (yeah-handoff-tool "did things"
                                           (format "continue at %s" written)
                                           "state without paths"
                                           "risk"))))
      (ignore-errors (delete-file written)))))

(ert-deftest yeah-handoff-system-paths-are-not-promises ()
  "A path of the system the continuation merely executes is not a
promise of the run: the validation holds the scratch and home trees."
  (should (equal "The run handed its task to the next micro-run."
                 (yeah-result-model-text
                  (yeah-handoff-tool "did things"
                                     "run /usr/bin/env to inspect"
                                     "the tool lives at /usr/bin/env"
                                     "risk")))))

;;; test-yeah-handoff-paths.el ends here
