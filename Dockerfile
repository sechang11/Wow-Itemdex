# Itemdex as one container, the way Railway runs it: `serve --collect` keeps collecting and serves
# the website from the same process, so both use one database file. Put that file on a volume:
# on Railway, dex.py finds the volume by itself (RAILWAY_VOLUME_MOUNT_PATH); elsewhere, set ITEMDEX_DB.
FROM python:3.12-slim

# Logs show up as they happen; no .pyc files in the image.
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1

WORKDIR /app
COPY dex.py ./
COPY itemdex ./itemdex

# Listens on $PORT (Railway sets it) or 8787. API keys come from the host's environment variables.
CMD ["python", "dex.py", "serve", "--collect", "--host", "0.0.0.0"]
