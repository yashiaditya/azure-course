# Dependencies in their own layer so code changes don't reinstall packages (faster cached builds).
FROM node:20-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN npm install --omit=dev

FROM node:20-alpine
WORKDIR /app
ENV NODE_ENV=production
COPY --from=deps /app/node_modules ./node_modules
COPY . .
USER 1000
EXPOSE 8080
CMD ["node", "server.js"]
