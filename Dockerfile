# Use the official Node.js 22 image (Next.js 16 needs Node 20.9+)
# Base image from our copy in GitHub's registry, not Docker Hub (Dec 16 2026: GitHub's runners couldn't pull from
# Docker Hub). To change versions, add the new one to listingai-v2/self-hosting/scripts/mirror-images.sh first.
FROM ghcr.io/mappedby/mirror/node:22-alpine AS base

# Install dependencies only when needed
FROM base AS deps
# Check https://github.com/nodejs/docker-node/tree/b4117f9333da4138b03a546ec926ef50a31506c3#nodealpine to understand why libc6-compat might be needed.
RUN apk add --no-cache libc6-compat
WORKDIR /app

# Install dependencies based on the preferred package manager
COPY package.json package-lock.json* ./
RUN npm ci

# Rebuild the source code only when needed
FROM base AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .

# Next.js collects completely anonymous telemetry data about general usage.
# Learn more here: https://nextjs.org/telemetry
# Uncomment the following line in case you want to disable telemetry during the build.
ENV NEXT_TELEMETRY_DISABLED 1

# Brand toggle: "legacy" (Redstone Lake Cottagers Association) or "rala"
# (Redstone Area Lakes Association). Inlined at build time — see src/lib/branding.ts
ARG NEXT_PUBLIC_BRAND=legacy
ENV NEXT_PUBLIC_BRAND=$NEXT_PUBLIC_BRAND

RUN npm run build

# Production image, copy all the files and run next
FROM base AS runner
WORKDIR /app

ENV NODE_ENV production
# Uncomment the following line in case you want to disable telemetry during runtime.
ENV NEXT_TELEMETRY_DISABLED 1

RUN addgroup --system --gid 1001 nodejs
RUN adduser --system --uid 1001 nextjs

COPY --from=builder /app/public ./public

# Set the correct permission for prerender cache
RUN mkdir .next
RUN chown nextjs:nodejs .next

# Automatically leverage output traces to reduce image size
# https://nextjs.org/docs/advanced-features/output-file-tracing
COPY --from=builder --chown=nextjs:nodejs /app/.next/standalone ./
COPY --from=builder --chown=nextjs:nodejs /app/.next/static ./.next/static
COPY --from=builder --chown=nextjs:nodejs /app/scripts/runtime-supervisor.mjs ./runtime-supervisor.mjs

USER nextjs

EXPOSE 3000

ENV PORT 3000
# set hostname to localhost
ENV HOSTNAME "0.0.0.0"

# server.js is created by next build from the standalone output. The supervisor
# runs it as a child and deliberately exits non-zero if local liveness checks
# repeatedly fail, allowing Fly's on-failure restart policy to recover the VM.
# https://nextjs.org/docs/pages/api-reference/next-config-js/output
CMD ["node", "runtime-supervisor.mjs"]
