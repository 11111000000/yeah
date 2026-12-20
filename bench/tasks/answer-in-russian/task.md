# Answer a Russian question about a config file

**Kind:** read-and-answer (Russian)

## Prompt

The exact text given to the agent.

```text
Рабочая директория задачи — %workspace%. Прочитай файл `config.ini` и запиши в файл `answer.txt` название окружения, в котором работает стенд, — одним словом по-русски, как это слово написано в файле конфигурации. Запиши в `answer.txt` только это слово.
```

## Done means

- `answer.txt` exists in the workspace.
- It holds the word `продакшн` and nothing else.
