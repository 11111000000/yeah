import config

def retry_limit():
    return config.MAX_RETRIES

if __name__ == "__main__":
    print(retry_limit())
