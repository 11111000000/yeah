;;; test-yeah-presentation.el --- ERT tests for yeah-presentation -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-faces)
(require 'yeah-journal)
(require 'yeah-presentation)
(require 'outline)

(defmacro yeah-presentation-test--with-display (displayable &rest body)
  "Run BODY with a display whose `char-displayable-p' answers DISPLAYABLE."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () nil))
             ((symbol-function 'char-displayable-p) (lambda (_glyph) ,displayable)))
     ,@body))

(defmacro yeah-presentation-test--on-android (&rest body)
  "Run BODY as the Android build, which is never trusted for glyphs."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t))
             ((symbol-function 'char-displayable-p) (lambda (_glyph) t)))
     ,@body))

(ert-deftest yeah-presentation-markers-default-to-on ()
  "Markers are on by default and have a Customize type."
  (should (eq (default-value 'yeah-presentation-markers) t))
  (should (get 'yeah-presentation-markers 'custom-type)))

(ert-deftest yeah-presentation-marker-off-is-the-identity ()
  "A nil setting returns nil: the stars stay the stars, byte for byte."
  (let ((yeah-presentation-markers nil))
    (should-not (yeah-presentation-marker 'user 1))
    (should-not (yeah-presentation-marker 'assistant 1))
    (should-not (yeah-presentation-marker 'tool 2))))

(ert-deftest yeah-presentation-marker-names-the-speakers ()
  "Speakers carry their own markers; machinery carries the machine marker."
  (yeah-presentation-test--with-display t
    (should (equal "»" (yeah-presentation-marker 'user 1)))
    (should (equal "●" (yeah-presentation-marker 'assistant 1)))
    (should (equal "▸" (yeah-presentation-marker 'tool 1)))
    (should (equal "▸" (yeah-presentation-marker 'reasoning 1)))))

(ert-deftest yeah-presentation-marker-keeps-the-level-readable ()
  "A machinery heading one level deeper indents its marker one column,
so the depth the stars counted is not lost to the paint."
  (yeah-presentation-test--with-display t
    (should (equal "▸" (yeah-presentation-marker 'tool 1)))
    (should (equal " ▸" (yeah-presentation-marker 'tool 2)))
    (should (equal "  ▸" (yeah-presentation-marker 'tool 3)))))

(ert-deftest yeah-presentation-marker-falls-back-to-stars-when-undrawable ()
  "A display that cannot draw the glyph keeps the literal stars."
  (yeah-presentation-test--with-display nil
    (should-not (yeah-presentation-marker 'user 1))
    (should-not (yeah-presentation-marker 'tool 2))))

(ert-deftest yeah-presentation-marker-stays-stars-on-the-android-build ()
  "The Android build is not trusted to say what it can draw: the walks
of 2026-12-23 and 2026-12-24 saw glyphless boxes, so the stars stay."
  (yeah-presentation-test--on-android
    (should-not (yeah-presentation-marker 'user 1))
    (should-not (yeah-presentation-marker 'assistant 1))
    (should-not (yeah-presentation-marker 'tool 2))))

(ert-deftest yeah-presentation-marker-allows-a-personal-glyph ()
  "A person may choose their own marker; an empty choice is the stars."
  (yeah-presentation-test--with-display t
    (let ((yeah-presentation-user-marker "λ"))
      (should (equal "λ" (yeah-presentation-marker 'user 1))))
    (let ((yeah-presentation-user-marker ""))
      (should-not (yeah-presentation-marker 'user 1)))))

(ert-deftest yeah-presentation-heading-keeps-the-text ()
  "The marker is paint, not text: the heading without properties is the
heading of the stars, and only the display property speaks the marker."
  (yeah-presentation-test--with-display t
    (let* ((plain (let ((yeah-presentation-markers nil))
                    (yeah-journal--heading-line
                     1 'default 'user "User" "14:32")))
           (marked (let ((yeah-presentation-markers t))
                     (yeah-journal--heading-line
                      1 'default 'user "User" "14:32"))))
      (should (equal "* User 14:32" (substring-no-properties plain)))
      (should (equal (substring-no-properties plain)
                     (substring-no-properties marked)))
      (should (equal "»" (get-text-property 0 'display marked)))
      (should-not (get-text-property 0 'display plain)))))

(ert-deftest yeah-presentation-marker-keeps-outline-navigation ()
  "The stars stay in the buffer, so outline navigation and folding keep
working exactly as they did before the paint."
  (yeah-presentation-test--with-display t
    (let* ((user (yeah-journal--heading-line
                  1 'default 'user "User"))
           (assistant (yeah-journal--heading-line
                       1 'default 'assistant "Yeah")))
      (with-temp-buffer
        (insert user "\n" assistant "\n")
        (outline-minor-mode 1)
        (goto-char (point-min))
        (should (outline-on-heading-p t))
        (should (equal "»" (get-text-property (point) 'display)))
        (outline-next-heading)
        (should (looking-at "\\* Yeah"))
        (should (equal "●" (get-text-property (point) 'display)))))))

(ert-deftest yeah-presentation-marker-marks-the-machinery ()
  "Tool, approval and activity headings carry the machine marker and the
machine property; their text keeps the stars the outline needs."
  (yeah-presentation-test--with-display t
    (let* ((tool (yeah-journal--render-tool
                  (list :tool "read" :state "done" :result "ok")))
           (approval (yeah-journal--render-approval
                      (list :action "read" :resource "/tmp/example"
                            :state "pending")))
           (activity (yeah-journal--render-activity
                      (list :children nil))))
      (dolist (text (list tool approval activity))
        (should (get-text-property 0 'yeah-journal-machine text)))
      (should (equal " ▸" (get-text-property 0 'display tool)))
      (should (equal " ▸" (get-text-property 0 'display approval)))
      (should (equal "▸" (get-text-property 0 'display activity)))
      (should (string-prefix-p "** read" (substring-no-properties tool)))
      (should (string-prefix-p "** Approval"
                               (substring-no-properties approval)))
      (should (string-prefix-p "* Activity"
                               (substring-no-properties activity)))
      (let ((yeah-presentation-markers nil))
        (dolist (text (list (yeah-journal--render-tool
                             (list :tool "read" :state "done"
                                   :result "ok"))
                            (yeah-journal--render-approval
                             (list :action "read" :state "pending"))
                            (yeah-journal--render-activity
                             (list :children nil))))
          (should-not (get-text-property 0 'display text)))))))

(provide 'test-yeah-presentation)
;;; test-yeah-presentation.el ends here

(defun yeah-presentation-test--faces (text)
  "Return every face name the face property at 0 of TEXT names."
  (let ((face (get-text-property 0 'face text)) (out nil))
    (while (consp face)
      (push (car face) out)
      (setq face (cdr face)))
    (when face (push face out))
    (nreverse out)))

(ert-deftest yeah-presentation-chips-and-counters-default-to-on ()
  "Both tool-line decorations are on by default and have Customize types."
  (should (eq (default-value 'yeah-presentation-chips) t))
  (should (eq (default-value 'yeah-presentation-counters) t))
  (should (get 'yeah-presentation-chips 'custom-type))
  (should (get 'yeah-presentation-counters 'custom-type)))

(ert-deftest yeah-presentation-chip-adds-the-box-and-keeps-the-text ()
  "A chipped status is the same text with the chip box merged under the
semantic face: the color stays semantic, the characters stay whole."
  (let ((plain (yeah-faces-status "done"))
        (chipped (yeah-faces-status "done" nil t)))
    (should (equal (substring-no-properties plain)
                   (substring-no-properties chipped)))
    (should (memq 'yeah-faces-success
                  (yeah-presentation-test--faces chipped)))
    (should (memq 'yeah-faces-chip
                  (yeah-presentation-test--faces chipped)))
    (should-not (memq 'yeah-faces-chip
                      (yeah-presentation-test--faces plain)))))

(ert-deftest yeah-presentation-tool-line-chip-is-paint-not-text ()
  "With counters off, the tool line reads the same with and without the
chip: only the face speaks."
  (let ((tool (list :tool "read" :state "done" :result "a\nb\nc")))
    (should (equal
             (substring-no-properties
              (let ((yeah-presentation-chips t)
                    (yeah-presentation-counters nil))
                (yeah-journal--render-tool tool)))
             (substring-no-properties
              (let ((yeah-presentation-chips nil)
                    (yeah-presentation-counters nil))
                (yeah-journal--render-tool tool)))))
    (let* ((text (let ((yeah-presentation-counters nil))
                   (yeah-journal--render-tool tool)))
           (pos (string-match-p "Done" text)))
      (should (memq 'yeah-faces-chip
                    (yeah-presentation-test--faces
                     (substring text pos (+ pos 4))))))))

(ert-deftest yeah-presentation-tool-line-counts-its-result ()
  "The folded summary says how much the result holds: the record's own
lines, singular and plural."
  (let ((text (yeah-journal--render-tool
               (list :tool "read" :state "done" :result "a\nb\nc"))))
    (should (string-match-p "· 3 lines" text)))
  (let ((text (yeah-journal--render-tool
               (list :tool "read" :state "done" :result "one"))))
    (should (string-match-p "· 1 line\\b" text)))
  (should-not (string-match-p "line"
                              (substring-no-properties
                               (yeah-journal--render-tool
                                (list :tool "read" :state "done"
                                      :result "")))))
  (should-not (string-match-p "line"
                              (substring-no-properties
                               (yeah-journal--render-tool
                                (list :tool "read" :state "done"))))))

(ert-deftest yeah-presentation-counter-counts-the-record-not-the-display ()
  "A result past its display bound still counts whole: the record is
the truth, the display truncates."
  (let* ((yeah-journal-tool-result-max-chars 10)
         (text (yeah-journal--render-tool
                (list :tool "read" :state "done"
                      :result "aaaa\nbbbb\ncccc"))))
    (should (string-match-p "characters elided" text))
    (should (string-match-p "· 3 lines" text))))

(ert-deftest yeah-presentation-counters-off-keep-todays-heading ()
  "With chips and counters off, the tool heading is the heading the
stars drew: marker, name, state, duration -- and nothing else.  The
marker still rides the display, the text keeps the stars."
  (yeah-presentation-test--with-display t
    (let ((yeah-presentation-chips nil)
          (yeah-presentation-counters nil))
      (let* ((text (yeah-journal--render-tool
                    (list :tool "read" :state "done"
                          :result "a\nb\nc")))
             (plain (substring-no-properties text)))
        (should (string-prefix-p "** read  Done" plain))
        (should-not (string-match-p "· " plain))
        (should (equal " ▸" (get-text-property 0 'display text)))))))

(provide 'test-yeah-presentation)
;;; test-yeah-presentation.el ends here

(ert-deftest yeah-presentation-margins-default-to-on-with-a-body ()
  "The reading margins are on by default and carry a body width."
  (should (eq (default-value 'yeah-presentation-margins) t))
  (should (= 100 (default-value 'yeah-presentation-body-width)))
  (should (get 'yeah-presentation-margins 'custom-type))
  (should (get 'yeah-presentation-body-width 'custom-type)))

(ert-deftest yeah-journal-margins-center-a-wide-graphic-window ()
  "A graphic window wide enough to spare the body gets equal margins."
  (let ((set nil))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda () t))
              ((symbol-function 'window-live-p) (lambda (&optional _) t))
              ((symbol-function 'window-total-width)
               (lambda (&optional _) 200))
              ((symbol-function 'set-window-margins)
               (lambda (_window left right) (setq set (cons left right)))))
      (yeah-journal--apply-margins)
      (should (equal set '(50 . 50))))))

(ert-deftest yeah-journal-margins-clear-when-narrow-or-tty-or-off ()
  "The narrow window, the terminal and the off toggle read edge to edge."
  (let ((set nil))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda () t))
              ((symbol-function 'window-live-p) (lambda (&optional _) t))
              ((symbol-function 'window-total-width)
               (lambda (&optional _) 106))
              ((symbol-function 'set-window-margins)
               (lambda (_window left right) (setq set (cons left right)))))
      (yeah-journal--apply-margins)
      (should (equal set '(0 . 0)))))
  (let ((set nil))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda () nil))
              ((symbol-function 'window-live-p) (lambda (&optional _) t))
              ((symbol-function 'set-window-margins)
               (lambda (_window left right) (setq set (cons left right)))))
      (yeah-journal--apply-margins)
      (should (equal set '(0 . 0)))))
  (let ((set nil) (yeah-presentation-margins nil))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda () t))
              ((symbol-function 'window-live-p) (lambda (&optional _) t))
              ((symbol-function 'set-window-margins)
               (lambda (_window left right) (setq set (cons left right)))))
      (yeah-journal--apply-margins)
      (should (equal set '(0 . 0))))))

(ert-deftest yeah-journal-mode-installs-the-margin-hook ()
  "The margins follow the window configuration of the journal."
  (with-temp-buffer
    (yeah-journal-mode)
    (should (memq #'yeah-journal--apply-margins
                  (buffer-local-value
                   'window-configuration-change-hook (current-buffer))))))

(defun yeah-presentation-test--line-face (text line)
  "Return the face list at the start of LINE in the diffified TEXT."
  (let ((pos (string-search line text)))
    (yeah-presentation-test--faces (substring text pos (+ pos 2)))))

(ert-deftest yeah-presentation-blocks-and-diffs-default-to-on ()
  "Both body decorations are on by default and have Customize types."
  (should (eq (default-value 'yeah-presentation-blocks) t))
  (should (eq (default-value 'yeah-presentation-diffs) t))
  (should (get 'yeah-presentation-blocks 'custom-type))
  (should (get 'yeah-presentation-diffs 'custom-type)))

(ert-deftest yeah-presentation-diff-p-needs-the-structure-of-a-diff ()
  "A hunk header or a diff command names a diff; a plus in a log
does not, because a log that talks about additions is not an
addition."
  (should (yeah-journal--diff-p "@@ -1,2 +1,2 @@\n x\n+added"))
  (should (yeah-journal--diff-p "diff --git a/x b/x\n--- a/x\n+++ b/x"))
  (should-not (yeah-journal--diff-p "+ a log line\n- another log line"))
  (should-not (yeah-journal--diff-p nil))
  (should-not (yeah-journal--diff-p "")))

(ert-deftest yeah-presentation-diffify-paints-the-structured-lines ()
  "Added, removed and hunk lines take their faces; the file headers
and the context lines keep the face they were given; the characters
stay whole."
  (let* ((source "@@ -1,2 +1,2 @@\n context\n+added\n-removed\n+++ b/x\n--- a/x")
         (text (yeah-journal--diffify source)))
    (should (equal source (substring-no-properties text)))
    (should (memq 'yeah-faces-diff-hunk
                  (yeah-presentation-test--line-face text "@@")))
    (should (memq 'yeah-faces-diff-added
                  (yeah-presentation-test--line-face text "+a")))
    (should (memq 'yeah-faces-diff-removed
                  (yeah-presentation-test--line-face text "-r")))
    (should-not (memq 'yeah-faces-diff-added
                      (yeah-presentation-test--line-face text "++")))
    (should-not (memq 'yeah-faces-diff-removed
                      (yeah-presentation-test--line-face text "--")))
    (should-not (memq 'yeah-faces-diff-added
                      (yeah-presentation-test--line-face text " c")))
    ;; The paint is a copy and the characters are whole.
    ))

(ert-deftest yeah-presentation-diffify-off-returns-the-text-unpainted ()
  "With the toggle off the diff keeps the plain output face."
  (let* ((source "@@ -1,2 +1,2 @@\n+added")
         (text (let ((yeah-presentation-diffs nil))
                 (yeah-journal--diffify source))))
    (should (equal source text))
    (should (eq source text))))

(ert-deftest yeah-presentation-tool-output-wears-block-and-diff-faces ()
  "The body of a tool result draws as a block, and a diff result
paints its lines -- the characters are the same either way."
  (let* ((diff "@@ -1,1 +1,1 @@\n-old\n+new")
         (tool (list :tool "edit" :state "done" :result diff))
         (text (yeah-journal--render-tool tool))
         (pos (string-search "+new" text)))
    (should (memq 'yeah-faces-diff-added
                  (yeah-presentation-test--faces (substring text pos (+ pos 4)))))
    (should (memq 'yeah-faces-block
                  (yeah-presentation-test--faces (substring text pos (+ pos 4)))))
    (let ((plain (let ((yeah-presentation-blocks nil)
                       (yeah-presentation-diffs nil))
                   (yeah-journal--render-tool tool))))
      (should (equal (substring-no-properties text)
                     (substring-no-properties plain)))
      (let ((pos (string-search "+new" plain)))
        (should-not (memq 'yeah-faces-block
                          (yeah-presentation-test--faces
                           (substring plain pos (+ pos 4)))))
        (should-not (memq 'yeah-faces-diff-added
                          (yeah-presentation-test--faces
                           (substring plain pos (+ pos 4)))))))))

(ert-deftest yeah-presentation-non-diff-output-stays-plain ()
  "A result with no structure of a diff paints no line: a log stays
a log."
  (let* ((text (yeah-journal--render-tool
                (list :tool "run" :state "done" :result "+ a log line")))
         (pos (string-search "+ a log line" text)))
    (should (memq 'yeah-faces-block
                  (yeah-presentation-test--faces
                   (substring text pos (+ pos 2)))))
    (should-not (memq 'yeah-faces-diff-added
                      (yeah-presentation-test--faces
                       (substring text pos (+ pos 2)))))))
