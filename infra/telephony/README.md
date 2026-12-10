# Telephony Benchmark Stack — Deploy Guide

Runs LiveKit + SIP bridge + backend + agent + cost dashboard on a single Contabo VPS.
Twilio calls land as real phone calls; cost data flows into the existing dashboard.

---

## Prerequisites

- Coolify running on your Contabo India VPS
- Domain pointed at the VPS (for HTTPS)
- Neon PostgreSQL connection string
- Gemini API key + Sarvam API key (+ DeepSeek key or fallback)
- Two Twilio phone numbers (one per pipeline)
- `lk` CLI installed on your machine for Step 4

---

## Step 1 — Set real secrets in the config files

Edit `livekit.yaml` — replace the placeholder key name and secret:
```yaml
keys:
  my-real-key-name: my-real-secret-32-chars-or-more
```

Edit `sip.yaml` — use the SAME values:
```yaml
api_key: my-real-key-name
api_secret: my-real-secret-32-chars-or-more
```

> These two files must agree. The agent and backend get the same values as
> `LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET` Coolify env vars.

---

## Step 2 — Add the stack in Coolify

1. In Coolify → **New Resource → Docker Compose**
2. Set the compose file path: `infra/telephony/docker-compose.coolify.yml`
3. Set the base path to the repo root (Coolify uses it to resolve `../../backend` etc.)
4. Set all env vars from `.env.example` in the Coolify environment panel

Required env vars:
| Variable | Value |
|----------|-------|
| `LIVEKIT_API_KEY` | Same key name as in `livekit.yaml` |
| `LIVEKIT_API_SECRET` | Same secret as in `livekit.yaml` |
| `LIVEKIT_URL` | `wss://your-domain.com:7880` |
| `DATABASE_URL` | Your Neon connection string |
| `JWT_SECRET` | Random 32+ char string |
| `GEMINI_API_KEY` | From Google AI Studio |
| `SARVAM_API_KEY` | From Sarvam AI console |
| `DEEPSEEK_API_KEY` | From OpenRouter |

5. **Deploy**. Wait for all containers to go green.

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

export LIVEKIT_URL=ws://your-vps-domain.com
export LIVEKIT_API_KEY=my-real-key-name
export LIVEKIT_API_SECRET=my-real-secret-32-chars-or-more
export TWILIO_GEMINI_NUMBER=+91XXXXXXXXXX
export TWILIO_SARVAM_NUMBER=+91XXXXXXXXXX

bash apply-sip.sh
```

This creates:
- 1 inbound SIP trunk (accepts calls to both numbers)
- 2 dispatch rules (routes each number to the right pipeline room)

---

## Step 5 — Configure Twilio

For each Twilio phone number, point it at your LiveKit SIP server using a TwiML Bin.

In Twilio Console → **TwiML Bins → Create new TwiML Bin**:

**Number A (Gemini Live):**
```xml
<?xml version="1.0" encoding="UTF-8"?>
<Response>
  <Dial>
    <Sip>sip:TWILIO_GEMINI_NUMBER@VPS_IP:5060</Sip>
  </Dial>
</Response>
```

**Number B (Sarvam pipeline):**
```xml
<?xml version="1.0" encoding="UTF-8"?>
<Response>
  <Dial>
    <Sip>sip:TWILIO_SARVAM_NUMBER@VPS_IP:5060</Sip>
  </Dial>
</Response>
```

Replace:
- `TWILIO_GEMINI_NUMBER` / `TWILIO_SARVAM_NUMBER` → E.164 phone numbers
- `VPS_IP` → your VPS public IP address

Then in **Twilio Console → Phone Numbers → Manage → Active Numbers**:
- Select number A → Voice & Fax → A call comes in → TwiML Bin → select the Gemini bin
- Select number B → same, select the Sarvam bin

---

## Step 6 — Verify

1. Open the cost dashboard at `https://your-domain.com`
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
