# Image of scripts/to-markdown.sh: Python and the PDF reader, apart from the suite image.
# why digest: the same interpreter on every machine; the packages are pinned in requirements.txt
FROM python:3.12-slim@sha256:d348349087e79cfc52b4a3eda389c62ff9cee8f71f01cafb9e0f4e3e7eb70c14
COPY requirements.txt /app/
RUN pip install --no-cache-dir --require-hashes --no-deps --only-binary=:all: -r /app/requirements.txt
COPY convert.py /app/
USER 65534:65534
# Arguments of a run: the time limit in seconds, then the extension of the document.
ENTRYPOINT ["/bin/sh", "-c", "exec timeout -s KILL \"$1\" python -I /app/convert.py \"$2\"", "convert"]
