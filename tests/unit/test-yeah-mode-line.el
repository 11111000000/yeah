;;; test-yeah-mode-line.el --- ERT tests for the pulse of a journal -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'subr-x)
(require 'yeah-mode-line)
(require 'yeah-presentation)
(require 'yeah-journal)
(require 'yeah-ui)

(defconst yeah-mode-line-test--view
  (list :session (list :model "provider/model-with-a-long-name")
        :status (list :state 'running)
        :usage (list :input 1719980 :output 527244 :reported-p t))
  "A live view of a running session with a reported usage.")

(defun yeah-mode-line-test--faces (string position)
  "Return the faces STRING carries at POSITION, without the nil marker."
  (delq nil (ensure-list (get-text-property position 'face string))))

(defun yeah-mode-line-test--line (result)
  "Return the composed line of a RESULT composed with a width."
  (should (equal (length result) 2))
  (should (equal (car result) ""))
  (cadr result))

(defun yeah-mode-line-test--words (result)
  "Return the meaningful string parts of a RESULT, separators dropped."
  (mapcar #'substring-no-properties
          (cl-remove-if-not
           (lambda (part)
             (and (stringp part)
                  (not (string-empty-p (string-trim
                                        (substring-no-properties part))))))
           result)))

(ert-deftest yeah-mode-line-nano-is-on-by-default-and-yields ()
  "The NANO composition is on by default and has a Customize type."
  (should (eq (default-value 'yeah-presentation-mode-line) t))
  (should (get 'yeah-presentation-mode-line 'custom-type)))

(ert-deftest yeah-mode-line-journal-without-a-width-follows-from-the-left ()
  "Without a width the parts follow one another from the left: the state
first, the model dimmed, the usage last -- the shape a check reads."
  (let ((words (yeah-mode-line-test--words
                (yeah-mode-line-journal yeah-mode-line-test--view))))
    (should (equal words
                   '("running" "model-with-a-long-name" "1.7M in / 527K out")))))

(ert-deftest yeah-mode-line-journal-composes-to-the-right-edge ()
  "With a width the metrics stand at the right edge of the line: the
state reads first, the model follows dimmed, and the filler carries
the usage to the edge the window asked for."
  (let* ((width 60)
         (line (yeah-mode-line-test--line
                (yeah-mode-line-journal
                 yeah-mode-line-test--view nil nil nil nil width))))
    (should (string-suffix-p "1.7M in / 527K out"
                             (substring-no-properties line)))
    (should (string-prefix-p "running" (substring-no-properties line)))
    (should (string-match-p "model-with-a-long-name"
                            (substring-no-properties line)))
    (should (<= (string-width line) width))))

(ert-deftest yeah-mode-line-journal-state-reads-strong ()
  "The state carries its semantic face and the strong weight, in both
compositions."
  (dolist (composed '(nil 60))
    (let* ((line (if composed
                     (yeah-mode-line-test--line
                      (yeah-mode-line-journal
                       yeah-mode-line-test--view nil nil nil nil composed))
                   (car (yeah-mode-line-test--words
                         (yeah-mode-line-journal
                          yeah-mode-line-test--view)))))
             (line (if composed
                       line
                     (car (cl-remove-if-not
                           (lambda (part)
                             (string-match-p "running"
                                             (substring-no-properties part)))
                           (cl-remove-if-not #'stringp
                                             (yeah-mode-line-journal
                                              yeah-mode-line-test--view))))))
             (position (string-match-p "running"
                                       (substring-no-properties line))))
      (should (equal (yeah-mode-line-test--faces line position)
                     '(yeah-faces-running bold))))))

(ert-deftest yeah-mode-line-journal-waiting-questions-keep-their-road ()
  "The waiting state names its questions and raises the view, strong or
not."
  (let ((view (list :session (list :model "provider/model")
                    :status (list :state 'awaiting-approval
                                  :pending-approval-count 2)
                    :usage (list :input 0 :output 0 :reported-p t))))
    (dolist (composed '(nil 60))
      (let* ((raw (if composed
                      (list "" (yeah-mode-line-test--line
                                (yeah-mode-line-journal view nil nil nil nil composed)))
                    (yeah-mode-line-journal view nil nil)))
             (line (mapconcat (lambda (part)
                                (if (stringp part) part ""))
                              raw ""))
             (position (string-match-p "awaiting-approval·2"
                                       (substring-no-properties line))))
        (should position)
        (let ((map (get-text-property position 'keymap line)))
          (should (keymapp map))
          (should (eq (lookup-key map [mode-line mouse-1])
                      'yeah-approval-ui-raise)))))))

(ert-deftest yeah-mode-line-journal-narrow-width-yields-the-metrics ()
  "A width below the two lengths keeps one space: the pulse and the
model read first, and the metrics yield past the edge, which the
window truncates."
  (let* ((width 20)
         (line (yeah-mode-line-test--line
                (yeah-mode-line-journal
                 yeah-mode-line-test--view nil nil nil nil width))))
    (should (string-suffix-p "1.7M in / 527K out"
                             (substring-no-properties line)))
    (should (string-match-p "model-with-a-long-name"
                            (substring-no-properties line)))
    (should (> (string-width line) width))))

(ert-deftest yeah-mode-line-journal-the-live-indicator-leads ()
  "The glyph and the elapsed time open the composed line."
  (let ((line (yeah-mode-line-test--line
               (yeah-mode-line-journal
                yeah-mode-line-test--view "⠋" "12s" nil nil 60))))
    (should (string-prefix-p "⠋ 12s  running"
                             (substring-no-properties line)))))

(ert-deftest yeah-mode-line-journal-the-switch-yields-to-flat ()
  "The journal hands a width only while the person keeps the NANO
composition on: with the switch off the surface reads the parts from
the left, exactly as a check does."
  (let ((view (list :session (list :model "provider/model")
                    :status (list :state 'running)
                    :usage (list :input 10 :output 2 :reported-p t)))
        (driver (list :ask (lambda (&rest _) t)
                      :steer (lambda (&rest _) t)
                      :cancel (lambda (&rest _) t)
                      :capabilities '(:ask :steer :cancel))))
    (dolist (on '(t nil))
      (let ((yeah-presentation-mode-line on)
            (journal (yeah-journal-open
                      driver
                      (yeah-ui-view
                       (list (list :type "user-message" :id 1
                                   :payload "hi")))
                      "*Yeah mode-line switch*")))
        (unwind-protect
            (with-current-buffer (yeah-journal-buffer journal)
              (let* ((result (yeah-journal--mode-line))
                     (text (substring-no-properties
                            (mapconcat (lambda (part)
                                         (if (stringp part) part ""))
                                       result ""))))
                (should (string-suffix-p "usage unknown" text))
                (should (equal (> (string-width text) 60) on))))
          (yeah-journal-close journal))))))

(ert-deftest yeah-mode-line-journal-the-model-yields-when-absent ()
  "A view without a model composes the state and the metrics alone."
  (let* ((view (list :session (list :model "")
                     :status (list :state 'running)
                     :usage (list :input 10 :output 2 :reported-p t)))
         (line (yeah-mode-line-test--line
                (yeah-mode-line-journal view nil nil nil nil 60))))
    (should (string-prefix-p "running" (substring-no-properties line)))
    (should (string-suffix-p "10 in / 2 out"
                             (substring-no-properties line)))
    (should (<= (string-width line) 60))))

(provide 'test-yeah-mode-line)
;;; test-yeah-mode-line.el ends here
