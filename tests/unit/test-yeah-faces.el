;;; test-yeah-faces.el --- ERT tests for yeah-faces -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-faces)

(defconst yeah-faces-test--semantic-faces
  '(yeah-faces-user-heading
    yeah-faces-assistant-heading
    yeah-faces-metadata
    yeah-faces-dimmed
    yeah-faces-tool-name
    yeah-faces-pending
    yeah-faces-running
    yeah-faces-success
    yeah-faces-warning
    yeah-faces-error
    yeah-faces-code
    yeah-faces-output
    yeah-faces-key-hint
    yeah-faces-button
    yeah-faces-prose
    yeah-faces-prose-heading-1
    yeah-faces-prose-heading-2
    yeah-faces-prose-heading-3
    yeah-faces-prose-quote))

(defmacro yeah-faces-test--with-mock-icons (glyph &rest body)
  "Run BODY with a displayable mock icon provider returning GLYPH."
  (declare (indent 1))
  `(cl-letf (((symbol-function 'display-multi-font-p) (lambda () t))
             ((symbol-function 'char-displayable-p) (lambda (_glyph) t))
             ((symbol-function 'yeah-faces--icon-provider)
              (lambda ()
                (lambda (_name &rest args)
                  (propertize ,glyph
                              'face (plist-get args :face)
                              'display '(raise 0))))))
     ,@body))

(ert-deftest yeah-faces-icons-defaults-to-auto ()
  "Icons are opportunistic by default and have a Customize type."
  (should (eq (default-value 'yeah-icons) 'auto))
  (should (get 'yeah-icons 'custom-type)))

(ert-deftest yeah-faces-icon-auto-stays-text-on-the-android-build ()
  "The Android font fallback answers `char-displayable-p' for
private-use glyphs it draws as empty boxes -- the phone walk of
2026-12-23 saw unreadable marks beside every touch button.  `auto'
answers text there until the display carries the bundled decoration
family by name (the ready-build case is
`yeah-faces-icon-auto-decorates-a-ready-android-build'); only
`always', the person's verified opt-in, keeps the icon unasked."
  (yeah-faces-test--with-mock-icons "Z"
    (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t)))
      (let ((yeah-icons 'auto))
        (should (equal "Send"
                       (substring-no-properties
                        (yeah-faces-label 'success "Send" "Z")))))
      (let ((yeah-icons 'always))
        (should (equal "Z Send"
                       (substring-no-properties
                        (yeah-faces-label 'success "Send" "Z"))))))))

(ert-deftest yeah-faces-icon-auto-uses-icons-where-trust-is-possible ()
  "Off the Android build a display that says a glyph is displayable
is believed: `auto' keeps the decoration it promised."
  (yeah-faces-test--with-mock-icons "Z"
    (let ((yeah-icons 'auto))
      (should (equal "Z Send"
                     (substring-no-properties
                      (yeah-faces-label 'success "Send" "Z")))))))

(ert-deftest yeah-faces-icon-auto-on-android-asks-the-bundled-font ()
  "On the port `auto' decorates when the display carries the bundled
decoration family by name -- the APK ships Symbols Nerd Font Mono and
the fork registers it, so the blanket refusal of the build predates
the font.  Without the family the text stands alone."
  (yeah-faces-test--with-mock-icons "Z"
    (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t))
              ((symbol-function 'font-family-list)
               (lambda (&optional _d) (list yeah-faces--icon-font-family))))
      (let ((yeah-icons 'auto))
        (should (equal "Z Send"
                       (substring-no-properties
                        (yeah-faces-label 'success "Send"))))))
    (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t))
              ((symbol-function 'font-family-list)
               (lambda (&optional _d) '("DejaVu Sans"))))
      (let ((yeah-icons 'auto))
        (should (equal "Send"
                       (substring-no-properties
                        (yeah-faces-label 'success "Send"))))))))

(ert-deftest yeah-faces-all-semantic-faces-inherit-without-colors ()
  "Every semantic face inherits standard styling on light and dark frames."
  (dolist (background '(light dark))
    (let ((frame-background-mode background))
      (dolist (face yeah-faces-test--semantic-faces)
        (should (facep face))
        (let* ((definition (get face 'face-defface-spec))
               (selected (face-spec-choose definition)))
          (should definition)
          (should (plist-get selected :inherit))
          (should-not (plist-get selected :foreground))
          (should-not (plist-get selected :background))
          (should-not (plist-get selected :color)))))))

(ert-deftest yeah-faces-icon-provider-tries-the-optional-feature ()
  "The icon adapter asks for nerd-icons and tolerates its absence."
  (let ((real-featurep (symbol-function 'featurep))
        (real-require (symbol-function 'require))
        requested)
    (cl-letf (((symbol-function 'featurep)
               (lambda (feature &optional subfeature)
                 (if (eq feature 'nerd-icons)
                     nil
                   (funcall real-featurep feature subfeature))))
              ((symbol-function 'require)
               (lambda (feature &optional filename noerror)
                 (if (eq feature 'nerd-icons)
                     (progn
                       (setq requested feature)
                       nil)
                   (funcall real-require feature filename noerror)))))
      (should-not (yeah-faces--icon-provider))
      (should (eq requested 'nerd-icons)))))

(ert-deftest yeah-faces-label-has-text-without-icon-package ()
  "A missing icon package leaves a complete propertized text label."
  (let ((yeah-icons 'auto))
    (cl-letf (((symbol-function 'display-multi-font-p) (lambda () t))
              ((symbol-function 'yeah-faces--icon-provider) (lambda () nil)))
      (let ((rendered (yeah-faces-label 'user "Пользователь")))
        (should (equal (substring-no-properties rendered) "Пользователь"))
        (should (eq (get-text-property 0 'face rendered)
                    'yeah-faces-user-heading))
        (should (equal (get-text-property 0 'help-echo rendered)
                       "Пользователь"))))))

(ert-deftest yeah-faces-pressable-answers-the-guarded-drag ()
  "The pressed thing binds the guarded drag road, and the guard bites.
A stylus tap slides between press and release, and the port
delivers the slide as a drag (the walk of 2026-12-26): a release
that stayed on the stage fires, a release that left runs nothing,
and the press answers with a no-op the touch road counts, so a tap
that slides walks the mouse-drag road and the swipe still grants
nothing blind (the walk of 2026-12-27)."
  (let* ((fired nil)
         (stage (yeah-faces-pressable
                 "Разрешить" (lambda () (setq fired t))))
         (keymap (get-text-property 0 'keymap stage)))
    (should (keymapp keymap))
    (should (lookup-key keymap [drag-mouse-1]))
    (should (lookup-key keymap [drag-mouse-3]))
    ;; The press feeds the touch road and fires nothing: the road
    ;; counts the binding (a command without the `ignored-mouse-command'
    ;; property, exactly what touch-screen.el reads at the touch begin),
    ;; and a swipe that began on the stage must not grant what the
    ;; person only meant to scroll past (the walk of 2026-12-23).
    (let ((press (lookup-key keymap [down-mouse-1])))
      (should press)
      (should (commandp press))
      (should-not (and (symbolp press)
                       (get press 'ignored-mouse-command)))
      (should-not fired)
      (funcall press)
      (should-not fired))
    (with-temp-buffer
      (let ((inhibit-read-only t))
        (insert "outside " stage " outside"))
      ;; The positions wear the shape `event-end' returns: window,
      ;; buffer point, the x-y pair, and the rest of the fields.
      (let* ((on (list (selected-window) 10 '(1 . 1)
                       nil nil nil nil nil nil nil nil))
             (off (list (selected-window) 1 '(1 . 1)
                        nil nil nil nil nil nil nil nil))
             (drag (lookup-key keymap [drag-mouse-3])))
        (funcall drag (list 'drag-mouse-3 off on))
        (should fired)
        (setq fired nil)
        (funcall drag (list 'drag-mouse-3 on off))
        (should-not fired)))))

(ert-deftest yeah-faces-label-uses-a-mock-icon-provider ()
  "A displayable provider icon decorates rather than replaces the label."
  (let ((yeah-icons 'auto))
    (yeah-faces-test--with-mock-icons "●"
      (let ((rendered (yeah-faces-label 'assistant "Ассистент")))
        (should (equal (substring-no-properties rendered) "● Ассистент"))
        (should (equal (get-text-property 0 'display rendered) '(raise 0)))
        (should (eq (get-text-property (1- (length rendered)) 'face rendered)
                    'yeah-faces-assistant-heading))
        (should (equal (get-text-property 0 'help-echo rendered)
                       "Ассистент"))))))

(ert-deftest yeah-faces-never-does-not-probe-icon-provider ()
  "The never setting avoids optional package and display probing."
  (let ((yeah-icons 'never))
    (cl-letf (((symbol-function 'display-multi-font-p)
               (lambda () (error "display must not be probed")))
              ((symbol-function 'yeah-faces--icon-provider)
               (lambda () (error "provider must not be loaded"))))
      (should (equal (substring-no-properties
                      (yeah-faces-label 'tool "Чтение"))
                     "Чтение")))))

(ert-deftest yeah-faces-second-font-needs-a-display-that-can-be-trusted ()
  "The prose takes a second font only where the display has one and its
fallback can be trusted: a text terminal, a frame with one font and the
Android build -- whose fallback boxes a missing letter -- answer nil."
  (cl-letf (((symbol-function 'display-graphic-p)
             (lambda (&optional _frame) t))
            ((symbol-function 'display-multi-font-p)
             (lambda (&optional _frame) t))
            ((symbol-function 'yeah-faces--android-build-p) (lambda () nil)))
    (should (yeah-faces-second-font-p))
    (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t)))
      (should-not (yeah-faces-second-font-p)))
    (cl-letf (((symbol-function 'display-multi-font-p)
               (lambda (&optional _frame) nil)))
      (should-not (yeah-faces-second-font-p)))
    (cl-letf (((symbol-function 'display-graphic-p)
               (lambda (&optional _frame) nil)))
      (should-not (yeah-faces-second-font-p)))))

(ert-deftest yeah-faces-terminal-display-falls-back-to-text ()
  "A display without multiple fonts never loads the icon provider."
  (let ((yeah-icons 'auto))
    (cl-letf (((symbol-function 'display-multi-font-p) (lambda () nil))
              ((symbol-function 'yeah-faces--icon-provider)
               (lambda () (error "provider must not be loaded"))))
      (should (equal (substring-no-properties
                      (yeah-faces-label 'user "Пользователь"))
                     "Пользователь")))))

(ert-deftest yeah-faces-nondisplayable-glyph-falls-back-to-text ()
  "A glyph rejected by char-displayable-p is not inserted."
  (let ((yeah-icons 'auto))
    (cl-letf (((symbol-function 'display-multi-font-p) (lambda () t))
              ((symbol-function 'char-displayable-p) (lambda (_glyph) nil))
              ((symbol-function 'yeah-faces--icon-provider)
               (lambda ()
                 (lambda (_name &rest _args) "\xeb99"))))
      (should (equal (substring-no-properties
                      (yeah-faces-status 'running "Выполняется"))
                     "Выполняется")))))

(ert-deftest yeah-faces-label-empty-values-have-readable-fallbacks ()
  "Nil, empty and whitespace labels never become icon-only strings."
  (let ((yeah-icons 'never))
    (dolist (label '(nil "" " \t\n"))
      (should (equal (substring-no-properties
                      (yeah-faces-label 'user label))
                     "User")))
    (let ((unknown (yeah-faces-label 'future-kind nil)))
      (should (equal (substring-no-properties unknown) "Future Kind"))
      (should (eq (get-text-property 0 'face unknown) 'default)))
    (should (equal (substring-no-properties
                    (yeah-faces-label 'assistant nil 'never))
                   "Assistant"))))

(ert-deftest yeah-faces-literal-icon-can-be-suppressed-per-call ()
  "The per-call never override retains the label without decoration."
  (let ((yeah-icons 'auto))
    (cl-letf (((symbol-function 'display-multi-font-p) (lambda () t))
              ((symbol-function 'char-displayable-p) (lambda (_glyph) t)))
      (should (equal (substring-no-properties
                      (yeah-faces-label 'code "Код" 'never))
                     "Код")))))

(ert-deftest yeah-faces-status-covers-run-and-tool-states ()
  "Known states retain explicit text and map to their semantic faces."
  (let ((yeah-icons 'never))
    (dolist (case '((pending "Pending" yeah-faces-pending)
                    (awaiting-tool "Awaiting Tool" yeah-faces-running)
                    (completed "Completed" yeah-faces-success)
                    (cancelled "Cancelled" yeah-faces-warning)
                    (failed "Failed" yeah-faces-error)
                    (future-state "Future State" yeah-faces-metadata)
                    (nil "Unknown" yeah-faces-metadata)))
      (let ((rendered (yeah-faces-status (nth 0 case))))
        (should (equal (substring-no-properties rendered) (nth 1 case)))
        (should (eq (get-text-property 0 'face rendered) (nth 2 case)))
        (should (equal (get-text-property 0 'help-echo rendered)
                       (format "State: %s" (nth 1 case))))))))

(ert-deftest yeah-faces-status-empty-label-keeps-state-text ()
  "An empty override cannot erase the status."
  (let ((yeah-icons 'never))
    (should (equal (substring-no-properties (yeah-faces-status 'done ""))
                   "Done"))
    (should (equal (substring-no-properties (yeah-faces-status nil " \t"))
                   "Unknown"))))

(ert-deftest yeah-faces-registry-names-the-header-verbs ()
  "The close and refresh verbs of a header read from the registry.
The mobile header buttons dress these two kinds through
`yeah-faces-icon', so the entry alone names the glyph; a surface may
not.  The falsifier: delete either :icon and this test fails without
any font, because it reads the registry, not the rendered glyph."
  (dolist (case '((close "Close" "nf-cod-close")
                  (refresh "Refresh" "nf-cod-refresh")))
    (let* ((kind (car case))
           (spec (yeah-faces--kind-spec kind)))
      (should (equal (plist-get spec :label) (nth 1 case)))
      (should (equal (plist-get spec :icon) (nth 2 case)))
      (should (facep (plist-get spec :face))))))

(ert-deftest yeah-faces-status-with-mock-icon-still-has-state-text ()
  "Color and an icon are never the only status indicators."
  (let ((yeah-icons 'auto))
    (yeah-faces-test--with-mock-icons "✓"
      (let ((rendered (yeah-faces-status 'success "Готово")))
        (should (equal (substring-no-properties rendered) "✓ Готово"))
        (should (eq (get-text-property (1- (length rendered)) 'face rendered)
                    'yeah-faces-success))
        (should (equal (get-text-property 0 'help-echo rendered)
                       "State: Готово"))))))

(ert-deftest yeah-faces-metadata-is-narrow-and-cyrillic-safe ()
  "Metadata truncates by display width and keeps the full text in help."
  (let ((rendered (yeah-faces-metadata
                   "  session-42\nМодель: русский текст  " 12)))
    (should (<= (string-width rendered) 12))
    (should (string-suffix-p "…" (substring-no-properties rendered)))
    (should (equal (get-text-property 0 'help-echo rendered)
                   "session-42 Модель: русский текст"))
    (should (eq (get-text-property 0 'face rendered) 'yeah-faces-metadata))
    (should-not (string-match-p "[\n\r]" rendered))))

(ert-deftest yeah-faces-metadata-empty-and-unbounded-cases ()
  "Unbounded metadata keeps Cyrillic text and empty metadata has a label."
  (should (equal (substring-no-properties
                  (yeah-faces-metadata "Модель: тест"))
                 "Модель: тест"))
  (should (equal (substring-no-properties (yeah-faces-metadata " \n"))
                 "Details"))
  (should-error (yeah-faces-metadata "x" 0) :type 'user-error))

(ert-deftest yeah-faces-button-is-local-functional-and-accessible ()
  "A returned text button works without changing the global keymap."
  (let ((calls 0)
        (global-map (current-global-map)))
    (let ((rendered (yeah-faces-button
                     "Разрешить"
                     (lambda () (setq calls (1+ calls))))))
      (should (equal (substring-no-properties rendered) "Разрешить"))
      (should (eq (get-text-property 0 'face rendered) 'yeah-faces-button))
      (should (get-text-property 0 'keymap rendered))
      (should (string-match-p "Разрешить"
                              (get-text-property 0 'help-echo rendered)))
      (with-temp-buffer
        (insert rendered)
        (goto-char (point-min))
        (push-button))
      (should (= calls 1))
      (should (eq global-map (current-global-map))))))

(ert-deftest yeah-faces-button-empty-label-and-invalid-action ()
  "Buttons retain a nonempty label and reject a non-function action."
  (should (equal (substring-no-properties
                  (yeah-faces-button nil (lambda () nil)))
                 "Action"))
  (should-error (yeah-faces-button "Bad" nil) :type 'user-error))

;;; The type of a surface

(defconst yeah-faces-test--surfaces
  '(yeah-journal-mode yeah-mode yeah-service-ui-mode yeah-compose-mode
    yeah-approval-mode yeah-doctor-ui-mode yeah-session-list-mode
    yeah-sidebar-mode)
  "Every major mode of a Yeah surface.")

(ert-deftest yeah-faces-adopt-remaps-the-type-of-a-surface ()
  "A surface that adopts reads in the mono family and keeps its
prose in the proportional family; another buffer is not touched,
and adopting twice adds no second entry."
  (let ((other (generate-new-buffer " *faces other*")))
    (unwind-protect
        (cl-letf (((symbol-function 'font-family-list)
                   (lambda () '("DejaVu Sans Mono" "Fira Code" "Fira Sans"))))
          (with-temp-buffer
            (yeah-faces-adopt)
            (should (local-variable-p 'face-remapping-alist))
            (should (equal '(:family "Fira Code")
                           (cdr (assq 'default face-remapping-alist))))
            (should (equal '(:family "Fira Code")
                           (cdr (assq 'fixed-pitch face-remapping-alist))))
            (should (equal '(:family "Fira Sans")
                           (cdr (assq 'variable-pitch face-remapping-alist))))
            (yeah-faces-adopt)
            (should (= 1 (cl-count-if (lambda (entry)
                                        (eq (car entry) 'default))
                                      face-remapping-alist)))
            (should-not (local-variable-p 'face-remapping-alist other))))
      (kill-buffer other))))

(ert-deftest yeah-faces-adopt-never-remaps-a-family-the-display-lacks ()
  "A name the display does not carry is left alone: the display
would draw the buffer in a font of its own choosing."
  (cl-letf (((symbol-function 'font-family-list)
             (lambda () '("DejaVu Sans Mono"))))
    (with-temp-buffer
      (yeah-faces-adopt)
      (should-not (assq 'default face-remapping-alist))
      (should-not (assq 'fixed-pitch face-remapping-alist))
      (should-not (assq 'variable-pitch face-remapping-alist)))))

(ert-deftest yeah-faces-adopt-follows-the-families-and-honours-nil ()
  "The remapping carries the families as they are set, and a nil
family leaves its face alone."
  (cl-letf (((symbol-function 'font-family-list)
             (lambda () '("PT Mono" "PT Sans"))))
    (with-temp-buffer
      (let ((yeah-faces-mono-family "PT Mono")
            (yeah-faces-prose-family "PT Sans"))
        (yeah-faces-adopt)
        (should (equal '(:family "PT Mono")
                       (cdr (assq 'default face-remapping-alist))))
        (should (equal '(:family "PT Sans")
                       (cdr (assq 'variable-pitch face-remapping-alist)))))
      (let ((yeah-faces-mono-family nil)
            (yeah-faces-prose-family nil))
        (kill-local-variable 'face-remapping-alist)
        (yeah-faces-adopt)
        (should-not (assq 'default face-remapping-alist))
        (should-not (assq 'variable-pitch face-remapping-alist))))))

(ert-deftest yeah-faces-every-surface-reads-in-the-type-of-yeah ()
  "Each mode of a Yeah surface adopts: the journal, the attached
and the service views, the composer, the approval, the doctor, the
session list and the sidebar."
  (require 'yeah-product)
  (require 'yeah-service-ui)
  (cl-letf (((symbol-function 'font-family-list)
             (lambda () '("Fira Code" "Fira Sans"))))
    (dolist (mode yeah-faces-test--surfaces)
      (let ((buffer (generate-new-buffer (format " *faces %s*" mode))))
        (unwind-protect
            (with-current-buffer buffer
              (funcall mode)
              (should (equal '(:family "Fira Code")
                             (cdr (assq 'default face-remapping-alist))))
              (should (equal '(:family "Fira Sans")
                             (cdr (assq 'variable-pitch face-remapping-alist)))))
          (and (buffer-live-p buffer) (kill-buffer buffer)))))))

(ert-deftest yeah-faces-press-keymap-is-the-one-road ()
  "The road of a pressed thing answers the keyboard, the finger, the
stylus, the guarded drag and the press the touch road reads, and
nothing else: a double must not run what a scroll passed, and the
press itself runs nothing."
  (let* ((ran nil)
         (map (yeah-faces-press-keymap (lambda () (push 'ran ran)))))
    (dolist (key (list "\r" [mouse-1] [mouse-3]))
      (should (lookup-key map key))
      (funcall (lookup-key map key))
      (should (equal '(ran) ran))
      (setq ran nil))
    ;; the drag stays: it runs
    (cl-letf (((symbol-function 'yeah-faces--drag-stayed)
               (lambda (_event _map) t)))
      (funcall (lookup-key map [drag-mouse-1])
               (list 'drag-mouse-1 (list (selected-window) (point-min))))
      (should (equal '(ran) ran)))
    ;; the drag leaves: nothing runs
    (setq ran nil)
    (cl-letf (((symbol-function 'yeah-faces--drag-stayed)
               (lambda (_event _map) nil)))
      (funcall (lookup-key map [drag-mouse-3])
               (list 'drag-mouse-3 (list (selected-window) (point-min))))
      (should-not ran))
    (should-not (lookup-key map [double-mouse-1]))
    ;; the press feeds the touch road and runs nothing
    (let ((press (lookup-key map [down-mouse-1])))
      (should (commandp press))
      (should-not (and (symbolp press)
                       (get press 'ignored-mouse-command)))
      (funcall press)
      (should-not ran))
    ;; the stage of a pressed thing is built on the same road
    (let ((stage (yeah-faces-pressable "Go" (lambda () (push 'go ran)))))
      (dolist (key (list "\r" [mouse-1] [mouse-3] [drag-mouse-1]
                         [drag-mouse-3]))
        (should (lookup-key (get-text-property 4 'keymap stage) key))))))

(ert-deftest yeah-faces-posn-point-here-reads-the-buffer-being-read ()
  "The position guard answers a point only inside the visible range
of the buffer where the property will be read, and nil -- never a
signal -- for the stale positions the phone log of 2026-12-28 named
nine times: past the end, before a narrowing, and the shapes of a
posn that name no buffer place at all."
  (with-temp-buffer
    (insert "0123456789")
    (let ((window (selected-window)))
      ;; the shape the port hands: window, the buffer position, the
      ;; x-y pair, and the rest of the fields
      (should (eq 5 (yeah-faces--posn-point-here
                     (list window 5 '(0 . 0) nil nil nil))))
      ;; `posn-point' prefers the recorded position of slot 5
      (should (eq 2 (yeah-faces--posn-point-here
                     (list window 9 nil nil nil 2))))
      (should-not (yeah-faces--posn-point-here nil))
      (should-not (yeah-faces--posn-point-here (list window)))
      (should-not (yeah-faces--posn-point-here (list window nil)))
      (should-not (yeah-faces--posn-point-here (list window 'two)))
      ;; a position the edits left behind
      (should-not (yeah-faces--posn-point-here (list window 12)))
      ;; narrowing moves the walls: the same point is outside now
      (save-restriction
        (narrow-to-region 3 7)
        (should (eq 4 (yeah-faces--posn-point-here (list window 4))))
        (should-not (yeah-faces--posn-point-here (list window 2)))
        (should-not (yeah-faces--posn-point-here (list window 8)))))))

(ert-deftest yeah-faces-drag-stayed-reads-a-stale-position-as-gone ()
  "A release position the journal left behind ends the drag as gone,
not as a signal from inside the guarded press: the guard may only
answer nil for a position that no longer exists, and must keep its
yes and its no for the positions that do."
  (let* ((ran nil)
         (map (yeah-faces-press-keymap (lambda () (push 'ran ran))))
         (window (selected-window)))
    (with-temp-buffer
      (insert "stay ")
      (put-text-property (point-min) (point-max) 'keymap map)
      (insert "gone")
      ;; the valid road keeps both of its answers
      (should (yeah-faces--drag-stayed
               (list 'drag-mouse-1 nil (list window 3) window 3) map))
      (should-not (yeah-faces--drag-stayed
                   (list 'drag-mouse-1 nil (list window 3) window 3)
                   (make-sparse-keymap)))
      ;; a point past the buffer reads as gone, without a signal
      (should-not (yeah-faces--drag-stayed
                   (list 'drag-mouse-1 nil (list window 12) window 12)
                   map))
      ;; and so does a point outside a narrowing the buffer wears now
      (save-restriction
        (narrow-to-region 1 4)
        (should-not (yeah-faces--drag-stayed
                     (list 'drag-mouse-1 nil (list window 6) window 6)
                     map))
        (should (yeah-faces--drag-stayed
                 (list 'drag-mouse-1 nil (list window 3) window 3)
                 map))))))

(provide 'test-yeah-faces)
;;; test-yeah-faces.el ends here


(ert-deftest yeah-faces-install-icons-copies-the-bundled-font ()
  "The installer copies the bundled decoration font into the person's
fonts directory and refreshes the cache of that directory; a second
call just refreshes the copy."
  (let* ((fixture (make-temp-file "yeah-faces-installer" t))
         (calls nil)
         (yeah-faces-icon-font "SymbolsNerdFontMono-Regular.ttf")
         (yeah-faces-icon-font-dir (expand-file-name "target" fixture)))
    (unwind-protect
        (cl-letf* (((symbol-function 'locate-library)
                    (lambda (_lib &optional _x _y _z)
                      (expand-file-name "lib/yeah-faces.el" fixture)))
                   ((symbol-function 'call-process)
                    (lambda (&rest args) (push args calls) 0)))
          (make-directory (expand-file-name "lib" fixture) t)
          (make-directory (expand-file-name "fonts" fixture) t)
          (with-temp-file (expand-file-name
                           "fonts/SymbolsNerdFontMono-Regular.ttf" fixture)
            (insert "font-bytes"))
          (yeah-faces-install-icons)
          (should (file-exists-p
                   (expand-file-name "SymbolsNerdFontMono-Regular.ttf"
                                     yeah-faces-icon-font-dir)))
          (should calls))
      (delete-directory fixture 'recursive))))

(ert-deftest yeah-faces-install-icons-names-a-missing-font ()
  "A missing bundled font is an honest user-error naming the path, not
a silent nothing."
  (let* ((fixture (make-temp-file "yeah-faces-installer" t))
         (yeah-faces-icon-font "absent.ttf")
         (yeah-faces-icon-font-dir (expand-file-name "target" fixture))
         (errors nil))
    (unwind-protect
        (cl-letf* (((symbol-function 'locate-library)
                    (lambda (_lib &optional _x _y _z)
                      (expand-file-name "lib/yeah-faces.el" fixture)))
                   ((symbol-function 'call-process)
                    (lambda (&rest args) (push args calls) 0))
                   ((symbol-function 'message)
                    (lambda (_fmt &rest _a) (push 'messaged calls))))
          (condition-case err
              (yeah-faces-install-icons)
              (user-error (setq errors (error-message-string err))))
          (should errors)
          (should (string-match-p "absent" errors))
          (should-not (file-exists-p
                       (expand-file-name "target" fixture))))
      (delete-directory fixture 'recursive))))

(ert-deftest yeah-faces-glyph-on-android-asks-the-bundled-font ()
  "The chrome marker follows the same readiness as the `auto' icon:
a phone carrying the bundled decoration family draws the glyph, a
fontless build keeps the fallback it was given (wave i277)."
  (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t))
            ((symbol-function 'char-displayable-p) (lambda (_g) t)))
    (cl-letf (((symbol-function 'font-family-list)
               (lambda (&optional _d) (list yeah-faces--icon-font-family))))
      (should (equal "▸" (yeah-faces-glyph "▸" "*"))))
    (cl-letf (((symbol-function 'font-family-list)
               (lambda (&optional _d) '("DejaVu Sans"))))
      (should (equal "*" (yeah-faces-glyph "▸" "*"))))))

(ert-deftest yeah-faces-glyph-believes-a-non-android-display ()
  "Off the port the display's own answer is believed: a displayable
glyph rides, an undisplayable one keeps the fallback (wave i277)."
  (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () nil))
            ((symbol-function 'char-displayable-p) (lambda (g) (equal g ?▸))))
    (should (equal "▸" (yeah-faces-glyph "▸" "*")))
    (should (equal "*" (yeah-faces-glyph "☃" "*")))))

(ert-deftest yeah-faces-journal-kinds-decorate-a-ready-android-build ()
  "The machinery kinds the journal draws resolve to an icon on a ready
phone and keep the word alone on a fontless build (wave i277)."
  (yeah-faces-test--with-mock-icons "Z"
    (cl-letf (((symbol-function 'yeah-faces--android-build-p) (lambda () t)))
      (cl-letf (((symbol-function 'font-family-list)
                 (lambda (&optional _d) (list yeah-faces--icon-font-family))))
        (let ((yeah-icons 'auto))
          (dolist (kind '(approval activity event bookkeeping todo))
            (should (string-prefix-p
                     "Z "
                     (substring-no-properties (yeah-faces-label kind "Word")))))))
      (cl-letf (((symbol-function 'font-family-list)
                 (lambda (&optional _d) '("DejaVu Sans"))))
        (let ((yeah-icons 'auto))
          (dolist (kind '(approval activity event bookkeeping todo))
            (should (equal "Word"
                           (substring-no-properties
                            (yeah-faces-label kind "Word"))))))))))

(ert-deftest yeah-faces-icon-asks-displayability-with-a-char ()
  "The final gate must ask `char-displayable-p' with a character, not
the glyph string: the real function signals wrong-type-argument on a
string, and swallowing that error silently answered nil for every icon
on every display (the phone walk of 2026-12-29, wave i281).  This mock
behaves like the real function instead of accepting anything, so the
string-call defect reddens the test."
  (yeah-faces-test--with-mock-icons "Z"
    (cl-letf (((symbol-function 'char-displayable-p)
               (lambda (g &optional _face)
                 (if (characterp g) t
                   (signal 'wrong-type-argument (list 'characterp g))))))
      (let ((yeah-icons 'always))
        (should (equal "Z Send"
                       (substring-no-properties
                        (yeah-faces-label 'success "Send"))))))))
