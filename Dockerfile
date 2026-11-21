FROM node:20-slim

# Install Chromium and required fonts for deterministic PDF generation
RUN apt-get update && apt-get install -y --no-install-recommends \
    chromium \
    fonts-liberation \
    fonts-noto-color-emoji \
    fonts-noto-cjk \
    fontconfig \
    ca-certificates \
    curl \
    && rm -rf /var/lib/apt/lists/*

ENV PUPPETEER_SKIP_CHROMIUM_DOWNLOAD=true \
    PUPPETEER_EXECUTABLE_PATH=/usr/bin/chromium \
    NODE_ENV=production \
    PORT=3000

WORKDIR /app

# Copy application files
COPY CloudMarkDownConverter/backend ./backend
COPY CloudMarkDownConverter/frontend ./frontend

WORKDIR /app/backend

EXPOSE 3000
USER node

CMD ["node", "server.js"]


