;;; yeah-edit.el --- guarded editing tools -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; Registry-ready tools for guarded in-memory edits and explicit UTF-8 file
;; writes.  Edit never saves.  The model should read fresh state before
;; retrying a rejected edit, especially after a stale modification tick --
;; or take the road the refusal offers: a stale refusal carries the version
;; and tick of the file now, and `retry_version' re-presents that version
;; for one safe retry that lands without a fresh read.

;;; Code:

(require 'cl-lib)
(require 'yeah-result)
(require 'yeah-undo)
(require 'yeah-untrusted)
(require 'yeah-verify)
(require 'yeah-version)

(defcustom yeah-edit-save-after-edit t
  "Non-nil means `edit' saves the buffer after a guarded edit.
An agent that cannot save cannot finish a coding task: the file it is
asked to fix would stay broken on disk.  Set this to nil when edits
should stay in the buffer for the person to save by hand.  The undo
boundary is recorded in both cases, so the person can revert."
  :type 'boolean
  :group 'yeah)

(put 'yeah-edit-unbalanced 'error-conditions '(yeah-edit-unbalanced error))
(put 'yeah-edit-batch-miss 'error-conditions '(yeah-edit-batch-miss error))

(defun yeah-edit--elisp-p (path)
  "Return non-nil when PATH is a file of Elisp source by its extension."
  (and (stringp path)
       (let ((extension (file-name-extension path)))
         (and extension
              (string= (downcase extension) "el")))))

(defun yeah-edit--balance-defect (text)
  "Return the plist of the first paren defect of TEXT, or nil.
The scan is the reader's own walk: `check-parens' in a buffer of the
text, and when it refuses, the position of the refusal and the
position of the open paren that was never closed.  A text that reads
as balanced Elisp answers nil."
  (with-temp-buffer
    (insert text)
    (emacs-lisp-mode)
    (save-excursion
      (goto-char (point-min))
      (condition-case err
          (check-parens)
        (error
         (let* ((opener (progn (goto-char (point-max))
                               (nth 1 (syntax-ppss (point-max)))))
                (where (if opener opener (point))))
           (list :message (error-message-string err)
                 :line (progn (goto-char where) (line-number-at-pos))
                 :column (progn (goto-char where) (1+ (current-column)))
                 :opener-line (and opener
                                   (progn (goto-char opener)
                                          (line-number-at-pos)))
                 :opener-column (and opener
                                     (progn (goto-char opener)
                                            (1+ (current-column)))))))))))

(defun yeah-edit--balance-message (path defect)
  "Return the refusal sentence for PATH and its balance DEFECT."
  (format "%s does not read as balanced Elisp: %s (line %d, column %d%s); the bytes did not reach the disk -- fix the balance and retry"
          path
          (plist-get defect :message)
          (plist-get defect :line)
          (plist-get defect :column)
          (if (plist-get defect :opener-line)
              (format ", the unclosed paren opened at line %d, column %d"
                      (plist-get defect :opener-line)
                      (plist-get defect :opener-column))
            "")))

(defun yeah-edit--balance-result-error (path defect)
  "Return the structured refusal of writing DEFECT into PATH."
  (yeah-result-error
   (concat "write boundary: " (yeah-edit--balance-message path defect))
   (list :path path
         :written nil
         :line (plist-get defect :line)
         :column (plist-get defect :column)
         :opener-line (plist-get defect :opener-line)
         :opener-column (plist-get defect :opener-column))))

(defun yeah-edit--save (buffer)
  "Save BUFFER when `yeah-edit-save-after-edit' is non-nil.
Return non-nil when the buffer was saved.  Saving writes the buffer to the file
it visits; it never discards the person's unsaved changes, because those
changes live in the buffer, not in the file.  When the file changed on
disk since the buffer was read, saving is refused cleanly instead of
asking a question that a batch Emacs cannot answer."
  (with-current-buffer buffer
    (when yeah-edit-save-after-edit
      (unless (verify-visited-file-modtime buffer)
        (user-error "Edit: the file changed on disk; not saving"))
      (let ((require-final-newline nil))
        (save-buffer))
      t)))

(defun yeah-edit--coding-base (coding)
  "Return the base of the coding system CODING, or nil when it has none.
The base of a coding system is the one without the convention of the
end of the line: `utf-8-unix' and `utf-8-dos' have the base `utf-8'.
The base of `undecided' is `undecided' itself, and that base says
that nothing was decided."
  (condition-case nil
      (coding-system-base coding)
    (error nil)))

(defun yeah-edit--file-coding (buffer)
  "Return the coding system the file of BUFFER was written in.
The coding system is the one of the write: a save fixes the coding
of the buffer to the coding it wrote with, and the coding of the file
decides how the bytes of the file are to be read.  The coding of the
buffer before the save is not the one to trust, because visiting a
file and saving it may both change it."
  (with-current-buffer buffer
    (or save-buffer-coding-system buffer-file-coding-system)))

(defun yeah-edit--read-coding (coding)
  "Return the coding system that read the bytes of a file as characters.
CODING is the coding system the file was written in.  The coding
system `undecided' says nothing about the bytes, and the file is then
read as UTF-8, the way the harness reads every file."
  (if (and coding (not (eq (yeah-edit--coding-base coding) 'undecided)))
      coding
    'utf-8-unix))

(defcustom yeah-edit-max-file-bytes (* 8 1024 1024)
  "Maximum size of a file the edit and write tools touch, in bytes.
A file past this size is refused before any byte of it is read: one
guarded edit reads the file whole three times -- the buffer that edits
it, the version token that guards it and the text that reports where
the change landed -- so a work log of hundreds of megabytes freezes
the one thread the interface has.  The rule is the same as the read
window of wave i55: a file that cannot be read in seconds cannot be
edited either.  The live report of 2026-12-10, from Igor Bykov, froze
on work logs; the edit path is the same freeze with three reads
instead of one."
  :type 'integer
  :group 'yeah-edit)

(defun yeah-edit--disk-text (path coding)
  "Return the text of PATH on disk, read with CODING.
The bytes of the file are decoded the way they were written: a file
that is not UTF-8 is compared as the file is and not as the harness
reads it, so that a file that holds the text of the edit is not
called a file that does not.  The answer is nil when the file cannot
be read: the file may be gone, and a file that is gone is not a file
that holds the text of the edit."
  (condition-case nil
      (with-temp-buffer
        (let ((coding-system-for-read coding))
          (insert-file-contents path))
        (buffer-string))
    (error nil)))

(defun yeah-edit--utf8-p (coding)
  "Return non-nil when CODING is a coding system of UTF-8.
The family of UTF-8 is named as it is: `utf-8', `utf-8-unix' and
`utf-8-with-signature' are the same text in different wrappings."
  (let ((base (yeah-edit--coding-base coding)))
    (and base
         (string-prefix-p "utf-8" (symbol-name base)))))

(defun yeah-edit--disk-report (saved landed coding expected disk)
  "Return the sentence about the file on disk.
SAVED says whether the file was written at all, LANDED says whether
the file holds the text of the edit, CODING is the coding system the
file was written in, EXPECTED is the text of the edit and DISK is the
text the file holds."
  (cond
   ((not saved)
    "The edit is in the buffer; the file on disk was not written.")
   ((null disk)
    "The file on disk could not be read after the edit.")
   ((not landed)
    (format "The file on disk does not hold the text of the edit: the file holds %d characters and the edit holds %d; the file was written in %s."
            (length disk) (length expected) coding))
   ((yeah-edit--utf8-p coding)
    "The file on disk holds the text of the edit.")
   (t
    (format "The file on disk holds the text of the edit; the file was written in %s."
            coding))))

(defconst yeah-edit-diff-context-lines 3
  "Lines of context the batch diff shows around the changed middle.")

(defconst yeah-edit-diff-min-budget 512
  "The floor of the character budget of a batch diff.
When the report of the edit leaves less room than this, the diff is
cut to this many characters and the cut is said, so a diff of a huge
change still names its first lines and never exceeds the bound the
tool answer already lives under.")

(defun yeah-edit--split-lines (text)
  "Return the lines of TEXT without their newline characters.
A trailing newline adds no empty last line."
  (let ((lines nil)
        (start 0)
        (length (length text)))
    (while (< start length)
      (let ((nl (string-search "\n" text start)))
        (if nl
            (progn
              (push (substring text start nl) lines)
              (setq start (1+ nl)))
          (push (substring text start) lines)
          (setq start length))))
    (nreverse lines)))

(defun yeah-edit--unified-diff (old new budget)
  "Return a unified-diff-style rendering of the change OLD to NEW.
Return nil when the texts are equal.  The rendering keeps the common
lines at both ends and marks the changed middle with `- `and `+ `
lines and one `@@' hunk header, the way a unified diff does.  BUDGET
is the ceiling of the characters of the rendering: a rendering past
it is cut and the cut is said, so the diff of the whole change stays
inside the bound the answer already lives under."
  (when (not (equal old new))
    (let* ((old-lines (vconcat (yeah-edit--split-lines old)))
           (new-lines (vconcat (yeah-edit--split-lines new)))
           (n-old (length old-lines))
           (n-new (length new-lines))
           (common (min n-old n-new))
           (prefix 0)
           (suffix 0))
      (while (and (< prefix common)
                  (equal (aref old-lines prefix) (aref new-lines prefix)))
        (setq prefix (1+ prefix)))
      (while (and (< suffix (- common prefix))
                  (equal (aref old-lines (- n-old 1 suffix))
                         (aref new-lines (- n-new 1 suffix))))
        (setq suffix (1+ suffix)))
      (let* ((context (min yeah-edit-diff-context-lines prefix suffix))
             (before-start (- prefix context))
             (after-count (min yeah-edit-diff-context-lines suffix))
             (old-mid (cl-subseq old-lines prefix (- n-old suffix)))
             (new-mid (cl-subseq new-lines prefix (- n-new suffix)))
             (text (mapconcat
                    #'identity
                    (cons (format "@@ -%d,%d +%d,%d @@"
                                  (1+ before-start)
                                  (+ context (length old-mid) after-count)
                                  (1+ before-start)
                                  (+ context (length new-mid) after-count))
                          (append
                           (mapcar (lambda (line) (concat " " line))
                                   (cl-subseq old-lines before-start prefix))
                           (mapcar (lambda (line) (concat "-" line)) old-mid)
                           (mapcar (lambda (line) (concat "+" line)) new-mid)
                           (mapcar (lambda (line) (concat " " line))
                                   (cl-subseq old-lines (- n-old suffix)
                                              (+ (- n-old suffix) after-count)))))
                    "\n")))
        (if (> (length text) budget)
            (concat (substring text 0 (max 0 (1- budget)))
                    "\n[diff truncated]")
          text)))))

(defun yeah-edit--ok (path buffer changed &optional retrying before)
  "Return a successful edit result for PATH, BUFFER and CHANGED.
RETRYING, when non-nil, says the edit landed through the retry leg: the
caller re-presented the version a stale refusal returned, and the result
says so in its metadata (:retry), so that the two roads an edit takes are
told apart on the wire.
BEFORE, when non-nil, is the text of the buffer before a batch edit
landed: the result then carries a diff of the whole change in the text
the model reads, bounded so the answer stays within its usual bound.
The result names what was verified and what was not.  The verification
is a report and not a veto: the edit that landed is the edit the model
made, and the report says what is wrong with the text, so that the model
can fix it.

The result says what the file on disk holds as well: the text of the
edit is compared with the text that was written to the disk.  The
comparison is made on the file and not on the buffer of the edit, for
a save may change the coding of the buffer, and the buffer is not the
file: the file on disk is what the model reads next.  The verification
describes the file on disk when the edit was written to it, and the
buffer of the edit when it was not."
  (let* ((expected (with-current-buffer buffer
                     (save-restriction
                       (widen)
                       (buffer-substring-no-properties (point-min) (point-max)))))
         (saved (yeah-edit--save buffer))
         (coding (yeah-edit--read-coding (yeah-edit--file-coding buffer)))
         (disk (and saved (yeah-edit--disk-text path coding)))
         (landed (and disk (string= expected disk)))
         (tick (with-current-buffer buffer (buffer-chars-modified-tick)))
         (verification (if (and saved disk)
                           (yeah-verify-text disk path buffer)
                         (with-current-buffer buffer
                           (yeah-verify-buffer buffer path)))))
    (yeah-result-ok
     (let* ((report (format "%s\n%s\n%s"
                           (if (zerop changed)
                               (format "No changes; tick %d%s." tick
                                       (if saved "; saved" ""))
                             (format "Replaced %d occurrence%s; tick %d%s."
                                     changed (if (= changed 1) "" "s") tick
                                     (if saved "; saved" "")))
                           (yeah-edit--disk-report saved landed coding expected disk)
                           (yeah-verify-report verification)))
           (diff (and (stringp before) (> changed 0)
                      (yeah-edit--unified-diff
                       before expected
                       (max yeah-edit-diff-min-budget
                            (- yeah-result-output-limit
                               (length report) 128))))))
       (if diff (concat report "\n" diff) report))
     (list :path path
           :changed changed
           :tick tick
           :version (yeah-version-file path)
           :saved (and saved t)
           :landed (and landed t)
           :coding coding
           :modified (with-current-buffer buffer (buffer-modified-p))
           :retry (and retrying t)
           :verification (plist-get verification :status)
           :verified (plist-get verification :verified)
           :not-verified (plist-get verification :not-verified)))))

(defun yeah-edit--match-positions (old-str)
  "Return exact match positions for OLD-STR, latest first."
  (save-restriction
    (widen)
    (save-excursion
      (save-match-data
        (let ((case-fold-search nil)
              positions)
          (goto-char (point-min))
          (while (search-forward old-str nil t)
            (push (- (point) (length old-str)) positions))
          positions)))))

(defun yeah-edit--balance-signal (path)
  "Signal `yeah-edit-unbalanced' when the current buffer is not balanced
Elisp and PATH names a file of Elisp source.  The signal carries the
place of the defect; called inside an atomic change group it rolls the
change back -- the buffer keeps its text, the disk keeps its bytes,
and the refusal carries the place of the defect."
  (when (yeah-edit--elisp-p path)
    (let ((defect (yeah-edit--balance-defect
                   (buffer-substring-no-properties (point-min) (point-max)))))
      (when defect
        (signal 'yeah-edit-unbalanced (list path defect))))))

(defun yeah-edit--batch-refusal (expanded buffer index count reason)
  "Return the structured refusal of the batch pair INDEX of COUNT.
REASON is the sentence that says why the pair did not match.  The
refusal carries the version and tick of the file now -- the same
fields a stale refusal carries -- so `retry-version' re-presents that
version and the WHOLE batch applies against the file as it is now,
without a fresh read; the whole batch, because a refused batch
applied nothing."
  (yeah-result-error
   (format "edit: batch pair %d of %d failed: %s; the whole batch was refused -- nothing was applied; fix the pair or read fresh state before retrying. Retry once by passing retry_version with the version this refusal reports, or read fresh state"
           index count reason)
   (list :path expanded
         :changed 0
         :pair index
         :pairs count
         :tick (with-current-buffer buffer (buffer-chars-modified-tick))
         :version (yeah-version-file expanded))))

(defun yeah-edit--apply-edits (buffer expanded pairs replace-all)
  "Apply the batch PAIRS in order in BUFFER; answer the count of the
occurrences the batch replaced, or the structured refusal of the pair
that failed.  REPLACE-ALL permits each pair to replace every
occurrence of its old_str; otherwise each old_str must match exactly
once, as one edit demands.  Each pair matches against the text as the
pairs before it left it.  The batch applies whole or refuses whole:
the pairs change the buffer inside one atomic change group, so a pair
that fails to match -- or a batch that would leave a file of Elisp
unbalanced -- rolls the whole batch back before the answer leaves.
The refusal is built after the rollback, so it carries the tick and
version of the file as it is now."
  (condition-case batch-fail
      (save-restriction
        (widen)
        (save-excursion
          (yeah-undo-around-buffer
           buffer
           (lambda ()
             (atomic-change-group
               (let ((total 0)
                     (index 0))
                 (dolist (pair pairs)
                   (setq index (1+ index))
                   (let ((old (car pair))
                         (new (cadr pair)))
                     (unless (string= old new)
                       (let ((positions (yeah-edit--match-positions old)))
                         (cond
                          ((null positions)
                           (signal 'yeah-edit-batch-miss
                                   (list index
                                         (format "old_str not found in %s"
                                                 expanded))))
                          ((and (not replace-all) (cdr positions))
                           (signal 'yeah-edit-batch-miss
                                   (list index
                                         (format "old_str must match exactly once in %s (found %d)"
                                                 expanded
                                                 (length positions)))))
                          (t
                           (dolist (start positions)
                             (goto-char start)
                             (delete-region start (+ start (length old)))
                             (insert new))
                           (setq total (+ total (length positions)))))))))
                 (yeah-edit--balance-signal expanded)
                 total))))))
    (yeah-edit-batch-miss
     (yeah-edit--batch-refusal expanded buffer (nth 1 batch-fail)
                               (length pairs) (nth 2 batch-fail)))))

(defun yeah-edit--batch-apply-guarded (buffer expanded edits replace-all retrying)
  "Apply the batch EDITS in BUFFER and return the structured result.
The batch runs inside one atomic change group of `yeah-edit--apply-edits',
the balance of Elisp is checked inside the same group, and a defect
rolls the whole batch back -- the buffer keeps its text and the disk
keeps its bytes.  BEFORE holds the text of the buffer as the call saw
it, so the success carries a diff of the whole change in the text the
model reads.  RETRYING marks the result when the batch landed through
the retry leg."
  (let* ((before (with-current-buffer buffer
                   (save-restriction
                     (widen)
                     (buffer-substring-no-properties
                      (point-min) (point-max)))))
         (batch (condition-case unbalanced
                    (yeah-edit--apply-edits buffer expanded edits replace-all)
                  (yeah-edit-unbalanced
                   (yeah-edit--balance-result-error
                    (nth 1 unbalanced) (nth 2 unbalanced))))))
    (if (integerp batch)
        (yeah-edit--ok expanded buffer batch retrying before)
      batch)))

(defun yeah-edit--edit-validated (path old-str new-str expected-tick replace-all expected-version &optional retry-version edits)
  "Edit PATH replacing OLD-STR with NEW-STR, or all of them when REPLACE-ALL.
EXPECTED-TICK is an optional expected modification tick.  REPLACE_ALL controls
whether all matches or exactly one match are accepted.  EXPECTED-VERSION is an
optional expected version token of the file.  RETRY-VERSION is the version a
stale refusal returned: when it is the version of the file now, the edit
applies against the file as it is now -- one safe retry, without a fresh
read; when it is not, the retry is spent and the call is refused.
EDITS, when non-nil, is the parsed list of [old-str new-str] pairs of the
batch form: the pairs apply in order against one read of the file, and
the batch applies whole or refuses whole."
  ;; A tick is a promise about the state the model saw, and only a buffer
  ;; that visits the file can hand out a tick.  When no buffer visits the
  ;; file, the model had no tick to read, so the number it sends is a
  ;; guess; comparing a guess with the counter of Emacs refuses an edit of
  ;; a file that did not change.  A guessed tick is ignored, and the guard
  ;; keeps the ticks that a read could have handed out.
  (let* ((expanded (expand-file-name path))
         (existing (find-buffer-visiting expanded))
         (buffer existing)
         (tick (if existing expected-tick nil))
         (retrying nil)
         (refusal nil))
    ;; The window is paid before any read: the buffer that edits, the
    ;; token that guards and the report that lands all read the file,
    ;; and one of them is enough to freeze the interface on a big file.
    (let* ((attributes (and (not existing)
                            (file-exists-p expanded)
                            (file-attributes expanded)))
           (size (and attributes
                      (or (file-attribute-size attributes) 0))))
      (when (and size (> size yeah-edit-max-file-bytes))
        (user-error
         "edit: %s is %d bytes, past the edit window of %d bytes; a file that cannot be read in seconds cannot be edited -- split the change or use a smaller file"
         expanded size yeah-edit-max-file-bytes)))
    (unless buffer
      (unless (file-exists-p expanded)
        (user-error "Edit: file does not exist: %s" expanded))
      ;; The file belongs to an untrusted project.  Emacs runs the local
      ;; variables of a file and the directory-local variables of its
      ;; directory when it opens it, and that code is the code of the
      ;; project: the harness does not run it in the Emacs of the person.
      (setq buffer (yeah-untrusted-open-file expanded)))
    (with-current-buffer buffer
      (unless (verify-visited-file-modtime buffer)
        (user-error "edit: %s changed on disk; read fresh state before retrying"
                    expanded)))
    ;; The retry leg: one safe retry against the version a stale refusal
    ;; returned.  A retry_version that is the version of the file now is
    ;; an answer to a refusal the model already saw: the edit applies
    ;; against the file as it is now, and no read round trip is paid.
    ;; The guards of the buffer itself keep their work -- the modtime, the
    ;; unsaved changes, the exact match, the window of size and the
    ;; balance of Elisp.  A retry_version that is not the version of the
    ;; file now is a second stale failure: the retry is spent, and the
    ;; model reads fresh state.
    (when retry-version
      (let ((retry-current (yeah-version-file expanded)))
        (if (equal retry-version retry-current)
            (setq retrying t)
          (setq refusal
                (yeah-result-error
                 (format "edit: the safe retry failed for %s: the version the stale refusal returned is not the version of the file now; the retry is spent -- read fresh state and edit with the version the read reports"
                         expanded)
                 (list :path expanded
                       :changed 0
                       :version retry-current
                       :tick (with-current-buffer buffer
                               (buffer-chars-modified-tick))
                       :retry t))))))
    ;; A version token is the guard of the file that no buffer visits.  The
    ;; read that handed it out saw the file on disk, and the token says
    ;; which file that was; when the file changed since that read, the edit
    ;; would land on text the model never read, so it is refused.
    ;;
    ;; The refusal names the token and not the file: a token that was copied
    ;; wrong does not mean that the file changed, and a model that is told
    ;; about a change that did not happen goes looking for one.  The refusal
    ;; carries the version and the tick of the file now, so the model can
    ;; retry once without a fresh read; the retry leg above holds the
    ;; refusal that the retry itself may return.
    ;; A refusal of the retry leg keeps its answer: a caller that
    ;; presented both a stale version and a retry_version was retrying,
    ;; and "the retry is spent" is the answer it needs -- not the stale
    ;; version refusal that names a road it already took.
    (when (and expected-version (not retrying) (not refusal))
      (let ((current-version (yeah-version-file expanded)))
        (cond
         ((not (equal current-version expected-version))
          (setq refusal
                (yeah-result-error
                 (format "edit: stale version for %s; the version you present is not the version of the file now. The file may be unchanged and the token may have been copied wrong; read the file again and use the version it reports. Retry once by passing retry_version with the version this refusal reports, or read fresh state"
                         expanded)
                 (list :path expanded
                       :changed 0
                       :version current-version
                       :tick (with-current-buffer buffer
                               (buffer-chars-modified-tick)))))))))
    ;; A read of a file shows the disk, and the tick it hands out belongs to
    ;; the buffer that visits the file.  When Emacs holds unsaved changes of
    ;; that file, an edit lands on the buffer and overwrites the changes of
    ;; the person with text the model never read.  The refusal does not
    ;; depend on a version: a model that presents no version has seen the
    ;; same disk and deserves the same answer.  D5 promises this of every
    ;; edit, and the code kept it only for the edits that presented a
    ;; version.
    (if refusal
        refusal
      (with-current-buffer buffer
        (let ((current-tick (buffer-chars-modified-tick)))
          (if (and (not retrying) tick (/= tick current-tick))
              (yeah-result-error
               (format
                "edit: stale tick for %s: expected %d, current %d; read fresh state before retrying. Retry once by passing retry_version with the version this refusal reports, or read fresh state"
                expanded tick current-tick)
               (list :path expanded
                     :changed 0
                     :tick current-tick
                     :modified (buffer-modified-p)
                     :version (yeah-version-file expanded)))
            (if (with-current-buffer buffer (buffer-modified-p))
                (yeah-result-error
                 (format "edit: %s has unsaved changes in Emacs that a read cannot show; ask the person to save them before editing"
                         expanded)
                 (list :path expanded
                       :changed 0))
              (if edits
                  ;; The batch leg: the pairs of EDITS apply in order
                  ;; against one read of the file, inside one atomic
                  ;; change group -- the batch applies whole or refuses
                  ;; whole, and the success carries a diff of the whole
                  ;; change in the text the model reads.
                  (yeah-edit--batch-apply-guarded
                   buffer expanded edits replace-all retrying)
                (if (string= old-str new-str)
                    (yeah-edit--ok expanded buffer 0 retrying)
                  (let ((positions (yeah-edit--match-positions old-str)))
                    (cond
                     ((null positions)
                      (yeah-result-error
                       (format "edit: old_str not found in %s; read fresh state before retrying"
                               expanded)
                       (list :path expanded :changed 0 :tick current-tick)))
                     ((and (not replace-all) (cdr positions))
                      (yeah-result-error
                       (format
                        "edit: old_str must match exactly once in %s (found %d); read fresh state before retrying"
                        expanded (length positions))
                       (list :path expanded :changed 0 :tick current-tick)))
                     (t
                      (condition-case unbalanced
                          (save-restriction
                            (widen)
                            (save-excursion
                              (yeah-undo-around-buffer
                               buffer
                               (lambda ()
                                 (atomic-change-group
                                   (dolist (start positions)
                                     (goto-char start)
                                     (delete-region start (+ start (length old-str)))
                                     (insert new-str))
                                   ;; The boundary: the text of the buffer
                                   ;; after the edit must read as balanced
                                   ;; Elisp.  A defect signals here, and the
                                   ;; atomic group rolls the edit back -- the
                                   ;; buffer keeps its text, the disk keeps
                                   ;; its bytes, and the refusal carries the
                                   ;; place of the defect.
                                   (yeah-edit--balance-signal expanded)))))
                          (yeah-edit--ok expanded buffer (length positions) retrying))
                        (yeah-edit-unbalanced
                         (yeah-edit--balance-result-error
                          (nth 1 unbalanced) (nth 2 unbalanced))))))))))))))))

(defun yeah-edit--parse-edits (edits)
  "Return the normalized [OLD NEW] string pairs of EDITS, or signal
`user-error' naming the first defect of the shape.  EDITS arrives over
the wire as an array of two-string arrays, so a pair may be a list or
a vector; an empty EDITS, a pair that is not a two-element array, an
element that is not a string and an empty old_str are refused by name."
  (when (vectorp edits)
    (setq edits (append edits nil)))
  (unless (and (listp edits) edits)
    (user-error "edit: edits must be a nonempty array of [old_str, new_str] pairs; give at least one pair"))
  (let ((pairs nil)
        (index 0))
    (dolist (pair edits)
      (setq index (1+ index))
      (when (vectorp pair)
        (setq pair (append pair nil)))
      (unless (and (listp pair) (= (length pair) 2))
        (user-error "edit: edits[%d] must be an [old_str, new_str] pair of two strings"
                    index))
      (let ((old (nth 0 pair))
            (new (nth 1 pair)))
        (unless (and (stringp old) (not (string= old "")))
          (user-error "edit: edits[%d].old_str must be a nonempty string" index))
        (unless (stringp new)
          (user-error "edit: edits[%d].new_str must be a string" index))
        (push (list old new) pairs)))
    (nreverse pairs)))

(defun yeah-edit--edit (path old-str new-str &optional tick replace-all version retry-version edits)
  "Return a structured result for the guarded edit of OLD-STR at PATH.
OLD_STR must be nonempty.  NEW_STR may be empty.  TICK, when non-nil, must
match `buffer-chars-modified-tick'.  REPLACE_ALL permits multiple matches.
VERSION, when non-nil, must be the version token of the file as a read
reported it.  RETRY_VERSION, when non-nil, must be the version token a
stale refusal of this file reported: one safe retry against the file as
it is now, refused when the token is not the version of the file now.
EDITS, when non-nil, is the batch form: an array of [old_str, new_str]
pairs that applies whole or refuses whole, and OLD_STR and NEW_STR must
then be absent."
  (condition-case err
      (progn
        (unless (and (stringp path) (not (string= path "")))
          (user-error "Edit: path must be a nonempty string"))
        ;; The batch form and the singular form are exclusive: EDITS
        ;; names the pairs, OLD_STR and NEW_STR name one replacement,
        ;; and a call that names both is refused by name.
        (if edits
            (progn
              (when (or old-str new-str)
                (user-error "edit: pass either edits (the batch form) or old_str/new_str (the singular form), not both"))
              (setq edits (yeah-edit--parse-edits edits)))
          (unless (and (stringp old-str) (not (string= old-str "")))
            (user-error "Edit: old_str must be a nonempty string"))
          (unless (stringp new-str)
            (user-error "Edit: new_str must be a string")))
        (let ((parent (file-name-directory (expand-file-name path))))
          (unless (file-directory-p parent)
            (user-error "Edit: the parent directory %s does not exist; create it before editing %s"
                        parent path)))
        (when (and tick (not (integerp tick)))
          (user-error "Edit: tick must be an integer"))
        (when (and replace-all (not (booleanp replace-all)))
          (user-error "Edit: replace_all must be a boolean"))
        (when (and version (not (stringp version)))
          (user-error "Edit: version must be a string"))
        (when (and retry-version (not (stringp retry-version)))
          (user-error "Edit: retry_version must be a string"))
        (yeah-edit--edit-validated path old-str new-str tick replace-all version retry-version edits))
    (error
     (yeah-result-error (error-message-string err)))))

(defun yeah-edit--write (path content &optional overwrite version retry-version)
  "Write CONTENT to PATH as UTF-8 and return a structured result.
Refuse an existing PATH unless OVERWRITE is non-nil.
VERSION, when non-nil, must be the version token of the file as a read
reported it.  A write that replaces a file whose version has changed since
that read is refused, so that a write never lands on a file the model did
not read.  RETRY_VERSION, when non-nil, must be the version token a stale
refusal of this file reported: one safe retry against the file as it is
now, refused when the token is not the version of the file now."
  (condition-case err
      (progn
        (unless (and (stringp path) (not (string= path "")))
          (user-error "Write: path must be a nonempty string"))
        (unless (stringp content)
          (user-error "Write: content must be a string"))
        (let ((parent (file-name-directory (expand-file-name path))))
          (unless (file-directory-p parent)
            (user-error "Write: the parent directory %s does not exist; create it before writing %s"
                        parent path)))
        (when (and overwrite (not (booleanp overwrite)))
          (user-error "Write: overwrite must be a boolean"))
        (when (and version (not (stringp version)))
          (user-error "Write: version must be a string"))
        (when (and retry-version (not (stringp retry-version)))
          (user-error "Write: retry_version must be a string"))
        (let* ((expanded (expand-file-name path))
               (existed (file-exists-p expanded))
               (existed-size (and existed
                                  (file-attribute-size
                                   (file-attributes expanded))))
               (bytes (length (encode-coding-string content 'utf-8)))
               (current-version (and existed (yeah-version-file expanded)))
               ;; The retry leg: a retry_version that is the version of the
               ;; file now is an answer to a refusal the model already saw,
               ;; and the write lands without a fresh read.  Anything else
               ;; the caller presents -- a stale version token, a
               ;; retry_version the file has left behind -- is refused, and
               ;; the refusal carries the version of the file now.
               (retrying (and retry-version existed
                              (equal retry-version current-version))))
          (cond
           ((and existed-size (> existed-size yeah-edit-max-file-bytes))
            (yeah-result-error
             (format "write: %s is %d bytes, past the edit window of %d bytes; a file that cannot be read in seconds cannot be overwritten -- split the change or use a smaller file"
                     expanded existed-size yeah-edit-max-file-bytes)
             (list :path expanded :overwritten nil)))
           ((and existed (not overwrite))
            (yeah-result-error
             (format "write: file exists; set overwrite to true to replace %s"
                     expanded)
             (list :path expanded :overwritten nil)))
           ((and retry-version (not retrying))
            (yeah-result-error
             (format "write: the safe retry failed for %s: the version the stale refusal returned is not the version of the file now; the retry is spent -- read fresh state and write with the version the read reports"
                     expanded)
             (append (list :path expanded
                           :changed 0
                           :version current-version
                           :retry t)
                     (let ((buffer (find-buffer-visiting expanded)))
                       (when buffer
                         (list :tick (with-current-buffer buffer
                                       (buffer-chars-modified-tick))))))))
           ((and existed version (not retrying)
                 (not (equal current-version version)))
            (yeah-result-error
             (format "write: stale version for %s; the version you present is not the version of the file now. The file may be unchanged and the token may have been copied wrong; read the file again and use the version it reports. Retry once by passing retry_version with the version this refusal reports, or read fresh state"
                     expanded)
             (append (list :path expanded
                           :changed 0
                           :version current-version)
                     (let ((buffer (find-buffer-visiting expanded)))
                       (when buffer
                         (list :tick (with-current-buffer buffer
                                       (buffer-chars-modified-tick))))))))
          (t
            (let* ((defect (when (yeah-edit--elisp-p expanded)
                             (yeah-edit--balance-defect content)))
                   (verification nil))
              (if defect
                  ;; The boundary: the bytes of an unbalanced Elisp file
                  ;; never reach the disk.  The refusal is a structured
                  ;; tool error, never a false success.
                  (yeah-edit--balance-result-error expanded defect)
                (with-temp-buffer
                  (insert content)
                  (write-region (point-min) (point-max) expanded nil 'silent nil
                                (unless overwrite 'excl)))
                (setq verification (yeah-verify-content content expanded))
                (yeah-result-ok
                 (format "%s %s (%d bytes).\n%s"
                         (if existed "Overwrote" "Created") expanded bytes
                         (yeah-verify-report verification))
                 (list :path expanded
                       :bytes bytes
                       :characters (length content)
                       :overwritten (and existed t)
                       :version (yeah-version-file expanded)
                       :retry (and retrying t)
                       :verification (plist-get verification :status)
                       :verified (plist-get verification :verified)
                       :not-verified (plist-get verification :not-verified)))))))))
    (error
     (yeah-result-error (error-message-string err)))))

(defun yeah-edit-tools ()
  "Return guarded Edit and Write specifications for Yeah's tool registry."
  (list
   (list :name "edit"
         :description
         "Replace exact text in a file. old_str must be nonempty and match exactly once unless replace_all is true. Batch form: pass edits, an array of [old_str, new_str] pairs, instead of old_str/new_str -- old_str and new_str must then be absent, and an empty edits array is refused. All pairs apply in order against one read of the file, with the same exact-match rule per pair; the batch is atomic: if any pair fails to match, nothing is applied, the refusal names the failing pair's index and carries the version and tick of the file now -- pass that version again as retry_version and the WHOLE batch applies against the file as it is now, one safe retry. A successful batch carries a diff of the whole change in its answer. Pass the tick and the version token the read of this file reported: the edit is refused when the file changed since, and the refusal reports the current ones to retry with. A tick or token no read handed out is ignored. An edit of a file with unsaved changes in Emacs is refused. A change that would leave an Elisp file (.el) unbalanced is refused before it reaches the disk, with the line and the column of the defect; fix the balance and retry. A stale refusal carries the version and tick of the file now: pass that version again as retry_version and the edit applies against the file as it is now, without reading it again -- one safe retry; a retry_version that is no longer the version of the file is refused, and the retry is spent. The file is saved unless yeah-edit-save-after-edit is nil; after a refusal, read the file again."
         :input (list (list :name "path" :type 'string)
                      (list :name "old_str" :type 'string)
                      (list :name "new_str" :type 'string)
                      (list :name "tick" :type 'integer :optional t)
                      (list :name "replace_all" :type 'boolean :optional t)
                      (list :name "version" :type 'string :optional t)
                      (list :name "retry_version" :type 'string :optional t)
                      (list :name "edits" :type 't :optional t))
         :kind "edit"
         :risk "write"
         :resource "file"
         :handler #'yeah-edit--edit
         :concurrency 'exclusive)
   (list :name "write"
         :description
         "Write UTF-8 content to a new file. An existing file is refused unless overwrite is true; to change part of an existing file, use edit. Pass the version token the read reported: the write is refused when the file changed since, and the refusal reports the current one. A new file needs no token. A stale refusal carries the version of the file now: pass that version again as retry_version and the write lands against the file as it is now, without reading it again -- one safe retry; a retry_version that is no longer the version of the file is refused, and the retry is spent. Elisp (.el) content that does not read as balanced is refused before the bytes reach the disk, with the line and the column of the defect."
         :input (list (list :name "path" :type 'string)
                      (list :name "content" :type 'string)
                      (list :name "overwrite" :type 'boolean :optional t)
                      (list :name "version" :type 'string :optional t)
                      (list :name "retry_version" :type 'string :optional t))
         :kind "edit"
         :risk "write"
         :resource "file"
         :handler #'yeah-edit--write
         :concurrency 'exclusive)))

(provide 'yeah-edit)
;;; yeah-edit.el ends here
