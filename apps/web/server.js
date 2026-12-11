// Front-end on App Service. Shows which slot/version is live (for slot-swap practice)
// and calls the Azure AI Foundry model with its managed identity (no API keys).
const express = require('express');
const { DefaultAzureCredential } = require('@azure/identity');

const app = express();
const version = process.env.APP_VERSION || 'v1';
const slot = process.env.SLOT_NAME || 'production';
const aiEndpoint = process.env.AZURE_OPENAI_ENDPOINT;
const aiDeployment = process.env.AZURE_OPENAI_DEPLOYMENT;
const credential = new DefaultAzureCredential();

app.get('/healthz', (_req, res) => res.json({ status: 'ok', version, slot }));

app.get('/', (_req, res) => {
  res.send(`<h1>Azure landing zone demo</h1>
    <p>Version <b>${version}</b> running in slot <b>${slot}</b></p>
    <form action="/ask"><input name="q" placeholder="Ask the AI model" size="40"><button>Ask</button></form>`);
});

app.get('/ask', async (req, res) => {
  if (!aiEndpoint) return res.status(503).send('AI not enabled (set enable_ai = true).');
  try {
    const token = await credential.getToken('https://cognitiveservices.azure.com/.default');
    const r = await fetch(
      `${aiEndpoint}openai/deployments/${aiDeployment}/chat/completions?api-version=2024-10-21`,
      {
        method: 'POST',
        headers: { Authorization: `Bearer ${token.token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          messages: [{ role: 'user', content: String(req.query.q || 'Say hello') }],
          max_tokens: 200,
        }),
      },
    );
    const data = await r.json();
    res.send(`<p>${data.choices?.[0]?.message?.content ?? JSON.stringify(data)}</p><a href="/">back</a>`);
  } catch (err) {
    res.status(500).send(`AI call failed: ${err.message}`);
  }
});

const port = process.env.PORT || 8080;
app.listen(port, () => console.log(`web ${version} (${slot}) on :${port}`));
