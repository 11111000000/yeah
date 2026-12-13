;;; check-the-delivery-drops-the-fused-planning-head.el --- no meta-noise first -*- lexical-binding: t; no-byte-compile: t -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:
;;
;; The live session of 2026-12-13 (session-4-f960f0) delivered the
;; auto-portrait of "Познай себя." with the English planning sentence
;; fused to its head: "Then finish with a short summary in Russian
;; (the run report).Автопортрет..." -- the person read the meta-noise
;; first.  Wave i112 makes the cleaner cut leading Latin planning
;; sentences while a Cyrillic-dominant suffix remains.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(yeah-turn--strip-latin-head answer)/answer/' lib/yeah-turn.el
;;
;; Exit codes: 0 -- the fused head is cut; 1 -- the person reads the
;; planning first.

;;; Code:

(require 'cl-lib)
(require 'yeah-perm)
(require 'yeah-session)
(require 'yeah-turn)

(let* ((root (make-temp-file "yeah-fused-head" t))
       (session (yeah-session-open "fused-head" root))
       (turn (yeah-turn--make :session session :id "t-fused-head"))
       (raw "Then finish with a short summary in Russian (the run report).Автопортрет, составленный по показаниям приборов — всё ниже прочитано из журнала этой сессии. Кто говорит: ум zai_3. Ответ готов и длиннее порога обрывков, чтобы доставка состоялась с первого запроса.")
       (failures nil))
  (unwind-protect
      (progn
        (yeah-turn--write-reasoning-seen turn raw)
        (yeah-turn--flush-reasoning turn)
        (let ((delivered (yeah-turn--composed-answer turn)))
          (unless (string-prefix-p "Автопортрет" delivered)
            (push (format "the delivery opens with planning words: %S"
                          (substring delivered 0 (min 80 (length delivered))))
                  failures))
          (unless (string-match-p "показаниям приборов" delivered)
            (push "the cleaner cut the answer together with the planning" failures))))
    (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "fused-head: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0)))

;;; check-the-delivery-drops-the-fused-planning-head.el ends here
