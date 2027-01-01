;;; check-a-stale-edit-retries-once-against-the-returned-version.el --- one safe retry per stale refusal -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; W5 took the read round trip out of a stale failure: the edit and
;; write tools that fail stale answer with the version and tick of the
;; file now, and retry_version re-presents that version for one safe
;; retry that lands without a fresh read.  A second stale failure -- a
;; retry_version the file has left behind -- is refused, and the retry
;; is spent.
;;
;; The inverted control: the contract lives in two places that break
;; alone.
;;
;;   * the :input of the catalog declares retry_version.  With the
;;     declaration removed, a call that carries it is refused by the
;;     arity gate of the registry (`yeah-tools--check-args') before any
;;     handler runs; the retry tests then fail, and the catalog test
;;     fails by name.
;;   * the handlers carry the retry leg and its :retry mark.  With the
;;     leg removed, the retry call answers without :retry in its
;;     metadata; the retry tests then fail.
;;
;; The tests:
;;
;;   1. a stale edit is refused and its metadata carries :version+:tick;
;;   2. the retry lands with :retry t in its metadata;
;;   3. a second stale failure is refused and the file keeps its text;
;;   4. a stale write is refused and its metadata carries :version;
;;   5. the write retry lands with :retry t;
;;   6. a second stale write is refused and the file keeps its text;
;;   7. the catalog names retry_version -- in the text and in the
;;      :input of both tools;
;;   8. the same contract on the wire's form: gptel hands a plist of
;;      named arguments and a model that means no retry pads
;;      retry_version with "" -- the gate turns the empty string of an
;;      optional argument into nil, the wire answers the ordinary
;;      stale refusal with the version and tick of the file now, and
;;      its retry lands (edit);
;;   9. the same on the wire's write: a write of a new file that
;;      carries the padding creates the file, a stale write answers
;;      the ordinary stale refusal, and its retry lands.
;;
;; Exit codes: 0 -- the contract holds; 1 -- it does not.

;;; Code:

(require 'cl-lib)
(require 'yeah-edit)
(require 'yeah-files)
(require 'yeah-result)
(require 'yeah-tools)
(require 'yeah-version)

;; The registry the way the unit tests hold it: the edit and write
;; tools alone, nothing else of the catalog around them.
(yeah-tools-reset-for-test)
(yeah-tools-unregister "edit")
(yeah-tools-unregister "write")
(dolist (spec (yeah-edit-tools))
  (yeah-tools-register spec))

(defun check-stale-edit--read-version (path)
  "Return the version token that a read of PATH reports."
  (plist-get (plist-get (yeah-files--read path) :metadata) :version))

(defun check-stale-edit--disk-text (path)
  "Return PATH decoded as UTF-8, or nil when PATH cannot be read.
The nil is the answer of the inverted world: a write the contract
should have made never landed, and the check that reads it must
report the loss instead of dying before its list of failures."
  (condition-case nil
      (with-temp-buffer
        (let ((coding-system-for-read 'utf-8))
          (insert-file-contents path))
        (buffer-string))
    (error nil)))

(defun check-stale-edit--declares (spec name)
  "Return non-nil when the :input of SPEC declares the parameter NAME."
  (cl-member name (plist-get spec :input)
             :key (lambda (param) (plist-get param :name))
             :test 'equal))

(let* ((dir (make-temp-file "yeah-stale-retry" t))
       (failures nil))
  (cl-labels ((report (name condition)
               (unless condition (push name failures))))
    ;; 1. the stale edit is refused, and the refusal carries the state
    ;;    the retry needs.
    (let* ((path (expand-file-name "edit.txt" dir))
           (_ (with-temp-file path (insert "alpha beta")))
           (version (check-stale-edit--read-version path))
           (_ (with-temp-file path (insert "gamma delta")))
           (refused (yeah-tools-call
                     "edit" (list path "gamma" "omega" nil nil version)))
           (meta (plist-get refused :metadata)))
      (report "T1: the stale edit answered ok"
              (not (yeah-result-success-p refused)))
      (report "T1: the stale edit does not say stale version"
              (string-match-p "stale version" (plist-get refused :error)))
      (report "T1: the refusal carries no current version"
              (equal (yeah-version-file path) (plist-get meta :version)))
      (report "T1: the refusal carries no tick" (integerp (plist-get meta :tick)))
      ;; 2. the retry: the version the refusal returned, no fresh read.
      (let ((ok (yeah-tools-call
                 "edit" (list path "gamma" "omega" nil nil version
                              (plist-get meta :version)))))
        (report "T2: the retry did not land" (yeah-result-success-p ok))
        (report "T2: the retry carries no :retry mark"
                (eq t (plist-get (plist-get ok :metadata) :retry)))
        (report "T2: the retry lost text"
                (equal "omega delta" (check-stale-edit--disk-text path))))
      ;; 3. the retry is spent: a wrong token is a second stale failure.
      (let ((spent (yeah-tools-call
                    "edit" (list path "omega" "kappa" nil nil nil
                                 "wrong-token"))))
        (report "T3: the second stale failure answered ok"
                (not (yeah-result-success-p spent)))
        (report "T3: the second stale failure does not say the retry is spent"
                (string-match-p "the retry is spent" (plist-get spent :error)))
        (report "T3: the second stale failure changed the file"
                (equal "omega delta" (check-stale-edit--disk-text path)))))
    ;; 8. the wire's form: gptel hands a plist of named arguments, the
    ;;    schema of the catalog marks every argument, and a model that
    ;;    means no retry pads retry_version with "".  The normalization
    ;;    at the entry of the turn and the gate of the registry meet the
    ;;    padding: the empty string of an optional argument enters the
    ;;    handler as nil, so the wire answers the ordinary stale refusal
    ;;    -- with the version and tick of the file now -- and the retry
    ;;    lands.
    (let* ((wire (lambda (name args)
                   (yeah-tools-call name (yeah-tools-normalize-args name args))))
           (path (expand-file-name "wire-edit.txt" dir))
           (_ (with-temp-file path (insert "alpha beta")))
           (version (check-stale-edit--read-version path))
           (_ (with-temp-file path (insert "gamma delta")))
           (refused (funcall
                     wire "edit"
                     (list :path path :old_str "gamma" :new_str "omega"
                           :version version :retry_version "")))
           (meta (plist-get refused :metadata)))
      (report "T8: the wire's stale edit answered ok"
              (not (yeah-result-success-p refused)))
      (report "T8: the wire took the padded retry_version as an attempt"
              (string-match-p "stale version" (plist-get refused :error)))
      (report "T8: the wire's stale edit carries no current version"
              (equal (yeah-version-file path) (plist-get meta :version)))
      (report "T8: the wire's stale edit carries no tick"
              (integerp (plist-get meta :tick)))
      (let ((ok (funcall
                 wire "edit"
                 (list :path path :old_str "gamma" :new_str "omega"
                       :version version
                       :retry_version (plist-get meta :version)))))
        (report "T8: the wire's retry did not land" (yeah-result-success-p ok))
        (report "T8: the wire's retry carries no :retry mark"
                (eq t (plist-get (plist-get ok :metadata) :retry)))
        (report "T8: the wire's retry lost text"
                (equal "omega delta" (check-stale-edit--disk-text path)))))
    ;; 4. the stale write is refused, and the refusal carries the
    ;;    version of the file now.
    (let* ((path (expand-file-name "write.txt" dir))
           (_ (with-temp-file path (insert "alpha beta")))
           (version (check-stale-edit--read-version path))
           (_ (with-temp-file path (insert "gamma delta")))
           (refused (yeah-tools-call
                     "write" (list path "omega" t version)))
           (meta (plist-get refused :metadata)))
      (report "T4: the stale write answered ok"
              (not (yeah-result-success-p refused)))
      (report "T4: the stale write does not say stale version"
              (string-match-p "stale version" (plist-get refused :error)))
      (report "T4: the refusal carries no current version"
              (equal (yeah-version-file path) (plist-get meta :version)))
      ;; 5. the retry: the version the refusal returned, no fresh read.
      (let ((ok (yeah-tools-call
                 "write" (list path "omega" t version
                               (plist-get meta :version)))))
        (report "T5: the retry did not land" (yeah-result-success-p ok))
        (report "T5: the retry carries no :retry mark"
                (eq t (plist-get (plist-get ok :metadata) :retry)))
        (report "T5: the retry lost text"
                (equal "omega" (check-stale-edit--disk-text path))))
      ;; 6. the retry is spent: a wrong token is a second stale failure.
      (let ((spent (yeah-tools-call
                    "write" (list path "kappa" t version "wrong-token"))))
        (report "T6: the second stale failure answered ok"
                (not (yeah-result-success-p spent)))
        (report "T6: the second stale failure does not say the retry is spent"
                (string-match-p "the retry is spent" (plist-get spent :error)))
        (report "T6: the second stale failure changed the file"
                (equal "omega" (check-stale-edit--disk-text path)))))
    ;; 9. the wire's form of write: the same padding, and the case the
    ;;    padding broke hardest -- a write of a new file carried "" in
    ;;    retry_version and answered «the retry is spent» before the
    ;;    bytes reached the disk.  The wire's write of a new file
    ;;    creates the file; the wire's stale write answers the ordinary
    ;;    stale refusal, and its retry lands.
    (let* ((wire (lambda (name args)
                   (yeah-tools-call name (yeah-tools-normalize-args name args))))
           (fresh (expand-file-name "wire-write-new.txt" dir))
           (ok (funcall wire "write"
                        (list :path fresh :content "delta" :overwrite nil
                              :version nil :retry_version ""))))
      (report "T9: the wire's write of a new file answered an error"
              (yeah-result-success-p ok))
      (report "T9: the wire's write of a new file lost text"
              (equal "delta" (check-stale-edit--disk-text fresh)))
      (let* ((path (expand-file-name "wire-write.txt" dir))
             (_ (with-temp-file path (insert "alpha beta")))
             (version (check-stale-edit--read-version path))
             (_ (with-temp-file path (insert "gamma delta")))
             (refused (funcall
                       wire "write"
                       (list :path path :content "omega" :overwrite t
                             :version version :retry_version ""))))
        (report "T9: the wire's stale write answered ok"
                (not (yeah-result-success-p refused)))
        (report "T9: the wire took the padded retry_version as an attempt"
                (string-match-p "stale version" (plist-get refused :error)))
        (report "T9: the wire's stale write carries no current version"
                (equal (yeah-version-file path)
                       (plist-get (plist-get refused :metadata) :version)))
        (let ((retry (funcall
                      wire "write"
                      (list :path path :content "omega" :overwrite t
                            :version version
                            :retry_version
                            (plist-get (plist-get refused :metadata)
                                       :version)))))
          (report "T9: the wire's write retry did not land"
                  (yeah-result-success-p retry))
          (report "T9: the wire's write retry carries no :retry mark"
                  (eq t (plist-get (plist-get retry :metadata) :retry)))
          (report "T9: the wire's write retry lost text"
                  (equal "omega" (check-stale-edit--disk-text path))))))
    ;; 7. the catalog names retry_version: in the text the model reads
    ;;    and in the :input the registry validates against.
    (dolist (spec (yeah-edit-tools))
      (let ((name (plist-get spec :name)))
        (report (format "T7: the text of %s does not name retry_version" name)
                (and (stringp (plist-get spec :description))
                     (string-match-p "retry_version"
                                     (plist-get spec :description))))
        (report (format "T7: the input of %s declares no retry_version" name)
                (check-stale-edit--declares spec "retry_version")))))
  (ignore-errors (delete-directory dir t))
  (dolist (failure failures)
    (message "stale-retry: %s" failure))
  (if failures
      (progn
        (message "stale-retry: %d failure(s)" (length failures))
        (kill-emacs 1))
    (message "stale-retry: the retry holds")
    (kill-emacs 0)))

;;; check-a-stale-edit-retries-once-against-the-returned-version.el ends here.
