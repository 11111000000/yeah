;;; test-yeah-handoff-reliability.el --- the handoff settlement -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:

;; The scan of the paths in the fields of a handoff flags a path that
;; does not exist and passes one that does; a path inside a longer word
;; (files/tmp/plan.el) is a file of the project, not /tmp -- the run of
;; 2026-12-26 14:48 paid three refusals over such words because the
;; unanchored scan read files/tmp as /tmp.  And when the kernel has
;; already told the model that the budget is spent, the handoff
;; settles -- the scan stands down -- instead of refusing.

;;; Code:

(require 'ert)
(require 'yeah-builtins)
(require 'yeah-turn)

(ert-deftest yeah-handoff-scan-flags-a-missing-tmp-path ()
  "A /tmp path that does not exist is named by the refusal."
  (let ((err (should-error
              (yeah-handoff-tool "summary"
                                 "read /tmp/yeah-handoff-missing-12345.el"
                                 "state" "risk" t)
              :type 'user-error)))
    (should (string-match-p "yeah-handoff-missing-12345"
                            (format "%s" (cdr err))))))

(ert-deftest yeah-handoff-scan-passes-an-existing-tmp-path ()
  "A /tmp path that exists is not a violation."
  (let ((existing (make-temp-file "yeah-handoff-existing-" nil ".el")))
    (should (equal (yeah-handoff-tool "summary"
                                      (concat "read " existing)
                                      "state" "risk" t)
                   "the handoff would settle: OK"))))

(ert-deftest yeah-handoff-scan-keeps-a-path-inside-a-longer-word ()
  "files/tmp/plan.el names a file of the project, not /tmp: the scan
anchors its match at the start of the path."
  (should (equal (yeah-handoff-tool "summary"
                                    "the plan is in files/tmp/plan.el"
                                    "state" "risk" t)
                 "the handoff would settle: OK")))

(ert-deftest yeah-handoff-settlement-stands-the-scan-down-at-the-spent-budget ()
  "When the kernel already named the budget spent, the handoff
settles over paths that would otherwise be refused."
  (let ((yeah-turn--output-budget-spent-dyn t))
    (should (equal (yeah-handoff-tool "summary"
                                      "read /tmp/yeah-handoff-missing-67890.el"
                                      "state" "risk" t)
                   "the handoff would settle: OK")))
  (let ((yeah-turn--output-budget-spent-dyn nil))
    (should-error (yeah-handoff-tool "summary"
                                     "read /tmp/yeah-handoff-missing-67890.el"
                                     "state" "risk" t)
                  :type 'user-error)))

(provide 'test-yeah-handoff-reliability)
;;; test-yeah-handoff-reliability.el ends here
