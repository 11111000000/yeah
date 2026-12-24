;;; test-yeah-presentation-typography.el --- ERT tests for the type of prose -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'subr-x)
(require 'yeah-faces)
(require 'yeah-presentation-typography)

(defconst yeah-presentation-typography-test--sample
  "# Title\nWords with `code` inside.\n\n## Second\n> quoted\n\n```elisp\n#+ not a heading\n(+ 1 2)\n```\n    indented\n| a | b |\nlast"
  "A message that carries every shape the pass knows.")

(defmacro yeah-presentation-typography-test--on-display
    (graphic multi-font android &rest body)
  "Run BODY on a display whose three answers are GRAPHIC, MULTI-FONT, ANDROID."
  (declare (indent 3))
  `(cl-letf (((symbol-function 'display-graphic-p)
              (lambda (&optional _frame) ,graphic))
             ((symbol-function 'display-multi-font-p)
              (lambda (&optional _frame) ,multi-font))
             ((symbol-function 'yeah-faces--android-build-p)
              (lambda () ,android)))
     ,@body))

(defmacro yeah-presentation-typography-test--desktop (&rest body)
  "Run BODY on a graphic display with more than one font, not the phone."
  (declare (indent 0))
  `(yeah-presentation-typography-test--on-display t t nil ,@body))

(defun yeah-presentation-typography-test--faces (string position)
  "Return the faces STRING carries at POSITION, without the nil marker.
`add-face-text-property' writes a leading nil into a face list it
built; the display ignores it, and so does this reader."
  (delq nil (ensure-list (get-text-property position 'face string))))

(defun yeah-presentation-typography-test--last-of (string needle)
  "Return the position of the last character of the first NEEDLE in STRING."
  (let ((position (string-match (regexp-quote needle) string)))
    (should position)
    (+ position (length needle) -1)))

(defun yeah-presentation-typography-test--line-start (string position)
  "Return the position where the line of POSITION starts in STRING."
  (let ((start position))
    (while (and (> start 0) (not (eq (aref string (1- start)) ?\n)))
      (setq start (1- start)))
    start))

(defun yeah-presentation-typography-test--carries (string property value)
  "Return non-nil when a character of STRING carries VALUE of PROPERTY."
  (cl-some (lambda (position)
             (if (memq value '(nil t))
                 (not (eq (get-text-property position property string) value))
               (memq value (ensure-list (get-text-property position property
                                                           string)))))
           (number-sequence 0 (1- (length string)))))

(ert-deftest yeah-presentation-typography-is-on-by-default-and-each-part-yields ()
  "Every switch is on by default and every one has a Customize type."
  (dolist (setting '(yeah-presentation-typography
                     yeah-presentation-prose-pitch
                     yeah-presentation-headings
                     yeah-presentation-quotes
                     yeah-presentation-code
                     yeah-presentation-line-spacing))
    (should (default-value setting))
    (should (get setting 'custom-type))))

(ert-deftest yeah-presentation-typography-off-is-the-identity ()
  "A nil master switch answers the text it was given, properties included.
This is the contract a person with a mode of their own relies on."
  (yeah-presentation-typography-test--desktop
    (let ((yeah-presentation-typography nil))
      (let ((typed (yeah-presentation-typography-body
                    yeah-presentation-typography-test--sample)))
        (should (equal typed yeah-presentation-typography-test--sample))
        (should-not (yeah-presentation-typography-test--carries typed 'face nil))
        (should-not (yeah-presentation-typography-test--carries
                     typed 'yeah-presentation-typography-heading nil))))))

(ert-deftest yeah-presentation-typography-never-changes-a-character ()
  "The pass adds faces to a copy: the words stay, and the text the
projection holds is not touched."
  (yeah-presentation-typography-test--desktop
    (let* ((sample yeah-presentation-typography-test--sample)
           (typed (yeah-presentation-typography-body sample)))
      (should-not (eq typed sample))
      (should (equal (substring-no-properties typed) sample))
      (should-not (yeah-presentation-typography-test--carries sample 'face nil))
      (should-not (yeah-presentation-typography-test--carries
                   sample 'yeah-presentation-typography-heading nil)))))

(ert-deftest yeah-presentation-typography-prose-takes-the-second-font ()
  "Where the display has a second font, the words of the prose read in it."
  (yeah-presentation-typography-test--desktop
    (let ((typed (yeah-presentation-typography-body
                  yeah-presentation-typography-test--sample)))
      (dolist (words '("Words" "inside." "last"))
        (should (memq 'yeah-faces-prose
                      (yeah-presentation-typography-test--faces
                       typed (yeah-presentation-typography-test--last-of
                              typed words))))))))

(ert-deftest yeah-presentation-typography-code-keeps-the-fixed-pitch ()
  "Inline code, a fenced block, an indented line and a row of a table
have their shape in the fixed pitch: the prose never reaches them, and
a line of hashes inside a fence is code, not a heading."
  (yeah-presentation-typography-test--desktop
    (let ((typed (yeah-presentation-typography-body
                  yeah-presentation-typography-test--sample)))
      (let ((code (yeah-presentation-typography-test--last-of typed "code")))
        (should (memq 'yeah-faces-code
                      (yeah-presentation-typography-test--faces typed code)))
        (should-not (memq 'yeah-faces-prose
                          (yeah-presentation-typography-test--faces typed code))))
      (dolist (words '("not a heading" "(+ 1 2)" "indented" "| a |"))
        (let ((position (yeah-presentation-typography-test--last-of typed words)))
          (should-not (memq 'yeah-faces-prose
                            (yeah-presentation-typography-test--faces
                             typed position)))
          (should-not (memq 'yeah-faces-prose-heading-1
                            (yeah-presentation-typography-test--faces
                             typed position))))))))

(ert-deftest yeah-presentation-typography-prose-has-no-second-font-elsewhere ()
  "A text terminal, the Android build and a frame with one font keep
the default type: the pitch is a promise only a second font can keep."
  (dolist (display '((nil nil nil) (t t t) (t nil nil) (nil t nil)))
    (yeah-presentation-typography-test--on-display
        (nth 0 display) (nth 1 display) (nth 2 display)
      (should-not (yeah-presentation-typography-test--carries
                   (yeah-presentation-typography-body
                    yeah-presentation-typography-test--sample)
                   'face 'yeah-faces-prose)))))

(ert-deftest yeah-presentation-typography-pitch-yields-to-its-switch ()
  "A person who wants one font keeps one font on a display that has two."
  (yeah-presentation-typography-test--desktop
    (let ((yeah-presentation-prose-pitch nil))
      (should-not (yeah-presentation-typography-test--carries
                   (yeah-presentation-typography-body
                    yeah-presentation-typography-test--sample)
                   'face 'yeah-faces-prose)))))

(ert-deftest yeah-presentation-typography-headings-stand-by-their-level ()
  "One hash is the first level, two the second, four and more the third:
the hashes dim, the title takes its face, and the line carries the
marker the settle step will find."
  (yeah-presentation-typography-test--desktop
    (let* ((text "# One\n## Two\n  ### Three\n#### Four\n#not a heading")
           (typed (yeah-presentation-typography-body text)))
      (cl-flet ((check (title face marker)
                  (let* ((end (yeah-presentation-typography-test--last-of
                               typed title))
                         (title-start (- end (length title) -1))
                         (line (yeah-presentation-typography-test--line-start
                                typed end)))
                    (should (eq (get-text-property end
                                                   'yeah-presentation-typography-heading
                                                   typed)
                                marker))
                    (should (memq face
                                  (yeah-presentation-typography-test--faces
                                   typed end)))
                    (should-not (memq 'yeah-faces-metadata
                                      (yeah-presentation-typography-test--faces
                                       typed title-start)))
                    (should (memq 'yeah-faces-metadata
                                  (yeah-presentation-typography-test--faces
                                   typed line))))))
        (check "One" 'yeah-faces-prose-heading-1 1)
        (check "Two" 'yeah-faces-prose-heading-2 2)
        (check "Three" 'yeah-faces-prose-heading-3 3)
        (check "Four" 'yeah-faces-prose-heading-3 3))
      ;; a line without a space after its hashes is a sentence
      (should-not (get-text-property
                   (yeah-presentation-typography-test--last-of typed "#not a heading")
                   'yeah-presentation-typography-heading typed)))))

(ert-deftest yeah-presentation-typography-headings-yield-to-their-switch ()
  "With the headings off the line stays as it was written, marker and all."
  (yeah-presentation-typography-test--desktop
    (let ((yeah-presentation-headings nil))
      (let ((typed (yeah-presentation-typography-body
                    yeah-presentation-typography-test--sample)))
        (should-not (yeah-presentation-typography-test--carries
                     typed 'face 'yeah-faces-prose-heading-1))
        (should-not (yeah-presentation-typography-test--carries
                     typed 'yeah-presentation-typography-heading nil))))))

(ert-deftest yeah-presentation-typography-quotations-lean ()
  "The marker of a quotation dims and its words lean, nested or not."
  (yeah-presentation-typography-test--desktop
    (let ((typed (yeah-presentation-typography-body "> quoted\n> > nested")))
      (should (memq 'yeah-faces-metadata
                    (yeah-presentation-typography-test--faces typed 0)))
      (should (memq 'yeah-faces-metadata
                    (yeah-presentation-typography-test--faces
                     typed (yeah-presentation-typography-test--last-of typed "> >"))))
      (dolist (words '("quoted" "nested"))
        (should (memq 'yeah-faces-prose-quote
                      (yeah-presentation-typography-test--faces
                       typed (yeah-presentation-typography-test--last-of typed words))))))))

(ert-deftest yeah-presentation-typography-quotations-yield-to-their-switch ()
  (yeah-presentation-typography-test--desktop
    (let ((yeah-presentation-quotes nil))
      (should-not (yeah-presentation-typography-test--carries
                   (yeah-presentation-typography-body "> quoted")
                   'face 'yeah-faces-prose-quote)))))

(ert-deftest yeah-presentation-typography-code-faces-yield-to-their-switch ()
  "With the code faces off no span takes the face of code and no fence
dims -- and the code still keeps the fixed pitch."
  (yeah-presentation-typography-test--desktop
    (let ((yeah-presentation-code nil))
      (let ((typed (yeah-presentation-typography-body
                    yeah-presentation-typography-test--sample)))
        (should-not (yeah-presentation-typography-test--carries
                     typed 'face 'yeah-faces-code))
        (should-not (memq 'yeah-faces-metadata
                          (yeah-presentation-typography-test--faces
                           typed (string-match "```elisp" typed))))
        (should-not (memq 'yeah-faces-prose
                          (yeah-presentation-typography-test--faces
                           typed (yeah-presentation-typography-test--last-of
                                  typed "code"))))))))

