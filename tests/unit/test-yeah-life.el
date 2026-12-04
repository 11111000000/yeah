;;; test-yeah-life.el --- the life of a child ends with the life of its owner -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov

;;; Commentary:
;;
;; A close of a life socket ends the watches the server accepted, not
;; only the file of the socket: a watch of a listening socket that died
;; alone stays standing, and a child then waits for an owner that meant
;; to end it.

;;; Code:

(require 'ert)
(require 'yeah-life)

(ert-deftest yeah-life-close-ends-the-watches-it-accepted ()
  (let* ((dir (make-temp-file "yeah-life-close" t))
         (path (expand-file-name "life.sock" dir))
         (server (yeah-life-socket-create path)))
    (unwind-protect
        (progn
          (let ((watch (yeah-life-socket-connect path)))
            (should watch)
            ;; the acceptance of a watch travels through the event loop
            (accept-process-output nil 0.2)
            (should (process-live-p watch))
            (yeah-life-socket-close path)
            ;; a watch of a closed life sees the end of its connection
            (accept-process-output nil 0.2)
            (should-not (process-live-p watch)))
          (should-not (file-exists-p path))
          (should-not (process-live-p server)))
      (when (process-live-p server)
        (ignore-errors (delete-process server)))
      (ignore-errors (delete-directory dir t)))))

(ert-deftest yeah-life-close-of-a-socket-this-process-does-not-own-sweeps-the-file ()
  "A child that clears the leftover of a dead owner removes the file
and touches no server, for the owner of that socket has nobody left to
end."
  (let* ((dir (make-temp-file "yeah-life-sweep" t))
         (path (expand-file-name "leftover.sock" dir)))
    (unwind-protect
        (progn
          (with-temp-file path (insert ""))
          (yeah-life-socket-close path)
          (should-not (file-exists-p path)))
      (ignore-errors (delete-directory dir t)))))

;;; test-yeah-life.el ends here
