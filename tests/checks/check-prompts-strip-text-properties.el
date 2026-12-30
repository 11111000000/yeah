;;; check-prompts-strip-text-properties.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Yeah contributors
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave i312: org-formatted text yanked from an org-mode buffer carries
;; Emacs text properties (notably syntax-table char-tables on #+BEGIN_SRC
;; blocks and link keymaps/help-echo/faces).  Without stripping them,
;; prin1-to-string inflates even a small prompt past the 262144-byte queue
;; limit.
;;
;; This check asserts:
;;  1. `yeah-compose-prompt' returns plain text without text properties
;;     and `yeah-compose-send' delivers plain text without text properties.
;;  2. `yeah-input-enqueue' (via `yeah-input--normalize') strips text
;;     properties from `:prompt' before id hashing and serialization: both
;;     the returned and stored `:prompt' match `substring-no-properties'
;;     under `equal-including-properties', and the queue file stays compact
;;     (< 2048 bytes).  A propertized string nested in `:frozen' is stripped
;;     as well: the serializer's plain walk is the backstop that keeps any
;;     entry from smuggling editor metadata into the stored file.
;;  3. The serializer itself: `yeah-input--serialize' on a queue holding a
;;     propertized entry emits neither a char-table nor printed string
;;     properties, and stays compact.
;;
;; Exit codes: 0 -- both entry points strip text properties;
;; 1 -- either retains text properties or inflates the serialized queue.

;;; Code:

(require 'yeah-compose)
(require 'yeah-input)

(defvar check-prompts-strip--failures nil
  "Failures this check found.")

(defun check-prompts-strip--note (ok what)
  "Record WHAT unless OK holds."
  (unless ok (push what check-prompts-strip--failures)))

;; 1. Composer entry point: yeah-compose-prompt and yeah-compose-send.
(let* ((sent nil)
       (buffer (yeah-compose-open
                (lambda (text _context)
                  (setq sent text))))
       (rich (propertize "* Heading\n#+BEGIN_SRC elisp\n(+ 1 2)\n#+END_SRC"
                         'face 'bold
                         'syntax-table (syntax-table))))
  (unwind-protect
      (progn
        (with-current-buffer buffer
          (insert rich)
          (let ((got (yeah-compose-prompt)))
            (check-prompts-strip--note
             (equal-including-properties got (substring-no-properties rich))
             (format "yeah-compose-prompt retained text properties: %S"
                     (text-properties-at 0 got))))
          (yeah-compose-send))
        (check-prompts-strip--note
         (and (stringp sent)
              (equal-including-properties sent (substring-no-properties rich)))
         "yeah-compose-send delivered text properties"))
    (when (buffer-live-p buffer)
      (kill-buffer buffer))))

;; 2. Pending-input queue entry point: yeah-input-enqueue / yeah-input--normalize.
(let* ((dir (file-name-as-directory
             (make-temp-file "yeah-check-strip-props-" t)))
       (yeah-input-directory dir)
       (session '(:id "check-org-props"))
       (raw (with-temp-buffer
              (insert "* Heading\n#+BEGIN_SRC elisp\n")
              (dotimes (i 12)
                (insert (format "(defun f%d () \"s%d\" (+ %d %d)) ; c%d\n"
                                i i i i i)))
              (insert "#+END_SRC\n")
              (let ((text (buffer-string)))
                (put-text-property 0 9 'face 'org-level-1 text)
                (put-text-property 10 28 'syntax-table (syntax-table) text)
                (put-text-property 10 28 'keymap (make-sparse-keymap) text)
                text))))
  (unwind-protect
      (let* ((input (list :kind 'ask
                          :prompt raw
                          :frozen (list :model "test"
                                        :instructions
                                        (list (propertize "frozen"
                                                          'face 'bold
                                                          'syntax-table
                                                          (syntax-table))))))
             (entry (yeah-input-enqueue session input))
             (stored (car (yeah-input-pending session)))
             (path (yeah-input--path "check-org-props"))
             (file-bytes (file-attribute-size (file-attributes path)))
             (plain (substring-no-properties raw)))
        (check-prompts-strip--note
         (equal-including-properties (plist-get entry :prompt) plain)
         "yeah-input-enqueue returned :prompt with text properties")
        (check-prompts-strip--note
         (equal-including-properties (plist-get stored :prompt) plain)
         "yeah-input-pending read back :prompt with text properties")
        (check-prompts-strip--note
         (equal-including-properties
          (plist-get (plist-get entry :frozen) :instructions)
          (list "frozen"))
         "yeah-input-enqueue returned :frozen with text properties")
        (check-prompts-strip--note
         (equal-including-properties
          (plist-get (plist-get stored :frozen) :instructions)
          (list "frozen"))
         "yeah-input-pending read back :frozen with text properties")
        (check-prompts-strip--note
         (< file-bytes 2048)
         (format "serialized queue file is %d bytes (expected < 2048)"
                 file-bytes)))
    (ignore-errors (delete-directory dir t))))

;; 3. Serializer backstop: an entry that reached the queue past normalize
;; cannot smuggle text properties into the file.
(let* ((out (yeah-input--serialize
             (list (list :kind 'ask
                         :prompt (propertize "smuggled" 'face 'bold
                                             'syntax-table (syntax-table))
                         :frozen (list :note (propertize "note" 'face 'bold))
                         :id "input-smuggled"
                         :created-at "2026-12-30T00:00:00+0000")))))
  (check-prompts-strip--note
   (not (string-match-p "#\\^" out))
   "serialized queue form still contains a syntax-table char-table")
  (check-prompts-strip--note
   (not (string-match-p "#(" out))
   "serialized queue form still contains printed string properties")
  (check-prompts-strip--note
   (< (string-bytes out) 2048)
   (format "serialized smuggled entry is %d bytes (expected < 2048)"
           (string-bytes out))))

(dolist (failure (nreverse check-prompts-strip--failures))
  (message "prompts-strip: %s" failure))
(kill-emacs (if check-prompts-strip--failures 1 0))

;;; check-prompts-strip-text-properties.el ends here
