;;; test-yeah-turn-delivery-tail.el --- the folded tail and the clean head -*- lexical-binding: t; no-byte-compile: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.

;;; Commentary:

;; The live session of 2026-12-11 (session-3-ba4315) lost its answer
;; twice in one delivery.  The last-resort synthesis read the final
;; block of the thinking from the records of the journal while the
;; fold of the road still held its tail: the delivered answer stopped
;; mid-word, and the buffered closing paragraph left the journal as a
;; stray `reasoning' record written after the `finish' itself.  The
;; cleaner of the head then kept the raw text whole: its walk ran from
;; the head of the composition, saw no leading Cyrillic run (the
;; planning was English at a share of 0.04), and delivered English
;; meta-planning and a mid-sentence head together with the answer.
;;
;; The road here is the shape of that session: planning paragraphs of
;; Latin letters ahead of a Russian report, and a final piece of the
;; road too short for the fold to write on its own.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'yeah-session)
(require 'yeah-turn)

(defun yeah-delivery-tail-test--records (session type)
  "Return the records of TYPE the journal of SESSION holds, in order."
  (cl-loop
   for r in (plist-get session :records)
   when (equal (plist-get r :type) type)
   collect r))

(defun yeah-delivery-tail-test--wait (turn)
  "Wait until TURN is done, or ten seconds pass."
  (let ((deadline (+ (float-time) 10)))
    (while (and (not (yeah-turn-done turn))
                (< (float-time) deadline))
      (accept-process-output nil 0.02))))

(ert-deftest yeah-delivery-tail-cleaner-opens-at-the-cyrillic-run ()
  "The cleaner walks the paragraphs from the end and delivers the
trailing Cyrillic run: the planning ahead of it is left out, and the
delivery opens at a paragraph boundary, not mid-sentence."
  (let* ((root (make-temp-file "yeah-dtail-" t))
         (session (yeah-session-open "session-dtail" root))
         (turn (yeah-turn--make :session session :id "t-dtail"))
         (planning-1 "Keep paragraphs tight, vary lengths. Write it.")
         (planning-2 "The answer: a short report in Russian.")
         (answer-1 "Кто я: агент внутри Emacs, ядро на Elisp.")
         (answer-2 "Где я: каталог проекта, журнал рядом с ним.")
         (raw (concat planning-1 "\n\n" planning-2 "\n\n"
                      answer-1 "\n\n" answer-2)))
    (unwind-protect
        (progn
          (yeah-turn--write-reasoning-seen turn raw)
          (yeah-turn--flush-reasoning turn)
          (let ((delivered (yeah-turn--composed-answer turn)))
            (should (equal delivered
                           (concat answer-1 "\n\n" answer-2)))))
      (delete-directory root t))))

(ert-deftest yeah-delivery-tail-cleaner-keeps-raw-when-no-run ()
  "A composition without a trailing Cyrillic run keeps its raw shape:
the delivery never loses words it cannot classify."
  (let* ((root (make-temp-file "yeah-dtail2-" t))
         (session (yeah-session-open "session-dtail2" root))
         (turn (yeah-turn--make :session session :id "t-dtail2"))
         (raw "one paragraph of planning words, then the answer words."))
    (unwind-protect
        (progn
          (yeah-turn--write-reasoning-seen turn raw)
          (yeah-turn--flush-reasoning turn)
          (should (equal (yeah-turn--composed-answer turn) raw)))
      (delete-directory root t))))

(ert-deftest yeah-delivery-tail-seams-open-into-one-text ()
  "The glued seams of the stream open into one readable text: a
sentence end before an uppercase letter and a switch of the script
take one space; a dot between lowercase letters of one script keeps
its place, and the continuous road that joins mid-word keeps its word."
  (let ((repair #'yeah-turn--repair-answer-seams))
    (should (equal (funcall repair "two short sentences.Запрос по пути")
                   "two short sentences. Запрос по пути"))
    (should (equal (funcall repair "ничего не изменялось.The task asks me")
                   "ничего не изменялось. The task asks me"))
    (should (equal (funcall repair "назвал 450 клеймов.The task")
                   "назвал 450 клеймов. The task"))
    (should (equal (funcall repair "and call finish in the same turn.Оба вызова")
                   "and call finish in the same turn. Оба вызова"))
    ;; A dot between lowercase letters of one script is a name, not a seam.
    (should (equal (funcall repair "read spec.json and wave-i132") "read spec.json and wave-i132"))
    ;; Mid-word joins of one script keep their word.
    (should (equal (funcall repair "журнал, буфер") "журнал, буфер"))
    (should (equal (funcall repair "could be many") "could be many"))))

(ert-deftest yeah-delivery-tail-live-glued-answer-arrives-clean ()
  "The live shape of session-2-514de3 (2026-12-17): the model composed
its answer inside the thinking, the stream glued the seams of the
script and the sentence openings, and the English planning rode the
same paragraph on both sides of the Russian answer.  The delivery
opens the seams, drops the Latin planning at both ends, and the person
receives the two Russian sentences as one text."
  (let* ((root (make-temp-file "yeah-dtail-live-" t))
         (session (yeah-session-open "session-dtail-live" root))
         (turn (yeah-turn--make :session session :id "t-dtail-live"))
         (road (concat
                "The limit capped at 20 shown, but the metadata says \"20 of 450 elements\" — so the query named 450 claims total, showing first 20. Schema version is 7.\n\n"
                "Answer in Russian, two short sentences.Запрос по пути spec.json назвал версию схемы — 7. Запрос `claims[].id` назвал в общей сложности 450 клеймов (показаны первые 20), ничего не изменялось.The task asks me to call json-query on spec.json with schema_version query, then claims[].id query. Both have already been done in this run. The results: schema_version is 7, and claims[].id returned \"20 of 450 elements\" — so 450 claims total."))
         (expected "Запрос по пути spec.json назвал версию схемы — 7. Запрос `claims[].id` назвал в общей сложности 450 клеймов (показаны первые 20), ничего не изменялось."))
    (unwind-protect
        (progn
          (yeah-turn--write-reasoning-seen turn road)
          (yeah-turn--flush-reasoning turn)
          (let ((delivered (yeah-turn--composed-answer turn)))
            (should (equal delivered expected))
            (should-not (string-match-p "Answer in Russian" delivered))
            (should-not (string-match-p "The task asks me" delivered))
            (should-not (string-match-p "claims total" delivered))))
      (delete-directory root t))))

(ert-deftest yeah-delivery-tail-cleaner-drops-planning-before-and-after-bold-answer ()
  "The live shape of session-2-b027d5 has planning on both sides of
a bold-headed Russian composition.  The cleaner holds that middle
composition, carries its bold heading back into the answer, and drops
the planning before and after it."
  (let* ((root (make-temp-file "yeah-dtail-bold-" t))
         (session (yeah-session-open "session-dtail-bold" root))
         (turn (yeah-turn--make :session session :id "t-dtail-bold"))
         (head "The guidance says \"write it NOW as the plain text of your message... Do not call finish and do not call any tool.\" So this turn: answer text only, no tool call.\n\nActually, re-reading: the kernel may deliver raw thinking. I'll write the answer as the entire message text, no tool calls. If a nudge comes asking to finish, I'll call finish then.**Кто я**")
         (answer-1 "Меня зовут Yeah — Emacs Agent Harness, ядро на Elisp.")
         (answer-2 "Моя память — append-only журнал; действия проходят через права и реестр инструментов.")
         (answer-3 "Я умею читать себя журналом и обязан отвечать словами, а не мыслями.")
         (tail "Now the arithmetic for cache: I'll compute with calc after seeing fields.\n\nLet me make the call.")
         (road (concat head "\n\n" answer-1 "\n\n" answer-2 "\n\n" answer-3 "\n\n" tail)))
    (unwind-protect
        (progn
          (yeah-turn--write-reasoning-seen turn road)
          (yeah-turn--flush-reasoning turn)
          (let* ((delivered (yeah-turn--composed-answer turn))
                 (expected (concat "**Кто я**\n\n" answer-1 "\n\n" answer-2 "\n\n" answer-3)))
            (should (string-prefix-p "**Кто я**" delivered))
            (should (string-suffix-p answer-3 delivered))
            (should (equal delivered expected))
            (should-not (string-match-p "e guidance" delivered))
            (should-not (string-match-p "Let me make the call" delivered))))
      (delete-directory root t))))

(ert-deftest yeah-delivery-tail-synthesis-holds-the-folded-tail ()
  "A tail of the road the fold still holds at the settlement of a
lone `finish' reaches the delivered answer: the run flushes the fold
before it reads the final block of the thinking back from the journal.
The live session delivered its answer cut mid-word and carried the
closing paragraph out of the answer entirely."
  (let* ((root (make-temp-file "yeah-dtail3-" t))
         (session (yeah-session-open "session-dtail3" root))
         (asks 0)
         ;; The compositions are Latin on purpose: the cleaner then
         ;; delivers the raw text, so the test compares the road
         ;; itself and no cleaner judgement stands between them.
         (road-1 (concat (make-string 700 ?x)
                         " the first composition "))
         (road-2 (concat (make-string 600 ?a)
                         " the second composition "
                         (make-string 600 ?b)))
         (road-3 (concat (make-string 600 ?d)
                         " the third and final composition "
                         (make-string 600 ?e)))
         (tail (concat (make-string 100 ?c)
                       " END-OF-THE-COMPOSED-ANSWER"))
         (turn nil))
    (setq turn
          (yeah-turn-run
           session "answer the person"
           (lambda (_prompt callback)
             (setq asks (1+ asks))
             ;; Every ask composes fresh text: a refusal is a turn of
             ;; its own, and the provider writes a new road for it.
             (cond
              ((= asks 1)
               (funcall callback (cons 'reasoning road-1))
               (funcall callback
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list "the answer was delivered as text")
                                    nil))))
              ;; The second ask is refused with the synthesis demand.
              ((= asks 2)
               (funcall callback (cons 'reasoning road-2))
               (funcall callback
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list "the answer was delivered as text")
                                    nil))))
              ;; The third ask carries the road in two pieces: the big
              ;; one crosses the fold and is written out, the tail is
              ;; too short for the fold to write on its own.  The
              ;; finish comes right after, the way the wire delivered
              ;; it in the live session -- and the accepted finish
              ;; reads the block back from the journal while the tail
              ;; is still in the fold, unless the run settles the fold
              ;; first.
              (t
               (funcall callback (cons 'reasoning road-3))
               (funcall callback (cons 'reasoning tail))
               (funcall callback
                        (list 'tool-call
                              (list (list :name "finish")
                                    (list "the answer was delivered as text")
                                    nil))))))
           nil 60000 3))
    (unwind-protect
        (let* ((messages (yeah-delivery-tail-test--records session
                                                           "assistant-message"))
               (payload (and messages
                             (plist-get (car messages) :payload))))
          (should (eq (yeah-turn-state turn) 'completed))
          (should (>= asks 3))
          (should (= 1 (length messages)))
          (should (plist-get (car messages) :from-thinking))
          ;; The tail the fold held through the settlement closes the
          ;; delivered answer: nothing of the road is lost.
          (should (string-suffix-p tail payload))
          ;; No stray reasoning record travels after the finish: the
          ;; road is settled before the answer is written.
          (let* ((records (yeah-session-records session))
                 (after-finish nil)
                 (seen-finish nil))
            (dolist (record records)
              (when (equal "finish" (plist-get record :type))
                (setq seen-finish t))
              (when (and seen-finish
                         (equal "reasoning" (plist-get record :type)))
                (push record after-finish)))
            (should (null after-finish))))
      (delete-directory root t))))

(provide 'test-yeah-turn-delivery-tail)
;;; test-yeah-turn-delivery-tail.el ends here

(ert-deftest yeah-delivery-tail-strips-the-fused-latin-planning-head ()
  "Planning may fuse with the answer inside one paragraph: the live
session of 2026-12-13 (session-4-f960f0) delivered \"Then finish with
a short summary in Russian (the run report).Автопортрет...\" -- the
English sentence and the Cyrillic body without a blank line between.
The cleaner cuts the Latin sentence and delivers from the Cyrillic
answer (wave i112)."
  (let* ((root (make-temp-file "yeah-dtail-fused-" t))
         (session (yeah-session-open "session-dtail-fused" root))
         (turn (yeah-turn--make :session session :id "t-fused"))
         (raw "Then finish with a short summary in Russian (the run report).Автопортрет, составленный по показаниям приборов — всё ниже прочитано из журнала этой сессии. Кто говорит: ум zai_3. Ответ готов и длиннее порога обрывков, чтобы доставка состоялась с первого запроса."))
    (unwind-protect
        (progn
          (yeah-turn--write-reasoning-seen turn raw)
          (yeah-turn--flush-reasoning turn)
          (let ((delivered (yeah-turn--composed-answer turn)))
            (should (string-prefix-p "Автопортрет" delivered))
            (should-not (string-match-p "Then finish" delivered))
            (should (>= (length delivered)
                        yeah-turn-delivery-min-text-chars))))
      (ignore-errors (delete-directory root t)))))
