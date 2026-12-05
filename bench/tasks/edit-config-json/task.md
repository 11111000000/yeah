# Move the port of the service

**Kind:** config-edit

## Prompt

```text
The task workspace is %workspace%. In `config.json`, change the port of the `api` service from 8080 to 9090. Keep the file valid JSON and change nothing else.
```

## Done means

- `python3 -c "import json; c=json.load(open('config.json')); assert c['services']['api']['port'] == 9090"` exits 0.
- The `web` port stays 3000 and the file stays valid JSON.
