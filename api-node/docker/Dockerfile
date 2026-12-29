FROM node:26-alpine
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY src src
COPY scripts scripts
COPY migrations migrations
COPY fonts fonts
USER node
CMD ["node", "src/main.ts"]
