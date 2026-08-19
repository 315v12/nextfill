FROM python:3.12-slim AS base

ARG WITH_AWS=0

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8080

WORKDIR /app

RUN adduser --disabled-password --gecos "" --uid 10001 nextfill

COPY requirements.txt requirements-aws.txt ./
RUN pip install --no-cache-dir -r requirements.txt \
    && if [ "${WITH_AWS:-0}" = "1" ]; then pip install --no-cache-dir -r requirements-aws.txt; fi

COPY app/ ./app/

USER 10001

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s \
  CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8080/healthz').status==200 else 1)"

# NOTE: a single worker is deliberate. The background poller lives in-process,
# so N workers would mean N concurrent logins to the processor portal and N
# divergent metric registries. Scale with threads, not workers.
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "1", "--threads", "8", \
     "--access-logfile", "-", "--error-logfile", "-", "app.main:app"]
