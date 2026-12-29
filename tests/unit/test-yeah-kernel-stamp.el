;;; test-yeah-kernel-stamp.el --- the stamp names its Emacs -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The self-session of 2026-12-29 read its own journal, found the kernel
;; record naming no Emacs at all, and confabulated "Emacs 30.0.5" --
;; what the journal does not name, the model invents.  Wave i286 stamps
;; the live `emacs-version' into the kernel record so a reader never
;; guesses: the stamp carries the field, and the events vocabulary
;; allows it on the kernel record.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-acp)
(require 'yeah-events)

(ert-deftest yeah-kernel-stamp-names-the-emacs-it-runs-on ()
  "The recomputed stamp carries :emacs-version equal to the live value."
  (let ((yeah-acp--kernel-stamp nil))
    (yeah-acp--kernel-stamp-ensure)
    (should (equal (plist-get yeah-acp--kernel-stamp :emacs-version)
                   (emacs-version)))))

(ert-deftest yeah-events-vocabulary-kernel-allows-the-emacs-version ()
  "The kernel entry of the vocabulary lists :emacs-version as optional."
  (should (memq :emacs-version
                (plist-get (yeah-events-spec "kernel") :optional))))

(provide 'test-yeah-kernel-stamp)
;;; test-yeah-kernel-stamp.el ends here
