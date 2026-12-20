# syntax=docker/dockerfile:1.7

FROM node:22.23.1-bookworm-slim AS deps
WORKDIR /app
ENV NEXT_TELEMETRY_DISABLED=1 \
    NPM_CONFIG_AUDIT=false \
    NPM_CONFIG_FUND=false
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci

FROM node:22.23.1-bookworm-slim AS builder
WORKDIR /app
ENV NEXT_TELEMETRY_DISABLED=1

ARG NEXT_PUBLIC_SITE_URL
ARG NEXT_PUBLIC_SUPABASE_URL
ARG NEXT_PUBLIC_SUPABASE_ANON_KEY
ARG NEXT_PUBLIC_EMAIL
ARG NEXT_PUBLIC_EMAIL_HEALTH
ARG NEXT_PUBLIC_EMAIL_BEAUTY
ARG NEXT_PUBLIC_EMAIL_INFO
ARG NEXT_PUBLIC_PHONE
ARG NEXT_PUBLIC_TG_USERNAME
ARG NEXT_PUBLIC_WA_NUMBER
ARG NEXT_PUBLIC_GA_MEASUREMENT_ID
ARG NEXT_PUBLIC_YANDEX_METRICA_ID
ARG NEXT_PUBLIC_GOOGLE_SITE_VERIFICATION
ARG NEXT_PUBLIC_YANDEX_VERIFICATION

ENV NEXT_PUBLIC_SITE_URL=${NEXT_PUBLIC_SITE_URL} \
    NEXT_PUBLIC_SUPABASE_URL=${NEXT_PUBLIC_SUPABASE_URL} \
    NEXT_PUBLIC_SUPABASE_ANON_KEY=${NEXT_PUBLIC_SUPABASE_ANON_KEY} \
    NEXT_PUBLIC_EMAIL=${NEXT_PUBLIC_EMAIL} \
    NEXT_PUBLIC_EMAIL_HEALTH=${NEXT_PUBLIC_EMAIL_HEALTH} \
    NEXT_PUBLIC_EMAIL_BEAUTY=${NEXT_PUBLIC_EMAIL_BEAUTY} \
    NEXT_PUBLIC_EMAIL_INFO=${NEXT_PUBLIC_EMAIL_INFO} \
    NEXT_PUBLIC_PHONE=${NEXT_PUBLIC_PHONE} \
    NEXT_PUBLIC_TG_USERNAME=${NEXT_PUBLIC_TG_USERNAME} \
    NEXT_PUBLIC_WA_NUMBER=${NEXT_PUBLIC_WA_NUMBER} \
    NEXT_PUBLIC_GA_MEASUREMENT_ID=${NEXT_PUBLIC_GA_MEASUREMENT_ID} \
    NEXT_PUBLIC_YANDEX_METRICA_ID=${NEXT_PUBLIC_YANDEX_METRICA_ID} \
    NEXT_PUBLIC_GOOGLE_SITE_VERIFICATION=${NEXT_PUBLIC_GOOGLE_SITE_VERIFICATION} \
    NEXT_PUBLIC_YANDEX_VERIFICATION=${NEXT_PUBLIC_YANDEX_VERIFICATION}

COPY --from=deps /app/node_modules ./node_modules
COPY . .
RUN npm run build

FROM node:22.23.1-bookworm-slim AS runner
WORKDIR /app

ENV NODE_ENV=production \
    NEXT_TELEMETRY_DISABLED=1 \
    PORT=3000 \
    HOSTNAME=0.0.0.0

# The standalone server runs as `node server.js` and the healthcheck is a bare
# `node -e`, so npm is never invoked at runtime -- it is only present because
# the Node base image ships it. Dropping it removes the package manager and its
# bundled dependency tree (tar, sigstore, ip-address, picomatch,
# brace-expansion) from the production surface, which is what the Trivy
# HIGH/CRITICAL gate was reporting against.
RUN rm -rf /usr/local/lib/node_modules/npm \
    /usr/local/bin/npm \
    /usr/local/bin/npx

# Pull in Debian security fixes until the Node base image is rebuilt with them.
# A full `apt-get upgrade` (not a hand-maintained package list) installs every
# pending bookworm security update, so the Trivy HIGH/CRITICAL gate keeps
# passing as new advisories land instead of re-breaking CI each time one does
# (the previous surgical list covered only libpcre2/perl-base and went stale
# when apt, glibc, util-linux, pam, zlib and zstd fixes were published). It
# stays within the pinned bookworm release and installs no new packages.
RUN apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd --system --gid 1001 nodejs \
    && useradd --system --uid 1001 --gid nodejs --create-home nextjs

COPY --from=builder --chown=nextjs:nodejs /app/public ./public
COPY --from=builder --chown=nextjs:nodejs /app/.next/standalone ./
COPY --from=builder --chown=nextjs:nodejs /app/.next/static ./.next/static

RUN mkdir -p .next/cache /tmp \
    && chown -R nextjs:nodejs .next/cache /tmp

USER nextjs
EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:3000/api/health').then(r=>{if(!r.ok)process.exit(1)}).catch(()=>process.exit(1))"

CMD ["node", "server.js"]
