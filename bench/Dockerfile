# Image for tests B and D: Ubuntu 24.04 with exactly the same tools as WSL2 (test C),
# because both run the same linux-packages.sh.
# The image holds only tools. The engine source is mounted at /src when the container starts.
# Pinned to the exact image used on 2026-12-15, so every session uses the same base.
FROM ubuntu:24.04@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391

COPY linux-packages.sh /tmp/linux-packages.sh
# Strip Windows line endings in case the script was saved with CRLF.
RUN sed -i 's/\r$//' /tmp/linux-packages.sh \
 && bash /tmp/linux-packages.sh \
 && rm -rf /var/lib/apt/lists/* /tmp/linux-packages.sh

# Builds run as the normal user (uid 1000, "ubuntu" in this image), not as root,
# so files written into the mounted source belong to the same user as in WSL.
USER 1000:1000
WORKDIR /src