(ert-deftest yeah-presentation-typography-settle-keeps-the-height-of-a-typed-heading ()
  "The Markdown adapter painted a heading with a face of its own: on a
line this pass typed, that face goes; on every other line it stays, and
the text stays everywhere."
  (with-temp-buffer
    (insert (yeah-presentation-typography-body "# Plan\nplain words"))
    (let ((plain-start (string-match "plain words" (buffer-string))))
      ;; the adapter paints two lines: a typed heading and a plain one
      (put-text-property (point-min) plain-start 'font-lock-face
                         'markdown-header-face-1)
      (put-text-property plain-start (point-max) 'font-lock-face
                         'markdown-header-face-2)
      (let ((plain (buffer-substring-no-properties (point-min) (point-max))))
        (yeah-presentation-typography-settle-region (point-min) (point-max))
        (should (equal (buffer-substring-no-properties (point-min) (point-max))
                       plain))
        (should-not (get-text-property (point-min) 'font-lock-face))
        ;; a line that is not a typed heading keeps the paint of the adapter
        (should (eq (get-text-property plain-start 'font-lock-face)
                    'markdown-header-face-2))))))

(ert-deftest yeah-presentation-typography-settle-drops-only-the-heading-faces-of-a-list ()
  "A list of faces keeps every member but the Markdown heading."
  (with-temp-buffer
    (insert (yeah-presentation-typography-body "# Plan"))
    (put-text-property (point-min) (point-max) 'face
                       '(markdown-header-face-1 yeah-faces-prose))
    (yeah-presentation-typography-settle-region (point-min) (point-max))
    (should (equal (buffer-substring-no-properties (point-min) (point-max))
                   "# Plan"))
    (should-not (memq 'markdown-header-face-1
                      (ensure-list (get-text-property (point-min) 'face))))
    (should (memq 'yeah-faces-prose
                  (ensure-list (get-text-property (point-min) 'face))))))

(ert-deftest yeah-presentation-typography-settle-touches-what-it-did-not-type ()
  "Without the marker of this pass the paint of the adapter is not ours
to remove."
  (with-temp-buffer
    (insert "# Plan\n")
    (put-text-property (point-min) (point-max) 'font-lock-face
                       'markdown-header-face-1)
    (yeah-presentation-typography-settle-region (point-min) (point-max))
    (should (eq (get-text-property (point-min) 'font-lock-face)
                'markdown-header-face-1))))

(ert-deftest yeah-presentation-typography-line-spacing-follows-display-and-switch ()
  "The lines breathe on a graphic display while the type is on, and
only there."
  (yeah-presentation-typography-test--desktop
    (should (equal yeah-presentation-line-spacing
                   (yeah-presentation-typography-line-spacing)))
    (let ((yeah-presentation-typography nil))
      (should-not (yeah-presentation-typography-line-spacing)))
    (let ((yeah-presentation-line-spacing nil))
      (should-not (yeah-presentation-typography-line-spacing))))
  (yeah-presentation-typography-test--on-display nil t nil
    (should-not (yeah-presentation-typography-line-spacing))))

(provide 'test-yeah-presentation-typography)
;;; test-yeah-presentation-typography.el ends here
