FROM node:20-alpine
WORKDIR /app
COPY package.json ./
COPY server.mjs ./
ENV NODE_ENV=production PORT=8090 DATA_DIR=/data RETENTION_DAYS=60
EXPOSE 8090
VOLUME ["/data"]
CMD ["node", "server.mjs"]
