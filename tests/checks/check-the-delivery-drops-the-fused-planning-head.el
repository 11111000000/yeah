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
;; The live session of 2026-12-14 (session-2-b027d5) found the second
;; half of the defect: the raw 16 KiB tail held a bold-headed Russian
;; composition between planning before it and planning after it.  The
;; cleaner holds that middle composition, carries its bold heading back,
;; and drops both planning roads.
;;
;; Control (must answer exit 1):
;;   sed -i 's/(yeah-turn--select-cyrillic-composition answer)/answer/' \
;;     lib/yeah-turn.el
;;
;; Exit codes: 0 -- planning head and tail are cut; 1 -- the person
;; reads the planning.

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
  ;; The session-2-b027d5 shape: a folded raw tail opens mid-word, the
  ;; bold composition heading is fused to the preceding English
  ;; planning, and more English planning follows the Russian answer.
  (let* ((root (make-temp-file "yeah-bold-answer" t))
         (session (yeah-session-open "bold-answer" root))
         (turn (yeah-turn--make :session session :id "t-bold-answer"))
         (road (concat "The guidance says \"write it NOW as the plain text of your message...\" So this turn: answer text only, no tool call.\n\n"
                       "Actually, re-reading: the kernel may deliver raw thinking. I'll write the answer as the entire message text. If a nudge comes asking to finish, I'll call finish then.**Кто я**\n\n"
                       "Меня зовут Yeah — Emacs Agent Harness, ядро на Elisp и append-only журнал.\n\n"
                       "**Из чего я сделан**\n\n"
                       "Ядро — чистый Elisp; модель доставляет gptel; действия проходят через права и реестр.\n\n"
                       "Let me make the call."))
         (failures nil))
    (unwind-protect
        (let ((yeah-turn-delivery-thinking-max-chars 500))
          (yeah-turn--write-reasoning-seen turn road)
          (yeah-turn--flush-reasoning turn)
          (let ((delivered (yeah-turn--composed-answer turn)))
            (unless (string-prefix-p "**Кто я**" delivered)
              (push (format "the bold delivery opens with planning: %S"
                            (substring delivered 0 (min 100 (length delivered))))
                    failures))
            (unless (string-match-p "append-only журнал" delivered)
              (push "the cleaner cut the bold answer's body" failures))
            (unless (string-suffix-p "реестр." delivered)
              (push "the cleaner kept planning after the answer" failures))
            (when (or (string-match-p "e guidance" delivered)
                      (string-match-p "Let me make the call" delivered))
              (push "the delivery carries planning before or after the answer"
                    failures))))
      (ignore-errors (delete-directory root t)))
  (dolist (failure failures)
    (message "bold-answer: %s" failure))
  (if failures
      (kill-emacs 1)
    (kill-emacs 0))))

;;; check-the-delivery-drops-the-fused-planning-head.el ends here
