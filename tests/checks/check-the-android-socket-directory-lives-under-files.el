;;; check-the-android-socket-directory-lives-under-files.el -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; Wave F, stage 2 (the mobile service spawn): the sockets of the
;; service and its life on the port of Android live under the app's
;; files directory -- the HOME the port sets -- never under TMPDIR, the
;; cache Android may clear between launches.  A socket left in a cleared
;; cache is a socket the next owner cannot find and sweep, and the child
;; bound to it stays live with nobody naming it.  (The v0.74 phone
;; answered "no service on /data/data/org.yeah.mobile/cache/yeah-.../
;; yeah-service-mobile.sock", a path under the cache.)
;;
;; The check simulates the Android feature and asserts:
;;  1. on Android, yeah-life-directory is under HOME (files), not under
;;     TMPDIR, is created with mode 0700 and is stable across calls;
;;  2. off Android the existing roads are unchanged: XDG_RUNTIME_DIR
;;     when set, else TMPDIR/yeah-<uid>.
;;
;; Exit codes: 0 -- the Android socket directory lives under files;
;; 1 -- it lives under the cache or the old roads changed.

;;; Code:

(require 'cl-lib)
(require 'yeah-life)

(defvar check-android-socket--failures nil
  "Failures this check found.")

(defun check-android-socket--note (ok what)
  "Record WHAT unless OK holds."
  (unless ok (push what check-android-socket--failures)))

(defun check-android-socket--env (pairs)
  "Return `process-environment' with PAIRS set and other homes removed.
PAIRS is an alist of environment variable names to values."
  (let* ((names '("HOME" "TMPDIR" "XDG_RUNTIME_DIR" "XDG_DATA_HOME"))
         (kept (cl-remove-if
                (lambda (entry)
                  (member (car (split-string entry "=")) names))
                process-environment)))
    (append (mapcar (lambda (pair)
                      (concat (car pair) "=" (cdr pair)))
                    pairs)
            kept)))

(defun check-android-socket--with-feature (android thunk)
  "Call THUNK with the ANDROID feature reported by `featurep'."
  (let ((real (symbol-function 'featurep)))
    (cl-letf (((symbol-function 'featurep)
               (lambda (feature)
                 (or (and android (eq feature 'android))
                     (funcall real feature)))))
      (funcall thunk))))

(let* ((files (make-temp-file "yeah-android-files" t))
       (cache (make-temp-file "yeah-android-cache" t))
       (runtime (make-temp-file "yeah-android-runtime" t)))
  (unwind-protect
      (progn
        ;; 1. Android: under HOME (files), never under TMPDIR (cache).
        (let ((process-environment
               (check-android-socket--env
                (list (cons "HOME" files) (cons "TMPDIR" cache)))))
          (check-android-socket--with-feature
           t
           (lambda ()
             (let ((dir (yeah-life-directory)))
               (check-android-socket--note
                (string-prefix-p (file-name-as-directory files) dir)
                (format "the Android socket directory %S is not under the files directory %S"
                        dir files))
               (check-android-socket--note
                (not (string-prefix-p (file-name-as-directory cache) dir))
                (format "the Android socket directory %S sits under the cache %S"
                        dir cache))
               (check-android-socket--note
                (equal dir (expand-file-name ".local/share/yeah/run" files))
                (format "the Android socket directory is %S, not HOME/.local/share/yeah/run" dir))
               (check-android-socket--note
                (and (file-directory-p dir)
                     (eql (logand (file-modes dir) #o777) #o700))
                (format "the Android socket directory %S is not a 0700 directory" dir))
               (check-android-socket--note
                (equal dir (yeah-life-directory))
                "the Android socket directory is not stable across calls")))))
        ;; 2. XDG_RUNTIME_DIR still wins off Android.
        (let ((process-environment
               (check-android-socket--env
                (list (cons "HOME" files) (cons "TMPDIR" cache)
                      (cons "XDG_RUNTIME_DIR" runtime)))))
          (check-android-socket--with-feature
           nil
           (lambda ()
             (check-android-socket--note
              (equal (yeah-life-directory)
                     (expand-file-name "yeah" runtime))
              "the XDG_RUNTIME_DIR road changed off Android"))))
        ;; 3. The old TMPDIR road stays off Android.
        (let ((process-environment
               (check-android-socket--env
                (list (cons "HOME" files) (cons "TMPDIR" cache)))))
          (check-android-socket--with-feature
           nil
           (lambda ()
             (check-android-socket--note
              (equal (yeah-life-directory)
                     (expand-file-name (format "yeah-%d" (user-uid)) cache))
              "the TMPDIR road changed off Android")))))
    (dolist (dir (list files cache runtime))
      (ignore-errors (delete-directory dir t)))))

(dolist (failure check-android-socket--failures)
  (message "android-socket: %s" failure))
(kill-emacs (if check-android-socket--failures 1 0))

;;; check-the-android-socket-directory-lives-under-files.el ends here
