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

(defmacro yeah-mode-line-test--with-icons (glyph &rest body)
  "Run BODY with a displayable mock icon provider returning GLYPH."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'display-multi-font-p)
              (lambda (&optional _frame) t))
             ((symbol-function 'char-displayable-p)
              (lambda (_glyph) t))
             ((symbol-function 'yeah-faces--android-build-p)
              (lambda () nil))
             ((symbol-function 'yeah-faces--icon-provider)
              (lambda ()
                (lambda (_name &rest args)
                  (propertize ,glyph
                              'face (plist-get args :face)
                              'display '(raise 0))))))
     ,@body))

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


(ert-deftest yeah-mode-line-journal-state-carries-its-icon ()
  "A running state carries its decoration icon before the word, and the
icon rides the same semantic face the word rides."
  (yeah-mode-line-test--with-icons "I"
    (let* ((result (yeah-mode-line-journal yeah-mode-line-test--view))
           (text (mapconcat (lambda (part)
                              (if (stringp part) part ""))
                            result ""))
           (position (string-match-p "I running" text)))
      (should position)
      (should (equal (yeah-mode-line-test--faces text position)
                     '(yeah-faces-running)))
      (should (memq 'yeah-faces-running
                    (yeah-mode-line-test--faces
                     text (string-match-p "running" text)))))))

(ert-deftest yeah-mode-line-journal-waiting-carries-its-icon-and-road ()
  "The waiting state carries the watch icon, its questions and the road
that raises the view, all strong."
  (yeah-mode-line-test--with-icons "W"
    (let* ((view (list :session (list :model "provider/model")
                       :status (list :state 'awaiting-approval
                                     :pending-approval-count 2)
                       :usage (list :input 0 :output 0 :reported-p t)))
           (result (yeah-mode-line-journal view))
           (text (mapconcat (lambda (part)
                              (if (stringp part) part ""))
                            result ""))
           (position (string-match-p "awaiting-approval\u00b72" text)))
      (should position)
      (let ((map (get-text-property position 'keymap text)))
        (should (keymapp map))
        (should (eq (lookup-key map [mode-line mouse-1])
                    'yeah-approval-ui-raise))))))

(ert-deftest yeah-mode-line-journal-grants-carry-their-icon ()
  "A standing grant carries the shield icon before the count."
  (yeah-mode-line-test--with-icons "G"
    (let* ((grant (yeah-mode-line--grants 2))
           (text (substring-no-properties grant))
           (position (string-match-p "G grant\u00b72" text)))
      (should position)
      (should (equal (yeah-mode-line-test--faces grant position)
                     '(yeah-faces-pending))))))

(ert-deftest yeah-mode-line-journal-icons-yield-when-the-switch-says-never ()
  "With `yeah-icons' never no glyph rides the text."
  (let ((yeah-icons 'never))
    (yeah-mode-line-test--with-icons "I"
      (should (equal (substring-no-properties
                      (car (yeah-mode-line-test--words
                            (yeah-mode-line-journal
                             yeah-mode-line-test--view))))
                     "running")))))

(ert-deftest yeah-mode-line-journal-icons-yield-on-the-android-build ()
  "The Android build is never trusted with a decoration glyph: the walk
of 2026-12-23 saw boxes."
  (yeah-mode-line-test--with-icons "I"
    (cl-letf (((symbol-function 'yeah-faces--android-build-p)
               (lambda () t)))
      (should (equal (substring-no-properties
                      (car (yeah-mode-line-test--words
                            (yeah-mode-line-journal
                             yeah-mode-line-test--view))))
                     "running")))))

(ert-deftest yeah-mode-line-journal-a-state-that-names-no-kind-stays-quiet ()
  "The idle state names no decoration kind: it reads as text alone even
when the provider is at hand."
  (yeah-mode-line-test--with-icons "I"
    (let ((view (list :session (list :model "")
                      :status (list :state 'idle)
                      :usage (list :input 0 :output 0 :reported-p t))))
      (should (equal (substring-no-properties
                      (car (yeah-mode-line-test--words
                            (yeah-mode-line-journal view))))
                     "idle")))))

(ert-deftest yeah-mode-line-journal-icons-yield-without-a-provider ()
  "Without the Nerd Icons provider installed, the mode line reads as
text alone -- and the suite proves it by not mocking the provider."
  (should (equal (substring-no-properties
                  (car (yeah-mode-line-test--words
                        (yeah-mode-line-journal
                         yeah-mode-line-test--view))))
                 "running"))
  (should-not (get-text-property 0 'display
                                 (car (yeah-mode-line-test--words
                                       (yeah-mode-line-journal
                                        yeah-mode-line-test--view))))))

;;;; How far below the reading place the transcript goes (wave i262)

(ert-deftest yeah-mode-line-journal-takes-its-arguments-by-place ()
  "The arguments are positional and a new one rides last.  The arity
is the contract, pinned: an argument inserted in the middle -- the
defect the first attempt at this wave carried -- cannot pass unseen."
  (should (equal '(1 . 7) (func-arity 'yeah-mode-line-journal))))

(ert-deftest yeah-mode-line-below-names-the-lines-under-the-reading-place ()
  "A positive count is a word: an arrow where the display can be
trusted to draw one, the count in words elsewhere, and never an
arrow on the Android build.  Zero and nil name nothing, and the line
is the line of before."
  (cl-letf (((symbol-function 'char-displayable-p) (lambda (_glyph) t))
            ((symbol-function 'yeah-faces--android-build-p) (lambda () nil)))
    (let ((plain '("running" "model-with-a-long-name" "1.7M in / 527K out")))
      (should (equal (append '("running" "↓ 12") (cdr plain))
                     (yeah-mode-line-test--words
                      (yeah-mode-line-journal yeah-mode-line-test--view
                                              nil nil nil nil nil 12))))
      (cl-letf (((symbol-function 'yeah-faces--android-build-p)
                 (lambda () t)))
        (should (equal (append '("running" "12 below") (cdr plain))
                       (yeah-mode-line-test--words
                        (yeah-mode-line-journal yeah-mode-line-test--view
                                                nil nil nil nil nil 12)))))
      (dolist (none (list nil 0 -3))
        (should (equal plain
                       (yeah-mode-line-test--words
                        (yeah-mode-line-journal yeah-mode-line-test--view
                                                nil nil nil nil nil none))))))
    ;; With a width the word composes into the NANO line: the pulse
    ;; first, the count beside the state, the metrics at the edge.
    (let ((line (yeah-mode-line-test--line
                 (yeah-mode-line-journal yeah-mode-line-test--view
                                         nil nil nil nil 80 12))))
      (should (= 80 (string-width line)))
      (should (string-match-p "↓ 12" line))
      (should (string-suffix-p "1.7M in / 527K out" line)))))

(provide 'test-yeah-mode-line)
;;; test-yeah-mode-line.el ends here
