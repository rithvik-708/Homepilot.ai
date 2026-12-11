# Stage 1: Build dependencies & compile TypeScript
FROM node:20-bookworm-slim AS builder

WORKDIR /app

RUN corepack enable && corepack prepare pnpm@12.6.0 --activate

# Copy root workspace configurations
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml turbo.json ./
COPY packages/mcp-streamable-http ./packages/mcp-streamable-http
COPY apps/mcp-server ./apps/mcp-server

# Install all dependencies including build-time tools
RUN pnpm install --frozen-lockfile

# Build streamable HTTP package and MCP server
RUN pnpm --filter @homepilot/mcp-streamable-http build
RUN pnpm --filter mcp-server build

# Stage 2: Minimal Production Runtime
FROM node:20-bookworm-slim AS runner

WORKDIR /app
ENV NODE_ENV=production

# Install glibc runtime libraries needed by onnxruntime-node
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

RUN corepack enable && corepack prepare pnpm@12.6.0 --activate

COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY packages/mcp-streamable-http/package.json ./packages/mcp-streamable-http/
COPY apps/mcp-server/package.json ./apps/mcp-server/

# Install only production dependencies
RUN pnpm install --prod --frozen-lockfile

# Copy built code and assets
COPY --from=builder /app/packages/mcp-streamable-http/dist ./packages/mcp-streamable-http/dist
COPY --from=builder /app/apps/mcp-server/dist ./apps/mcp-server/dist
COPY apps/mcp-server/models ./apps/mcp-server/models

WORKDIR /app/apps/mcp-server

EXPOSE 8080
CMD ["node", "dist/server.js"]
