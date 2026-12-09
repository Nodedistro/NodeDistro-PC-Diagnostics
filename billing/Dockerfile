FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /srv/billing
COPY requirements.txt requirements-hosted.txt ./
RUN pip install --no-cache-dir -r requirements-hosted.txt && useradd --system --uid 10001 --no-create-home ndpc
COPY server.py neon_identity.py hosting.py wsgi.py catalog.json ./
USER 10001
EXPOSE 8765
CMD ["gunicorn","--bind","0.0.0.0:8765","--workers","1","--threads","4","--timeout","90","--access-logfile","/dev/null","wsgi:application"]
