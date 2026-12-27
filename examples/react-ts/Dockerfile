# syntax=docker/dockerfile:1
# SPA React + TypeScript: descompacta o .zip JÁ CONSTRUÍDO E VERIFICADO pelo pipeline
# e serve com nginx sem root (porta 8080). Em produção, fixe as imagens base por @sha256:...
FROM busybox:stable AS unpack
COPY --from=artifacts *.zip /tmp/app.zip
RUN mkdir /site && unzip -q /tmp/app.zip -d /site

FROM nginxinc/nginx-unprivileged:stable-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=unpack /site /usr/share/nginx/html
EXPOSE 8080
