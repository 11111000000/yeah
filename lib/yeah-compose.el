;;; yeah-compose.el --- compose a prompt for Yeah -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Petr Kosov
;;
;; Part of Yeah.

;;; Commentary:
;;
;; A prompt sent to an agent is often a paragraph, a list of constraints,
;; and a few files.  A one-line minibuffer is the wrong shape for that.
;; This module provides a small Emacs-native composer: a real text buffer,
;; explicit file and buffer context, bounded in-memory history, and the
;; familiar C-c C-c / C-c C-k send and cancel keys.
;; A composer that belongs to a session keeps its buffer while its draft
;; is unsent: opening the composer of the same session again shows the
;; draft, and the geometry is decided by `yeah-layout', which shows it
;; in the narrow bottom window of the frame.  The header carries a Send
;; button beside the C-c C-c key, because a phone has no keyboard.

;;; Code:

(require 'cl-lib)
(require 'yeah-i18n)
(require 'ring)
(require 'subr-x)
(require 'text-mode)
(require 'project)
(require 'yeah-faces)
(require 'yeah-layout)
(require 'yeah-mode-line)

(defgroup yeah-compose nil
  "Prompt composition for Yeah."
  :group 'yeah)

(defconst yeah-compose-history-limit 100
  "Maximum number of prompts remembered during this Emacs session.")

(defvar yeah-compose--history (make-ring yeah-compose-history-limit)
  "In-memory history of sent prompts.")

(defvar yeah-compose--history-index nil
  "Index into `yeah-compose--history' for the active composer.")

(defun yeah-compose-history-add (text)
  "Add nonempty TEXT to the in-memory prompt history."
  (when (and (stringp text) (not (string-empty-p (string-trim text))))
    (ring-insert yeah-compose--history text))
  text)

(defun yeah-compose-history-list ()
  "Return what the shell remembers, newest first."
  (ring-elements yeah-compose--history))

(defun yeah-compose--history-nth (index)
  "Return history item INDEX, or nil when INDEX is outside the history."
  (let ((items (yeah-compose-history-list)))
    (and (>= index 0) (< index (length items)) (nth index items))))

(defvar-local yeah-compose--target nil
  "Function called with prompt text and context when the prompt is sent.")

(defvar-local yeah-compose--kind :ask
  "Meaning of this prompt: `:ask' or `:steering'.")

(defvar-local yeah-compose--context nil
  "Explicit file and buffer context attached to this prompt.")

(defvar-local yeah-compose--frame-overlay nil
  "The display-only frame around the prompt of this composer.")

