;;; test-yeah-compose.el --- ERT tests for yeah-compose -*- lexical-binding: t; no-byte-compile: t -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Code:

(require 'ert)
(require 'yeah-compose)

(defun yeah-compose-test--reset-frame ()
  "Delete the composer's side window and leave one plain window."
  (dolist (window (window-list))
    (when (window-parameter window 'window-side)
      (ignore-errors (delete-window window))))
  (ignore-errors (delete-other-windows)))

(defmacro yeah-compose-test--with-composer (&rest body)
  "Run BODY in a fresh composer buffer, cleaning it up after."
  (declare (indent 1))
  `(let ((buffer (yeah-compose-open (lambda (_text _context) nil))))
     (unwind-protect
         (with-current-buffer buffer
           ,@body)
       (when (buffer-live-p buffer)
         (kill-buffer buffer))
       (yeah-compose-test--reset-frame))))

(ert-deftest yeah-compose-header-carries-a-send-button ()
  "The header's Send button is bound to the send command."
  (yeah-compose-test--with-composer
    (let* ((header (yeah-compose--header))
           (button (car header)))
      (should (stringp button))
      (should (string-match-p "Send" button))
      (let ((keymap (get-text-property 0 'keymap button)))
        (should (keymapp keymap))
        (should (eq (lookup-key keymap [header-line mouse-1])
                    'yeah-compose-send))
        ;; The stylus arrives as mouse-3, and a tap whose nib slid
        ;; arrives as a drag (the walk of 2026-12-26): the button
        ;; answers both, and the press stays unbound -- a swipe that
        ;; began on the button runs nothing (the walk of 2026-12-23).
        (should (eq (lookup-key keymap [header-line mouse-3])
                    'yeah-compose-send))
        (should (eq (lookup-key keymap [header-line drag-mouse-1])
                    'yeah-compose--send-drag))
        (should (eq (lookup-key keymap [header-line drag-mouse-3])
                    'yeah-compose--send-drag))
        (should-not (lookup-key keymap [header-line down-mouse-1]))))))

(ert-deftest yeah-compose-header-drag-guard-bites ()
  "The header drag answers a slide that stayed, and nothing else."
  (let ((here (list (selected-window) 'header-line '(1 . 1)
                    nil nil nil nil nil nil nil nil))
        (there (list (selected-window) 1 '(1 . 1)
                     nil nil nil nil nil nil nil nil)))
    (should (yeah-compose--header-drag-stayed
             (list 'drag-mouse-3 there here)))
    (should-not (yeah-compose--header-drag-stayed
                 (list 'drag-mouse-3 here there)))))

(ert-deftest yeah-compose-session-draft-survives-reopening ()
  "Reopening the composer of one session keeps the unsent draft."
  (let ((first (yeah-compose-open (lambda (_text _context) nil)
                                   :ask "черновик" "session-compose-1")))
    (unwind-protect
        (let ((second (yeah-compose-open (lambda (_text _context) nil)
                                          :ask nil "session-compose-1")))
          (should (eq second first))
          (with-current-buffer second
            (should (string-match-p "черновик" (buffer-string)))
            (should-not yeah-compose--sent)))
      (when (buffer-live-p first)
        (kill-buffer first))
      (yeah-compose-test--reset-frame))))

(ert-deftest yeah-compose-session-composer-is-replaced-after-send ()
  "A composer that sent is replaced, not resumed, on the next ask."
  (let* ((sent nil)
         (first (yeah-compose-open (lambda (text _context)
                                     (push text sent))
                                   :ask "отправлено" "session-compose-2")))
    (unwind-protect
        (progn
          (with-current-buffer first
            (yeah-compose-send))
          (should (equal sent '("отправлено")))
          (should-not (buffer-live-p first))
          (let ((second (yeah-compose-open (lambda (_text _context) nil)
                                            :ask nil "session-compose-2")))
            (should-not (eq second first))
            (with-current-buffer second
              (should (string-empty-p (buffer-string)))
              (should-not yeah-compose--sent))
            (kill-buffer second)))
      (when (buffer-live-p first)
        (kill-buffer first))
      (yeah-compose-test--reset-frame))))

(ert-deftest yeah-compose-header-names-the-context-as-a-pill ()
  "A context pill carries the icon'd kind and keeps the full value."
  (yeah-compose-test--with-composer
    (setq yeah-compose--context
          (plist-put nil :file "/tmp/yeah-demo/project/index.html"))
    (yeah-compose--refresh-header)
    (let ((header (format "%s" header-line-format)))
      (should (string-match-p "file" header))
      ;; the pill truncates its display, not the value itself
      (should (string-match-p "index\\.ht" header)))
    ;; the pill truncates its display and keeps the full value in the tooltip
    (let* ((parts header-line-format)
           (pill (cl-find-if
                  (lambda (part)
                    (and (stringp part)
                         (string-match-p "index\\.ht" part)))
                  parts)))
      (should pill)
      (should (string-match-p "…"
                              (substring-no-properties pill)))
      ;; the tooltip of the value, not the tooltip of the kind label
      (should (equal (get-text-property (string-match-p "index" pill)
                                        'help-echo
                                        pill)
                     "/tmp/yeah-demo/project/index.html")))))

(ert-deftest yeah-compose-completion-offers-files-and-buffers-after-at ()
  "An @-mention completes to the files of the project and live buffers."
  (yeah-compose-test--with-composer
    (let ((temp (make-temp-file "yeah-compose-test" t)))
      (unwind-protect
          (progn
            (write-region "" nil (expand-file-name "alpha.txt" temp))
            (setq default-directory temp)
            (insert "@al")
            (let* ((data (yeah-compose--completion-at-point))
                   (candidates (nth 2 data)))
              (should data)
              ;; the completion replaces only what follows the `@'
              (should (equal (buffer-substring-no-properties
                              (1- (nth 0 data)) (nth 0 data))
                             "@"))
              (should (member "alpha.txt" candidates))
              (should (member "*scratch*" candidates))))
        (delete-directory temp t)))))

