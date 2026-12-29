#!/usr/bin/env bash
# apply-sip.sh — creates the LiveKit SIP trunk and dispatch rules.
# Run this ONCE after the telephony stack is deployed and healthy.
#
# Prerequisites:
#   1. lk CLI installed: https://github.com/livekit/livekit-cli/releases
#   2. Environment variables set (copy .env.example → .env and source it)
#
# Usage:
#   source .env   # or export vars manually
#   bash apply-sip.sh

set -euo pipefail

: "${LIVEKIT_URL:?Set LIVEKIT_URL to your LiveKit server URL e.g. ws://your-vps-domain.com}"
: "${LIVEKIT_API_KEY:?Set LIVEKIT_API_KEY}"
: "${LIVEKIT_API_SECRET:?Set LIVEKIT_API_SECRET}"
: "${VOBIZ_GEMINI_NUMBER:?Set VOBIZ_GEMINI_NUMBER in E.164 format e.g. +919XXXXXXXX}"
: "${VOBIZ_SARVAM_NUMBER:?Set VOBIZ_SARVAM_NUMBER in E.164 format e.g. +919XXXXXXXX}"

echo ""
echo "=== LiveKit SIP Setup ==="
echo "URL:           $LIVEKIT_URL"
echo "API key:       $LIVEKIT_API_KEY"
echo "Gemini number: $VOBIZ_GEMINI_NUMBER"
echo "Sarvam number: $VOBIZ_SARVAM_NUMBER"
echo ""

# ── Step 1: Create inbound SIP trunk ─────────────────────────────────────────
# One trunk accepts calls to both Twilio numbers.
echo "Creating inbound SIP trunk..."

TRUNK_RESPONSE=$(lk sip inbound create \
  --url "$LIVEKIT_URL" \
  --api-key "$LIVEKIT_API_KEY" \
  --api-secret "$LIVEKIT_API_SECRET" \
  - <<EOF
{
  "trunk": {
    "name": "VoBiz SIP India — telephony benchmark",
    "numbers": ["$VOBIZ_GEMINI_NUMBER", "$VOBIZ_SARVAM_NUMBER"]
  }
}
EOF
)

TRUNK_ID=$(echo "$TRUNK_RESPONSE" | grep -o '"sipTrunkId":"[^"]*"' | cut -d'"' -f4)
echo "✓ Trunk created: $TRUNK_ID"
echo ""

# ── Step 2: Create dispatch rule — Gemini Live ────────────────────────────────
# Calls to TWILIO_GEMINI_NUMBER route to rooms named gemini-{callerNumber}.
# Room metadata mode=GEMINI_LIVE tells the agent which pipeline to start.
echo "Creating dispatch rule — Gemini Live..."

lk sip dispatch create \
  --url "$LIVEKIT_URL" \
  --api-key "$LIVEKIT_API_KEY" \
  --api-secret "$LIVEKIT_API_SECRET" \
  - <<EOF
{
  "rule": {
    "name": "Gemini Live pipeline",
    "inboundTrunkIds": ["$TRUNK_ID"],
    "dispatchRuleIndividual": {
      "roomPrefix": "gemini-"
    },
    "metadata": "{\"mode\":\"GEMINI_LIVE\"}",
    "attributes": {
      "numberTo": "$VOBIZ_GEMINI_NUMBER"
    }
  }
}
EOF

echo "✓ Gemini Live dispatch rule created"
echo ""

# ── Step 3: Create dispatch rule — Sarvam pipeline ───────────────────────────
# Calls to TWILIO_SARVAM_NUMBER route to rooms named sarvam-{callerNumber}.
# Room metadata mode=SARVAM_PIPELINE tells the agent which pipeline to start.
echo "Creating dispatch rule — Sarvam pipeline..."

lk sip dispatch create \
  --url "$LIVEKIT_URL" \
  --api-key "$LIVEKIT_API_KEY" \
  --api-secret "$LIVEKIT_API_SECRET" \
  - <<EOF
{
  "rule": {
    "name": "Sarvam pipeline",
    "inboundTrunkIds": ["$TRUNK_ID"],
    "dispatchRuleIndividual": {
      "roomPrefix": "sarvam-"
    },
    "metadata": "{\"mode\":\"SARVAM_PIPELINE\"}",
    "attributes": {
      "numberTo": "$VOBIZ_SARVAM_NUMBER"
    }
  }
}
EOF

echo "✓ Sarvam dispatch rule created"
echo ""

# ── Verify ───────────────────────────────────────────────────────────────────
echo "Current SIP state:"
echo ""
echo "--- Trunks ---"
lk sip inbound list \
  --url "$LIVEKIT_URL" \
  --api-key "$LIVEKIT_API_KEY" \
  --api-secret "$LIVEKIT_API_SECRET"

echo ""
echo "--- Dispatch rules ---"
lk sip dispatch list \
  --url "$LIVEKIT_URL" \
  --api-key "$LIVEKIT_API_KEY" \
  --api-secret "$LIVEKIT_API_SECRET"

echo ""
echo "=== Done. Now configure VoBiz inbound trunk — see README.md Step 5. ==="
