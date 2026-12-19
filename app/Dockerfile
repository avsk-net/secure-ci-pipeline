# python:3.12-slim, pinned by digest (a tag can be repointed; a digest cannot).
FROM python:3.12-slim@sha256:0f59c3b79279cf86522808185036a94dea807d1588f3c954763aeb2b380e15d6
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app
WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY src/notes ./notes
USER 10001
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/healthz', timeout=2)"]
CMD ["uvicorn", "notes.main:app", "--host", "0.0.0.0", "--port", "8080", "--no-access-log"]
