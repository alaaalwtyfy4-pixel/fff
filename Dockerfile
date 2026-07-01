# =============================================================================
# Agency Marketing OS — Render Multi-Stage Dockerfile
# =============================================================================
#
# Render clones the repo into its own build-context directory.
# We explicitly set PYTHONPATH=/workspace and COPY only the app/
# directory to /workspace/app/ so no matter how Render maps the
# source tree, the import chain is deterministic:
#
#   /workspace/            ← PYTHONPATH + WORKDIR
#   /workspace/app/        ← application package
#   /workspace/app/main.py ← entry point  (uvicorn app.main:app)
#   /workspace/app/core/   ← config, database, security, enums
#   /workspace/app/api/    ← routers & webhook endpoints
#   /workspace/app/models/ ← SQLAlchemy ORM models
#   /workspace/app/services/ ← business-logic & background workers
#   /workspace/app/scripts/  ← sanity checks & utilities

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~ Builder ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
FROM python:3.11-slim AS builder

RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential libpq-dev \
    && rm -rf /var/lib/apt/lists/*

RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

WORKDIR /build
COPY requirements.txt .
RUN pip install --no-cache-dir --upgrade pip \
    && pip install --no-cache-dir -r requirements.txt

# ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~ Runtime ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
FROM python:3.11-slim AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends libpq5 curl \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd -r appuser \
    && useradd -r -g appuser -d /workspace -s /sbin/nologin appuser

# Venv from builder
COPY --from=builder /opt/venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

# ---------- Critical Python-path setup (Render-compatible) ----------
ENV PYTHONPATH="/workspace"
ENV PYTHONUNBUFFERED=1

WORKDIR /workspace

# ---------- Application code ----------
# Only copy the app/ directory — prevents Render's build-context
# quirks from placing files where we don't expect them.
COPY --chown=appuser:appuser ./app /workspace/app

# Log directory
RUN mkdir -p /workspace/logs && chown -R appuser:appuser /workspace

USER appuser
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
    CMD curl -f http://localhost:8000/health || exit 1

# uvicorn resolves app.main:app via PYTHONPATH=/workspace →
# /workspace/app/main.py
CMD ["uvicorn", "app.main:app", \
     "--host", "0.0.0.0", \
     "--port", "8000", \
     "--workers", "4", \
     "--proxy-headers", \
     "--forwarded-allow-ips", "*"]
