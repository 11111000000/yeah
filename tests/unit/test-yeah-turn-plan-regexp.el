;;; test-yeah-turn-plan-regexp.el --- the plan heuristic hears Russian -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2026  Petr Kosov
;;
;; This file is part of Yeah.
;;
;; Yeah is free software: you can redistribute it and/or modify
;; it under the terms of the Apache License, Version 2.0.

;;; Commentary:
;;
;; The plan heuristic is the nudge that keeps an announcing model honest.
;; A model that answers in Russian announces in Russian, and the heuristic
;; hears it: "Сейчас изучу файл" is a plan, "Проект разобран" is not.

;;; Code:

(require 'yeah-turn)

(ert-deftest yeah-turn-plan-regexp-hears-russian-plans ()
  "A Russian announcement of the next step matches the plan heuristic."
  (should (yeah-turn--plan-p "Сейчас изучу файл и напишу отчёт"))
  (should (yeah-turn--plan-p "Теперь проверю тесты"))
  (should (yeah-turn--plan-p "Далее я запущу сборку")))

(ert-deftest yeah-turn-plan-regexp-hears-english-plans ()
  "The English announcements still match."
  (should (yeah-turn--plan-p "I'll read the file next"))
  (should (yeah-turn--plan-p "Let me verify the tests")))

(ert-deftest yeah-turn-plan-regexp-leaves-results-alone ()
  "A completed-work statement in Russian is a result, not a plan."
  (should-not (yeah-turn--plan-p "Проект разобран: ядро изучено, отчёт написан"))
  (should-not (yeah-turn--plan-p "Тесты проходят: 512 из 512"))
  (should-not (yeah-turn--plan-p "Готово. Отчёт записан в docs/")))

(provide 'test-yeah-turn-plan-regexp)
;;; test-yeah-turn-plan-regexp.el ends here