(ert-deftest yeah-compose-completion-is-silent-without-a-mention ()
  "No @ before point, no completion: the composer leaves TAB alone."
  (yeah-compose-test--with-composer
    (insert "plain words")
    (should-not (yeah-compose--completion-at-point))))

(ert-deftest yeah-compose-completion-survives-a-project-it-cannot-list ()
  "A project whose files cannot be listed -- a git that refuses the
person, a repository that only looks like one -- is not a
completion: the composer falls back to the files of the directory
it writes in."
  (yeah-compose-test--with-composer
    (let ((temp (make-temp-file "yeah-compose-test" t)))
      (unwind-protect
          (progn
            (write-region "" nil (expand-file-name "alpha.txt" temp))
            (setq default-directory temp)
            (insert "@al")
            (cl-letf (((symbol-function 'project-current)
                       (lambda (&optional _ maybe) 'yeah-compose-test--broken))
                      ((symbol-function 'project-files)
                       (lambda (_)
                         (error "Failed (status 128): git --no-pager ls-files"))))
              (let* ((data (yeah-compose--completion-at-point))
                     (candidates (nth 2 data)))
                (should data)
                (should (member "alpha.txt" candidates))
                (should (member "*scratch*" candidates)))))
        (delete-directory temp t)))))

(ert-deftest yeah-compose-a-refused-send-keeps-the-draft-editable ()
  "A send whose target fails leaves the draft: the window is not locked.
The prompt never left, the text stays, and the next send is allowed."
  (let ((buffer (yeah-compose-open
                 (lambda (_text _context)
                   (user-error "the service is gone")))))
    (unwind-protect
        (with-current-buffer buffer
          (insert "the prompt that did not go")
          (should-error (yeah-compose-send))
          (should-not yeah-compose--sent)
          (should (equal (string-trim (yeah-compose-prompt))
                         "the prompt that did not go")))
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

(ert-deftest yeah-compose-an-accepted-send-still-closes-the-window ()
  "A send the target accepts closes the composer as it always did."
  (let* ((sent nil)
         (buffer (yeah-compose-open
                  (lambda (text _context)
                    (setq sent text)))))
    (with-current-buffer buffer
      (insert "the prompt that went")
      (yeah-compose-send))
    (should (equal sent "the prompt that went"))
    (should-not (buffer-live-p buffer))))

(ert-deftest yeah-compose-prompt-strips-text-properties ()
  "The composer returns and sends plain text without text properties."
  (let* ((sent nil)
         (buffer (yeah-compose-open
                  (lambda (text _context)
                    (setq sent text))))
         (rich (propertize "* Heading\n#+BEGIN_SRC elisp\n(+ 1 2)\n#+END_SRC"
                           'face 'bold
                           'syntax-table (syntax-table))))
    (with-current-buffer buffer
      (insert rich)
      (should (equal-including-properties
               (yeah-compose-prompt)
               (substring-no-properties rich)))
      (yeah-compose-send))
    (should (equal-including-properties
             sent
             (substring-no-properties rich)))))

(ert-deftest yeah-compose-mode-excludes-yanked-text-properties ()
  "Yanked text arrives in the composer without editor properties."
  (let ((buffer (yeah-compose-open (lambda (_text _context) nil))))
    (unwind-protect
        (with-current-buffer buffer
          (should (eq yank-excluded-properties t)))
      (when (buffer-live-p buffer)
        (kill-buffer buffer)))))

(provide 'test-yeah-compose)
;;; test-yeah-compose.el ends here
