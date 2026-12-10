# Telephony Benchmark Stack — Deploy Guide

Runs LiveKit + SIP bridge + backend + agent + cost dashboard on a single Contabo VPS.
Twilio calls land as real phone calls; cost data flows into the existing dashboard.

---

## Prerequisites

- Coolify running on your Contabo India VPS (IP: 82.180.144.69)
- Two subdomains pointed at the VPS:
  - `voicetest.qdeploy.online` → cost dashboard
  - `livekit.qdeploy.online` → LiveKit server (WSS)
- Gemini API key + Sarvam API key (+ DeepSeek key)
- Two Twilio phone numbers (one per pipeline)
- `lk` CLI installed on your machine for Step 4

No external database needed — PostgreSQL runs as a container in this stack.

---

## Step 1 — Set real secrets in the config files

The generated key/secret pair for this stack is already in `.env.example`.
You just need to put the same values into the two YAML config files.

Edit `livekit.yaml`:
```yaml
keys:
  tel-prod-key: b4bafb5836fd8e3f6fe70725cdfb2584ce3606a3cb373d6cf2d2819dc0b3bd30
```

Edit `sip.yaml`:
```yaml
api_key: tel-prod-key
api_secret: b4bafb5836fd8e3f6fe70725cdfb2584ce3606a3cb373d6cf2d2819dc0b3bd30
```

These values must match. The backend and agent get the same values via
`LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET` Coolify env vars.

> To use Coolify File Mounts instead of editing the git files: in the Coolify
> UI for this service, go to File Mounts and paste the full YAML content with
> real values. The git-committed files keep placeholder values (safe to commit).

---

## Step 2 — Add the stack in Coolify

1. In Coolify → **New Resource → Docker Compose**
2. Set the compose file path: `infra/telephony/docker-compose.coolify.yml`
3. Set the base directory to the repo root (so `../../backend` etc. resolve correctly)

**Domains** — assign in the Coolify service settings:
| Service | Domain |
|---------|--------|
| `cost-ui` | `voicetest.qdeploy.online` |
| `livekit` | `livekit.qdeploy.online` |

**Environment variables** — paste all of these in the Coolify env panel:
| Variable | Value |
|----------|-------|
| `POSTGRES_PASSWORD` | Any strong password |
| `LIVEKIT_API_KEY` | `tel-prod-key` |
| `LIVEKIT_API_SECRET` | `b4bafb5836fd8e3f6fe70725cdfb2584ce3606a3cb373d6cf2d2819dc0b3bd30` |
| `LIVEKIT_PUBLIC_URL` | `wss://livekit.qdeploy.online` |
| `JWT_SECRET` | `119e3648de6cf9ad2d08448ff20bd6af7233b2c445db8a44dd4cffa7cc0b2141` |
| `ADMIN_EMAIL` | `admin@seagull.com` |
| `ADMIN_PASSWORD` | Your admin password |
| `FRONTEND_URL` | `https://voicetest.qdeploy.online` |
| `GEMINI_API_KEY` | From Google AI Studio |
| `SARVAM_API_KEY` | From Sarvam AI console |
| `DEEPSEEK_API_KEY` | From OpenRouter |
| `GEMINI_LIVE_MODEL` | `gemini-2.5-flash-native-audio-preview-12-2025` |
| `SARVAM_TTS_MODEL` | `bulbul:v3` |
| `SARVAM_TTS_SPEAKER` | `priya` |
| `DEEPSEEK_BASE_URL` | `https://openrouter.ai/api/v1` |
| `DEEPSEEK_MODEL` | `deepseek/deepseek-chat` |

4. **Deploy**. On first boot the backend container will run migrations + seed
   (takes ~30s). Wait for all 6 containers to go green.

---

## Step 3 — Open VPS firewall ports

**UFW is currently inactive on this VPS** (`ufw status: inactive`). iptables INPUT policy
is ACCEPT, so all ports are open at the OS level once a Docker container binds them.
No `ufw` commands needed.

**Do check the Contabo control panel** (SVM → Networking → Firewall) to confirm there
is no cloud-level firewall blocking ports 5060 or 10000–10200. If a Contabo firewall
rule exists, add allow rules there for:
- Port 5060 UDP + TCP (SIP signaling)
- Port range 10000–10200 UDP (RTP audio)

