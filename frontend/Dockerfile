# ---- Stage 1: build the React app ----
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build

# ---- Stage 2: serve with unprivileged nginx (runs as uid 101 on port 8080) ----
# stable-alpine always points to the latest patched stable nginx release.
FROM nginxinc/nginx-unprivileged:stable-alpine

# Install every available Alpine security patch, then drop back to the non-root user
USER root
RUN apk upgrade --no-cache
USER 101

COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build --chown=101:101 /app/dist /usr/share/nginx/html
EXPOSE 8080
CMD ["nginx", "-g", "daemon off;"]
