;;; test-yeah-xref.el --- the definitions of the kernel, walked -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; A session that develops Yeah walks the code of Yeah.  The tool
;; answers where a symbol is defined as file:line: the index of the
;; loaded code answers for a loaded symbol, the lib/ of the project for
;; a symbol that is not loaded, and a name that is defined nowhere is
;; a failed result and not a success.

;;; Code:

(require 'ert)
(require 'yeah-xref)
(require 'yeah-result)

(ert-deftest yeah-xref-finds-a-loaded-definition ()
  "The definition of a loaded function names its file and its line."
  (let* ((result (yeah-xref-definitions-tool "yeah-turn-run"))
         (text (yeah-result-model-text result))
         (details (plist-get (plist-get (yeah-result-details result)
                                      :metadata)
                                   :definitions)))
    (should (yeah-result-success-p result))
    (should (string-match-p "lib/yeah-turn\\.el:[0-9]+" text))
    (should (or (listp details) (vectorp details)))
    ;; the projection of the details is JSON-safe: a list becomes a vector
    (let* ((first (if (vectorp details) (aref details 0) (car details)))
           (file (plist-get first :file))
           (line (plist-get first :line)))
      (should (string-match-p "yeah-turn\\.el" file))
      (should (integerp line))
      ;; the line carries the definition it names
      (with-temp-buffer
        (insert-file-contents file)
        (goto-char (point-min))
        (forward-line (1- line))
        (should (string-match-p "(defun yeah-turn-run" (buffer-substring-no-properties
                                                          (line-beginning-position)
                                                          (line-end-position))))))))

(ert-deftest yeah-xref-finds-a-symbol-only-the-source-knows ()
  "A symbol that is not loaded is found in the lib of the project."
  (let* ((result (yeah-xref-definitions-tool "yeah-xref-definitions-tool"))
         (text (yeah-result-model-text result)))
    (should (yeah-result-success-p result))
    (should (string-match-p "lib/yeah-xref\\.el:[0-9]+" text))))

(ert-deftest yeah-xref-a-name-defined-nowhere-is-not-a-success ()
  "A name that the index and the source do not know fails."
  (let ((result (yeah-xref-definitions-tool "no-such-symbol-xyz")))
    (should-not (yeah-result-success-p result))))

(provide 'test-yeah-xref)
;;; test-yeah-xref.el ends here
