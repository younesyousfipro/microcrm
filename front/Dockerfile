# Image of the MicroCRM front end: the Angular application, served by Caddy.
#
# Two stages: the first one builds the static files (HTML, JavaScript, CSS)
# with Node, the second one only keeps these files and the Caddy web server.
# Node and the npm packages never reach the image that runs.
#
# Build it from this folder:   docker build -t microcrm-front front/


# ---------------------------------------------------------------------------
# 1. Build the static files
# ---------------------------------------------------------------------------
# Same Node as the test-front job
FROM node:24-alpine AS build
WORKDIR /src

# The dependency list first, then the download. Docker keeps this layer in
# cache as long as package-lock.json does not change, so changing a line of
# code does not download every package again.
COPY package.json package-lock.json ./
RUN npm ci

# Then the code, built with the production settings of angular.json
# (minified files)
COPY . .
RUN npm run build


# ---------------------------------------------------------------------------
# 2. Serve the files with Caddy
# ---------------------------------------------------------------------------
# Official Caddy image, on Alpine. The "2" tag follows every release and
# security fix of Caddy 2 and of Alpine: each build picks them up, and Trivy
# checks the result in the pipeline.
FROM caddy:2-alpine

# Install the Alpine security fixes published since the base image was
# built (same reason as in the back image)
RUN apk upgrade --no-cache

# A user without rights: if someone takes control of the web server, they do
# not get root inside the container. Caddy keeps its state in /config and
# /data, which the official image leaves writable for any user.
RUN addgroup -S app && adduser -S app -G app

# The official image starts Caddy with this configuration file
COPY Caddyfile /etc/caddy/Caddyfile
COPY --from=build /src/dist/microcrm/browser /srv
USER app

# 8080 and not 80: ports below 1024 are reserved to root. (The base image
# also lists 80, 443 and 2019; nothing listens there from outside.)
EXPOSE 8080

# Docker marks the container "unhealthy" when Caddy stops answering.
# wget comes with Alpine.
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s \
    CMD wget -q -O /dev/null http://localhost:8080/ || exit 1
