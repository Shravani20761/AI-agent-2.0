# VoiceCRM Telephony Benchmark Plan

**Goal:** Replace browser-based WebRTC testing with real phone calls via Twilio PSTN → LiveKit SIP.
Both pipelines (Gemini Live, Sarvam+LLM) are callable on separate Twilio numbers.
All cost data flows into the existing cost dashboard — no dashboard changes needed.

---

## Architecture

```
Caller dials Twilio number A or B
        │
        ▼
Twilio PSTN → SIP INVITE → VPS:5060
        │
        ▼
LiveKit SIP Bridge (livekit/sip container)
  - Matches phone number to dispatch rule
  - Creates LiveKit room with prefix gemini- or sarvam-
  - Injects metadata: { "mode": "GEMINI_LIVE" } or { "mode": "SARVAM_PIPELINE" }
        │
        ▼
LiveKit Server — room is now live
        │
        ▼
Agent worker auto-connects (it's always listening for new rooms)
  - Reads mode from room metadata
  - Reads demoCallId from room metadata (set by Piece 3 flow)
  - Starts Gemini Live or Sarvam pipeline
  - Emits PATCH /api/demo/call/:id/usage as tokens/audio accumulate
        │
        ▼
Call ends → agent calls POST /api/demo/call/:id/end
        │
        ▼
Cost dashboard reads DemoCall history via GET /api/demo/calls
  → shows call with mode, duration, cost breakdown
```

---

## Pieces

### Piece 1 — Infrastructure `infra/telephony/`
**Status: ✅ DONE**

Files committed in `infra/telephony/`:
| File | Purpose |
|------|---------|
| `livekit.yaml` | LiveKit server config (mount as volume in Coolify) |
| `sip.yaml` | LiveKit SIP bridge config (mount as volume in Coolify) |
| `docker-compose.coolify.yml` | Full 5-service stack + livekit-sip |
| `.env.example` | All env vars — copy to Coolify |
| `dispatch-rules.json` | Reference for the 2 SIP dispatch rules |
| `apply-sip.sh` | Creates SIP trunk + dispatch rules via `lk` CLI |
| `README.md` | Step-by-step deploy guide |

Ports added vs existing stack:
| Port | Protocol | Purpose |
|------|----------|---------|
| 5060 | UDP + TCP | SIP signaling — Twilio sends INVITE here |
| 10000–10200 | UDP | RTP audio — actual voice packets from Twilio |

---

### Piece 2 — Agent SIP fix
**Status: ⬜ TODO**

**Problem:** When a SIP call lands, the LiveKit room is created by the SIP bridge. Room metadata has
`mode` (injected by dispatch rule) but no `demoCallId` — the browser never called
`POST /api/demo/call/start`, so no DemoCall row exists. The usage reporter gets a null
`demoCallId` and all its `reporter.delta()` calls are no-ops. No data hits the dashboard.

**Files to change:**
- `agent/agent.js` — if `demoCallId` is null and mode is a valid pipeline mode,
  call `POST /api/demo/call/sip-create` with `{ mode, roomName }` to create the row,
  then pass the returned `demoCallId` to `createUsageReporter`.
- `agent/lib/usageReporter.js` — no structural change needed; the reporter already
  works fine once it has a real `demoCallId`.

---

### Piece 3 — Backend SIP endpoint
**Status: ⬜ TODO**

**New route:** `POST /api/demo/call/sip-create`

Body:
```json
{ "mode": "GEMINI_LIVE", "roomName": "gemini-abc123" }
```

Response:
```json
{ "demoCallId": "uuid-of-new-row" }
```

Creates a `DemoCall` row exactly like `startCall` does, but:
- No LiveKit token generation
- No room creation (room already exists, created by SIP bridge)
- Returns only the `demoCallId`

**No Prisma migration needed.** `DemoCall` schema already has all required columns.

**File:** `backend/src/controllers/demo.controller.js` — add `sipCreateCall` export.
**File:** `backend/src/routes/demo.routes.js` — add `POST /sip-create` route.

---

### Piece 4 — Latency + Twilio cost tracking *(Phase 2 from revamp-plan)*
**Status: ⬜ FUTURE — do after 10-call benchmark**

After confirming one pipeline works end-to-end on real calls, add:
- `avgTurnLatencyMs` + `p95TurnLatencyMs` columns in DemoCall
- Agent: measure time from `onInputSpeechStopped` → first TTS audio byte
- Backend: `POST /api/webhooks/twilio-call-status` to capture Twilio PSTN cost + call SID
- Cost dashboard: Latency column in call history table

---

## Deploy Checklist

```
Piece 1 (infra)
[ ] Edit infra/telephony/livekit.yaml — set real key name + secret
[ ] Edit infra/telephony/sip.yaml     — set matching key/secret + confirm ws_url
[ ] Commit (or use Coolify file injection for secrets)

Piece 2 + 3 (code)
[ ] agent/agent.js — SIP auto-create flow
[ ] backend — POST /api/demo/call/sip-create

Coolify deploy
[ ] Add infra/telephony/docker-compose.coolify.yml as new Coolify service
[ ] Set all env vars from .env.example in Coolify
[ ] Trigger deploy
[ ] Watch build logs pass

VPS firewall (run on VPS as root)
[ ] ufw allow 5060/udp
[ ] ufw allow 5060/tcp
[ ] ufw allow 10000:10200/udp

SIP routing (run from your machine after deploy)
[ ] Install lk CLI: https://github.com/livekit/livekit-cli/releases
[ ] Run infra/telephony/apply-sip.sh

Twilio config
[ ] In Twilio console: add TwiML Bin for number A
    <Response><Dial><Sip>sip:GEMINI_NUMBER@VPS_IP:5060</Sip></Dial></Response>
[ ] In Twilio console: add TwiML Bin for number B
    <Response><Dial><Sip>sip:SARVAM_NUMBER@VPS_IP:5060</Sip></Dial></Response>

Test
[ ] Call number A → check cost dashboard for new GEMINI_LIVE row
[ ] Call number B → check cost dashboard for new SARVAM_PIPELINE row
```

---

## Stack Reference

| Layer | Technology |
|-------|-----------|
| VPS | Contabo India, deployed via Coolify |
| LiveKit | `livekit/livekit-server:latest` |
| SIP Bridge | `livekit/sip:latest` |
| Backend | Node.js Express ESM, Prisma 7, Neon PostgreSQL |
| Cost Dashboard | React 18, Vite, Tailwind CSS v3 |
| Pipeline A | Gemini Live (speech-to-speech, server-side VAD) |
| Pipeline B | Sarvam STT + DeepSeek LLM + Sarvam TTS |
| Telephony | Twilio PSTN → TwiML `<Sip>` → LiveKit SIP Bridge |
