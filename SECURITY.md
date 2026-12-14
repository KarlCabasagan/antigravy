# Security & Acceptable Use Policy

## Hosted Model Routing

`agy-ka` and **Antigravy** connect exclusively to the hosted **Karulito Gateway** (`https://karulito-gateway.vercel.app`) using an authenticated OpenAI-compatible protocol.

- **No upstream probing:** Automated scanning, scraping, fuzzing, or attempting to enumerate or trace backend model infrastructure is strictly prohibited.
- **Privacy notice:** Prompts routed through Karulito specialty models are processed by hosted inference providers and may be logged for quality and service improvement. Do not send secrets, API keys, credentials, or sensitive personal/production data.
- **Side-by-side isolation:** Your default Google sign-in for `agy` and the standard Antigravity Desktop App remains untouched unless you explicitly opt into global mode via `agy-ka enable`.