(defun yeah-compose--ensure-frame ()
  "Draw the display-only frame around the prompt of this composer.
The frame is an overlay, not text: what the person copies keeps its
own shape, and an erased buffer takes the frame back when this is
called again (wave i104)."
  (when (and (derived-mode-p 'yeah-compose-mode)
             (or (null yeah-compose--frame-overlay)
                 (not (overlay-buffer yeah-compose--frame-overlay))))
    (setq yeah-compose--frame-overlay
          (make-overlay (point-min) (point-max)
                        nil 'front-advance 'rear-advance))
    (overlay-put yeah-compose--frame-overlay 'face 'yeah-faces-frame)))

(defvar-local yeah-compose--sent nil
  "Non-nil after this composer has sent its prompt.")

(defun yeah-compose--header-drag-stayed (event)
  "Return non-nil when the drag EVENT ended in the header line.
A stylus tap slides between press and release, and the port
delivers the slide as a drag; a release that left the header line
was a gesture, not a press on the Send button (the walk of
2026-12-26: the pen tapped the button and nothing happened,
because a slide past the click fuzz never arrives as a clean
click)."
  (and (consp (event-end event))
       (eq (posn-area (event-end event)) 'header-line)))

(defun yeah-compose--send-drag (event)
  "Send the prompt when the drag EVENT stayed in the header line."
  (interactive "e")
  (when (yeah-compose--header-drag-stayed event)
    (yeah-compose-send)))

(defvar yeah-compose--send-keymap
  (let ((map (make-sparse-keymap)))
    (define-key map [header-line mouse-1] #'yeah-compose-send)
    ;; The stylus arrives as mouse-3, and a tap whose nib slid
    ;; arrives as a drag: a button that answers only the clean click
    ;; is a button the pen cannot press (the walks of 2026-12-21 and
    ;; 2026-12-26).  The drag answers only when it stayed in the
    ;; header line -- a swipe that began on the button runs nothing,
    ;; and the press stays unbound (the walk of 2026-12-23).
    (define-key map [header-line mouse-3] #'yeah-compose-send)
    (define-key map [header-line drag-mouse-1] #'yeah-compose--send-drag)
    (define-key map [header-line drag-mouse-3] #'yeah-compose--send-drag)
    map)
  "Keymap of the Send button in the composer's header line.")

(defun yeah-compose--buffer-name (session kind)
  "Return the buffer name of the SESSION composer of KIND."
  (let ((stem (if (eq kind :steering) "*Yeah Steering*" "*Yeah Compose*")))
    (if (and (stringp session) (not (string-empty-p session)))
        (format "%s: %s*" (substring stem 0 -1) session)
      stem)))

(defun yeah-compose--send-button ()
  "Return the Send button of the composer's header line.
The button does what \\<yeah-compose-mode-map>\\[yeah-compose-send] does;
its label stays readable text when the icon package is absent, and
the key hint stays beside it."
  (propertize (yeah-faces-label 'success (yeah-tr "Send"))
              'keymap yeah-compose--send-keymap
              'mouse-face 'highlight
              'help-echo (yeah-tr "Send the prompt (C-c C-c)")))

(defun yeah-compose--header ()
  "Return the header line for the current composer."
  (let ((kind (if (eq yeah-compose--kind :steering) (yeah-tr "Steering") (yeah-tr "New prompt")))
        (file (plist-get yeah-compose--context :file))
        (buffer (plist-get yeah-compose--context :buffer)))
    (list
     (yeah-compose--send-button)
     (propertize (format "Yeah %s" kind) 'face 'mode-line-emphasis)
     (when file
       (concat "  " (yeah-compose--pill 'file (yeah-tr "file") file)))
     (when buffer
       (concat "  " (yeah-compose--pill 'buffer (yeah-tr "buffer") buffer)))
     (concat "  " (propertize (yeah-tr "C-c C-c send · C-c C-k cancel")
                               'face 'help-key-binding)))))

(defun yeah-compose--pill (kind label value)
  "Return one context pill: the semantic KIND, its LABEL and the VALUE.
The full value travels in the tooltip; the pill truncates itself so a
long path cannot take the header line over."
  (concat (yeah-faces-label kind label)
          " "
          (propertize (truncate-string-to-width value 32 nil nil "…")
                      'face 'yeah-faces-metadata
                      'help-echo value)))

(defun yeah-compose--mentions ()
  "Return the candidates an @-mention may complete to.
The files of the project the composer writes in, and the live buffer
names; the union is bounded, because a candidate set of tens of
thousands of paths is a completion that completes nothing."
  (let ((files
         (when-let* ((project (project-current nil default-directory)))
           ;; A project that cannot be listed is not a completion: a git
           ;; that refuses the person (a nested repository with dubious
           ;; ownership) or a name that only looks like a repository -- a
           ;; stray .git in /tmp turned every temporary directory into a
           ;; Git project on the walk of 2026-12-24 -- answers no files,
           ;; and the composer falls back to the files of the directory
           ;; it writes in, the road it already takes with no project.
           (condition-case nil
               (seq-take (project-files project) 200)
             (error nil)))))
    (append (or files
                (directory-files default-directory nil "\\`[^.]"))
            (mapcar #'buffer-name (buffer-list)))))

(defun yeah-compose--completion-at-point ()
  "Complete an @-mention of a file or a buffer in the composer."
  (when-let* ((token (yeah-compose--mention-token)))
    (list (cdr token) (point)
          (yeah-compose--mentions)
          :exclusive t)))

(defun yeah-compose--mention-token ()
  "Return the @-mention before point as (TEXT . START), or nil.
START is the position right after the `@', so the completion replaces
only what follows it and the mention keeps its marker."
  (when (>= (point) (point-min))
    (save-excursion
      (let ((line-start (line-beginning-position))
            (from (point))
            at)
        (goto-char from)
        (skip-chars-backward "[:alnum:]._/-" line-start)
        (setq at (1- (point)))
        (when (and (>= at line-start)
                   (eq (char-after at) ?@)
                   (< at from))
          (cons (buffer-substring-no-properties (point) from)
                (point)))))))

(defun yeah-compose--refresh-header ()
  "Refresh the current composer's header."
  (when (derived-mode-p 'yeah-compose-mode)
    (setq header-line-format (yeah-compose--header))
    (force-mode-line-update)))

(defun yeah-compose-add-file ()
  "Add an existing project file to the current prompt context."
  (interactive)
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  (let* ((path (expand-file-name
                (read-file-name (yeah-tr "Add file: ") default-directory))))
    (unless (file-exists-p path)
      (user-error (yeah-tr "File does not exist: %s" path)))
    (unless (file-readable-p path)
      (user-error (yeah-tr "File is not readable: %s" path)))
    (setq yeah-compose--context
          (plist-put (copy-sequence yeah-compose--context)
                     :file (file-truename path)))
    (yeah-compose--refresh-header)))

(defun yeah-compose-add-buffer ()
  "Add a live Emacs buffer to the current prompt context."
  (interactive)
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  (let ((name (completing-read
                (yeah-tr "Add buffer: ") (mapcar #'buffer-name (buffer-list)) nil t)))
    (unless (get-buffer name)
      (user-error (yeah-tr "Buffer does not exist: %s" name)))
    (setq yeah-compose--context
          (plist-put (copy-sequence yeah-compose--context) :buffer name))
    (yeah-compose--refresh-header)))

(defun yeah-compose-clear-context ()
  "Remove all explicit context from the current prompt."
  (interactive)
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  (setq yeah-compose--context nil)
  (yeah-compose--refresh-header))

(defun yeah-compose-history-previous ()
  "Insert the previous prompt from history."
  (interactive)
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  (let* ((items (yeah-compose-history-list))
         (index (or yeah-compose--history-index -1)))
    (when (> (length items) 0)
      (let ((next (min (1- (length items)) (1+ index))))
        (setq yeah-compose--history-index next)
        (erase-buffer)
        (insert (or (yeah-compose--history-nth next) ""))
        (yeah-compose--ensure-frame)))))

(defun yeah-compose-history-next ()
  "Insert the next prompt from history."
  (interactive)
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  (let* ((items (yeah-compose-history-list))
         (index (or yeah-compose--history-index 0)))
    (when (> (length items) 0)
      (let ((next (min (length items) (1+ index))))
        (setq yeah-compose--history-index next)
        (erase-buffer)
        (insert (if (< next (length items))
                     (or (yeah-compose--history-nth next) "")
                   ""))
        (yeah-compose--ensure-frame)))))
 
(defun yeah-compose-prompt ()
  "Return the current prompt text without text properties."
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  (buffer-substring-no-properties (point-min) (point-max)))

(defun yeah-compose-context ()
  "Return the current explicit prompt context."
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  yeah-compose--context)

(defun yeah-compose-send ()
  "Send the current prompt through its target.
A target that refuses the send leaves the draft: the prompt never
left, the window is not locked as if it had, and the person can edit
the text and send it again.  The window dies only after the target
took the prompt."
  (interactive)
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  (when yeah-compose--sent
    (user-error (yeah-tr "This prompt has already been sent")))
  (let ((text (string-trim (yeah-compose-prompt))))
    (when (string-empty-p text)
      (user-error (yeah-tr "The prompt is empty")))
    (unless (functionp yeah-compose--target)
      (user-error (yeah-tr "This composer has no target")))
    (let ((target yeah-compose--target)
          (context (yeah-compose-context)))
      (setf yeah-compose--sent t)
      (yeah-compose-history-add text)
      (condition-case send-error
          (funcall target text context)
        (error
         ;; The prompt never left: the draft stays a draft, editable
         ;; and resendable, and the cancel asks before discarding it.
         (setf yeah-compose--sent nil)
         (signal (car send-error) (cdr send-error))))
      (kill-buffer (current-buffer)))))

(defun yeah-compose-cancel ()
  "Cancel the current prompt, preserving an unsent draft after confirmation."
  (interactive)
  (unless (derived-mode-p 'yeah-compose-mode)
    (user-error (yeah-tr "Not in a Yeah composer")))
  (if (and (not yeah-compose--sent)
           (not (string-empty-p (string-trim (yeah-compose-prompt))))
           (not (y-or-n-p (yeah-tr "Discard the unsent prompt? "))))
      nil
    (kill-buffer (current-buffer))))

(defvar yeah-compose-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-c") #'yeah-compose-send)
    (define-key map (kbd "C-c C-k") #'yeah-compose-cancel)
    (define-key map (kbd "C-c C-f") #'yeah-compose-add-file)
    (define-key map (kbd "C-c C-b") #'yeah-compose-add-buffer)
    (define-key map (kbd "C-c C-l") #'yeah-compose-clear-context)
    (define-key map (kbd "C-M-i") #'completion-at-point)
    (define-key map (kbd "M-p") #'yeah-compose-history-previous)
    (define-key map (kbd "M-n") #'yeah-compose-history-next)
    map)
  "Keymap for `yeah-compose-mode'.")

(define-derived-mode yeah-compose-mode text-mode "Yeah-Compose"
  "Compose a prompt for a Yeah session."
  (setq-local mode-line-format '(:eval (yeah-mode-line-plain "compose")))
  (setq-local yank-excluded-properties t)
  (setq-local comment-start nil)
  (setq-local comment-end nil)
  (yeah-compose--ensure-frame)
  (visual-line-mode 1)
  (add-hook 'completion-at-point-functions
            #'yeah-compose--completion-at-point nil t)
  (set (make-local-variable 'buffer-read-only) nil)
  (add-hook 'kill-buffer-hook
            (lambda ()
              (setq yeah-compose--sent t))
            nil t)
  (yeah-faces-adopt))

;;;###autoload
(defun yeah-compose-open (target &optional kind initial session)
  "Open a composer that sends its prompt to TARGET.
TARGET is called with TEXT and the explicit context plist.  KIND is
`:ask' or `:steering'.  INITIAL is optional initial text.  SESSION,
when non-nil, names the composer of one session: an unsent draft of
that session stays -- the words the person typed are not clobbered,
and INITIAL is ignored -- while a composer that already sent is
replaced.  The composer shows in the bottom window of the layout."
  (unless (functionp target)
    (signal 'user-error (list "yeah-compose-open: TARGET must be a function")))
  (setq kind (or kind :ask))
  (unless (memq kind '(:ask :steering))
    (signal 'user-error (list "yeah-compose-open: KIND must be :ask or :steering")))
  (let* ((name (yeah-compose--buffer-name session kind))
         (existing (get-buffer name))
         (draft-p (and (buffer-live-p existing)
                       (with-current-buffer existing
                         (and (derived-mode-p 'yeah-compose-mode)
                              (not yeah-compose--sent)))))
         (buffer (cond
                  (draft-p
                   (with-current-buffer existing
                     ;; The draft keeps its words and its context pills;
                     ;; only the target follows the journal that asked.
                     (setq yeah-compose--target target)
                     (yeah-compose--refresh-header)
                     existing))
                  ((buffer-live-p existing)
                   (kill-buffer existing)
                   (generate-new-buffer name))
                  (t (generate-new-buffer name)))))
    (unless draft-p
      (with-current-buffer buffer
        (yeah-compose-mode)
        (setq yeah-compose--target target
              yeah-compose--kind kind
              yeah-compose--context nil
              yeah-compose--sent nil)
        (when initial (insert initial))
        (yeah-compose--refresh-header)))
    (yeah-layout-show-composer buffer t)
    buffer))

(provide 'yeah-compose)
;;; yeah-compose.el ends here
