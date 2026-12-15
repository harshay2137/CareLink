# ---- Stage 1: build the React app ----
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build

# ---- Stage 2: serve with nginx from Alpine's own, quickly-patched package repo ----
# (The nginx.org-based images can lag behind security releases.)
FROM alpine:3.25

# Latest Alpine security patches + nginx
RUN apk upgrade --no-cache && apk add --no-cache nginx

# Dedicated numeric non-root user (10101 does not clash with the nginx package's own user)
RUN addgroup -S -g 10101 web && adduser -S -D -H -u 10101 -G web web

# Writable dirs for the non-root user; logs go to stdout/stderr
RUN rm -f /etc/nginx/http.d/default.conf \
 && mkdir -p /usr/share/nginx/html /var/log/nginx /var/lib/nginx/tmp /run/nginx \
 && ln -sf /dev/stdout /var/log/nginx/access.log \
 && ln -sf /dev/stderr /var/log/nginx/error.log \
 && chown -R 10101:10101 /usr/share/nginx /var/log/nginx /var/lib/nginx /run/nginx

COPY nginx-main.conf /etc/nginx/nginx.conf
COPY nginx.conf /etc/nginx/http.d/carelink.conf
COPY --from=build --chown=10101:10101 /app/dist /usr/share/nginx/html

USER 10101
EXPOSE 8080
CMD ["nginx", "-g", "daemon off;"]
