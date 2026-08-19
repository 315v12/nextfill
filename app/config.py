import os


def _int(key: str, default: int) -> int:
    try:
        return int(os.environ.get(key, default))
    except (TypeError, ValueError):
        return default


def _load_aws_secret() -> None:
    """Pull portal credentials from AWS Secrets Manager into the environment.

    Opt-in via AWS_SECRET_ID. Uses the EC2 instance role — no access keys on
    the box. Silently skipped if unset, so the demo provider and local runs
    need no AWS at all.
    """
    secret_id = os.environ.get("AWS_SECRET_ID")
    if not secret_id:
        return
    try:
        import json
        import boto3

        client = boto3.client(
            "secretsmanager", region_name=os.environ.get("AWS_REGION", "us-east-1")
        )
        payload = json.loads(client.get_secret_value(SecretId=secret_id)["SecretString"])
        for key, value in payload.items():
            os.environ.setdefault(key, value)
    except Exception as e:
        # Fail loudly at startup rather than presenting as an auth error later.
        raise RuntimeError(
            f"could not load secret {secret_id!r}: {type(e).__name__}: {e}"
        ) from e


_load_aws_secret()


class Config:
    PROVIDER = os.environ.get("PROVIDER", "demo")
    POLL_INTERVAL_SECONDS = _int("POLL_INTERVAL_SECONDS", 300)
    PORT = _int("PORT", 8080)
    LOG_LEVEL = os.environ.get("LOG_LEVEL", "INFO").upper()

    # Alert thresholds are published as metrics so Grafana and the rules file
    # read the same numbers the operator configured.
    LOW_CASH_DOLLARS = _int("LOW_CASH_DOLLARS", 2000)
    CRITICAL_CASH_DOLLARS = _int("CRITICAL_CASH_DOLLARS", 500)

    # Comma-separated terminal IDs, if your provider needs them
    TERMINAL_IDS = os.environ.get("TERMINAL_IDS", "")
