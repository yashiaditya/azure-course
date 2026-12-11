const express = require('express');
const os = require('os');

const app = express();
app.use(express.json());

const orders = [{ id: 1, item: 'widget', qty: 3 }];
const version = process.env.APP_VERSION || 'dev';

app.get('/healthz', (_req, res) => res.json({ status: 'ok' }));
app.get('/', (_req, res) => res.json({ service: 'orders-api', version, pod: os.hostname() }));
app.get('/orders', (_req, res) => res.json(orders));
app.post('/orders', (req, res) => {
  const order = { id: orders.length + 1, ...req.body };
  orders.push(order);
  res.status(201).json(order);
});

const port = process.env.PORT || 8080;
const server = app.listen(port, () => console.log(`orders-api ${version} on :${port}`));

// Finish in-flight requests when Kubernetes stops the pod (zero-downtime rollouts).
process.on('SIGTERM', () => server.close(() => process.exit(0)));
