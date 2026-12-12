# One image for every lab machine (root-ca, issuing-ca, lab-server,
# branch-client, pathologist). Each container plays one role (see compose.yaml).
# Build context = the repository root.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        openssl ca-certificates curl nano less procps iputils-ping iproute2 \
        nginx python3 python3-flask python3-pip python3-reportlab testssl.sh \
    && rm -rf /var/lib/apt/lists/*

# PDF signing / validation (PAdES) for report signing tests TC-11, TC-12
RUN pip3 install --no-cache-dir --break-system-packages pyhanko pyhanko-cli pyhanko-certvalidator

COPY . /opt/pulsepoint-pki-lab

# Files edited on Windows may have CRLF line endings, which break bash and OpenSSL.
RUN find /opt/pulsepoint-pki-lab -type f \( -name '*.sh' -o -name '*.cnf' -o -name '*.txt' \
         -o -name '*.req' -o -name '*.conf' -o -name '*.py' -o -path '*/docker/bin/*' \) -exec sed -i 's/\r$//' {} + \
    && find /opt/pulsepoint-pki-lab -type f \( -name '*.sh' -o -name '*.py' -o -path '*/docker/bin/*' \) -exec chmod +x {} + \
    && rm -f /etc/nginx/sites-enabled/default

# Pasting into "docker compose exec ... bash" from Windows terminals adds hidden
# ^[[200~ ... ~ characters (bracketed paste) that break commands. Turn it off.
RUN echo "set enable-bracketed-paste off" >> /etc/inputrc

ENV PKI_HOME=/opt/pulsepoint \
    PATH="/opt/pulsepoint-pki-lab/pki/scripts/root-ca:/opt/pulsepoint-pki-lab/pki/scripts/issuing-ca:/opt/pulsepoint-pki-lab/pki/scripts/device:/opt/pulsepoint-pki-lab/docker/bin:${PATH}"

WORKDIR /root
CMD ["sleep", "infinity"]