If you ever enable UFW on this server in the future, run these before starting the stack:
```bash
ufw allow 5060/udp
ufw allow 5060/tcp
ufw allow 10000:10200/udp
ufw allow 7881/tcp
ufw allow 7882/udp
ufw reload
```

Also ensure ports `7881/tcp` and `7882/udp` are open (WebRTC — may already be open
from the charges-calculator stack).

---

## Step 4 — Apply SIP dispatch rules

Install the `lk` CLI on your local machine:
```bash
# Linux/macOS
curl -sSL https://github.com/livekit/livekit-cli/releases/latest/download/lk_linux_amd64.tar.gz | tar xz -C /usr/local/bin/
# or download from https://github.com/livekit/livekit-cli/releases
```

Then run:
```bash
cd infra/telephony

export LIVEKIT_URL=wss://livekit.qdeploy.online
export LIVEKIT_API_KEY=tel-prod-key
export LIVEKIT_API_SECRET=b4bafb5836fd8e3f6fe70725cdfb2584ce3606a3cb373d6cf2d2819dc0b3bd30
export TWILIO_GEMINI_NUMBER=+91XXXXXXXXXX   # replace
export TWILIO_SARVAM_NUMBER=+91XXXXXXXXXX   # replace

bash apply-sip.sh
```

This creates:
- 1 inbound SIP trunk (accepts calls to both numbers)
- 2 dispatch rules (routes each number to the right pipeline room)

---

## Step 5 — Configure Twilio

For each Twilio phone number, point it at your LiveKit SIP server using a TwiML Bin.

In Twilio Console → **TwiML Bins → Create new TwiML Bin**:

**Number A (Gemini Live):** replace `+91GEMINI` with your actual E.164 number
```xml
<?xml version="1.0" encoding="UTF-8"?>
<Response>
  <Dial>
    <Sip>sip:+91GEMINI@82.180.144.69:5060</Sip>
  </Dial>
</Response>
```

**Number B (Sarvam pipeline):** replace `+91SARVAM` with your actual E.164 number
```xml
<?xml version="1.0" encoding="UTF-8"?>
<Response>
  <Dial>
    <Sip>sip:+91SARVAM@82.180.144.69:5060</Sip>
  </Dial>
</Response>
```

Then in **Twilio Console → Phone Numbers → Manage → Active Numbers**:
- Select number A → Voice & Fax → A call comes in → TwiML Bin → select the Gemini bin
- Select number B → same → select the Sarvam bin

---

## Step 6 — Verify

1. Open the cost dashboard at `https://voicetest.qdeploy.online`
2. Call Twilio number A from any phone
3. After the call ends, refresh the dashboard → you should see a `GEMINI_LIVE` row
4. Call Twilio number B → you should see a `SARVAM_PIPELINE` row

> **Note:** Cost data only appears after Piece 2 (agent SIP fix) and Piece 3 (backend
> `sip-create` endpoint) are also deployed. Without those pieces, the call connects and
> audio works but the DemoCall row is never created and the dashboard stays empty.
> See `telephony-plan.md` for the full piece list.

---

## Troubleshooting

| Symptom | Likely cause |
|---------|-------------|
| Call connects but no audio | RTP ports 10000-10200 not open on VPS firewall |
| SIP INVITE rejected | Port 5060 not open, or livekit-sip container not healthy |
| Agent doesn't start | livekit.yaml and sip.yaml keys don't match |
| Dashboard stays empty after call | Piece 2 / Piece 3 not yet deployed |
| `apply-sip.sh` fails auth | LIVEKIT_API_KEY/SECRET don't match what's in livekit.yaml |

---

## Port reference

| Port | Protocol | Exposed by | Purpose |
|------|----------|-----------|---------|
| 7880 | TCP | Coolify/Traefik | LiveKit WSS (browser + agent) |
| 7881 | TCP | Host | WebRTC TCP fallback |
| 7882 | UDP | Host | WebRTC audio (browser calls) |
| 5060 | UDP + TCP | Host | SIP signaling (Twilio → LiveKit SIP) |
| 10000–10200 | UDP | Host | RTP audio (Twilio voice packets) |
| 4321 | TCP | Coolify/Traefik | Cost dashboard HTTPS |
